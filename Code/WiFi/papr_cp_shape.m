function [y, info] = papr_cp_shape(x, fs, passHz, stopHz, free, maxIter, lambda, ref)
%PAPR_CP_SHAPE Band-limit an OFDM loop without leaking ISI into the FFT windows.
%   Y = PAPR_CP_SHAPE(X, FS, PASSHZ, STOPHZ, FREE) returns a loop with
%   exactly the spectrum PAPR_LOOP_FILTER(X, FS, PASSHZ, STOPHZ) allows
%   (flat to PASSHZ, zero from STOPHZ on) that matches the ideal,
%   unfiltered waveform X on every sample where FREE is false.
%
%   Why: the 802.11 and NR channels leave only a narrow guard between the
%   outermost subcarrier and the channel edge (1.1 MHz for a 20 MHz HT
%   channel), so a filter that is zero at the edge rings for about a
%   microsecond, longer than a 0.8 us cyclic prefix. Filtering the ideal
%   waveform directly spreads every symbol transition into the next
%   symbol's FFT window: about -48 dB EVM at 20 MHz HT and -57 dB at 5 MHz
%   NR before any hardware is involved.
%
%   Nothing reads the first part of a cyclic prefix -- a receiver places its
%   FFT window towards the end of the CP -- so FREE marks those samples as
%   negotiable. This function finds the band-limited loop closest to X on
%   every other sample by least squares (LSQR on y = F*w, with F the
%   zero-phase, real DFT mask, which is its own adjoint). The ringing
%   settles into the free samples, the FFT windows keep their ideal
%   symbols, and the spectrum outside STOPHZ stays exactly zero, as it was.
%
%   Left entirely free, the free samples absorb the ringing by swinging
%   wider than the signal around them: in an 8-packet 20 MHz HT loop the
%   largest of them sat up to 0.7 dB above every protected sample, and the
%   loop's PAPR rose by 0.3 to 1.2 dB -- peaks the standard's waveform does
%   not have. So they are also pulled, with a small weight LAMBDA, towards
%   the plainly filtered loop, whose ringing there has an ordinary
%   amplitude. On that HT loop LAMBDA = 0.003 brought the largest free
%   sample back to the protected peak and PAPR to within 0.05 dB of plain
%   filtering, at a cost of 1.4 dB in protected-sample error (-67 -> -66
%   dB); 0.01 costs 8 dB, and 0.001 is too weak to remove the peaks.
%   Capping the free samples' amplitude instead was tried and rejected: each
%   capped sample pushes the excess into its neighbours, and eight rounds
%   took eight times as long without converging.
%
%   Y = PAPR_CP_SHAPE(..., MAXITER) caps the LSQR iterations (default 300).
%   Y = PAPR_CP_SHAPE(..., MAXITER, LAMBDA) sets the pull on the free
%   samples (default 0.003; 0 leaves them free).
%   Y = PAPR_CP_SHAPE(..., MAXITER, LAMBDA, REF) pulls the free samples
%   towards REF instead of the plainly filtered loop. The generators pass
%   X and REF both as the crossfaded ideal (PAPR_WLAN_CROSSFADE,
%   PAPR_5G_CROSSFADE) with LAMBDA = 0.01: pulled towards the plain filter,
%   the free samples of an HT MCS 0 loop still grew 20 dB above the
%   waveform's peak, where towards the crossfade they stay at it.
%   [Y, INFO] also returns INFO.iterations, INFO.relres and INFO.protErrDb,
%   the residual on the protected samples relative to their power.
%
%   X is one period of the loop at FS, padding included, as for
%   PAPR_LOOP_FILTER; one column only. The result is deterministic, so a
%   validator that rebuilds X can rebuild Y bit for bit up to floating point.
%
%   See also PAPR_LOOP_FILTER, PAPR_WLAN_FREE_MASK, PAPR_5G_FREE_MASK.

if nargin < 6 || isempty(maxIter)
    maxIter = 300;
end
if nargin < 7 || isempty(lambda)
    lambda = 0.003;
end
if size(x, 2) ~= 1
    error('papr_cp_shape:OneColumn', 'Shape one antenna at a time.');
end
free = logical(free(:));
if numel(free) ~= numel(x)
    error('papr_cp_shape:MaskSize', 'FREE has %d samples, X has %d.', numel(free), numel(x));
end
prot = ~free;

H = papr_loop_mask(numel(x), fs, passHz, stopHz);
F = @(v) ifft(fft(v) .* H);
wt = ones(numel(x), 1);
wt(free) = lambda;
A = @(v, mode) apply(v, mode, F, wt);
% Protected samples aim at the ideal; free ones lean on REF.
if nargin < 8 || isempty(ref)
    ref = F(x);
end
target = x;
target(free) = ref(free);
b = wt .* target;
% Start from the plainly filtered waveform: LSQR then only has to remove
% the ISI, and stopping early still leaves the result no worse than before.
[w, ~, relres, iter] = lsqr(A, b, 1e-10, maxIter, [], [], x);
y = F(w);

info.iterations = iter;
info.relres = relres;
info.protErrDb = 10*log10(sum(abs(y(prot) - x(prot)).^2) / sum(abs(x(prot)).^2));
end

function out = apply(v, mode, F, wt)
if strcmp(mode, 'notransp')
    out = wt .* F(v);
else
    out = F(wt .* v);
end
end
