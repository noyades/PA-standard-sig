function [tx, dd, map] = papr_afdm_symbols(info, nSym, symOffset, seed)
%PAPR_AFDM_SYMBOLS Waveform of NSYM consecutive AFDM symbols.
%   TX = PAPR_AFDM_SYMBOLS(INFO, NSYM, SYMOFFSET, SEED) returns AFDM symbols
%   SYMOFFSET .. SYMOFFSET+NSYM-1 of a burst at INFO.fs (column vector),
%   INFO from PAPR_AFDM_CONFIG. Each symbol's DAFT-domain data come from
%   PAPR_AFDM_GRID(INFO, SEED, symbolIndex), so a burst built in chunks
%   equals the burst built at once, and a validator that knows SEED can
%   rebuild any symbol.
%
%   Per symbol, with n = 0..M-1 and M = INFO.M chirp subcarriers:
%     1. IDAFT at the critical rate (Bemani, Ksairi and Kountouris, IEEE TWC
%        2023):  s = exp(1j*2*pi*c1*n.^2) .* (ifft(exp(1j*2*pi*c2*n.^2) .* x) * sqrt(M))
%        i.e. s = Lambda_c1^H F^H Lambda_c2^H x with a unitary F. Data keep
%        unit mean power per critical sample.
%     2. Band-limited interpolation of s as one period: its M-point DFT on
%        the NR subcarriers -M/2 .. M/2-1, zero-padded to nfft points about
%        DC. Between the critical instants the waveform is the unique
%        periodic band-limited signal through s, so this is "AFDM on an OFDM
%        modulator" with the DFT of s on the NR subcarriers.
%     3. Cyclic prefix: the last cpLen samples of the interpolated symbol,
%        cpLen the NR cyclic prefix of that symbol slot. With M even and
%        2*M*c1 an integer the chirp-periodic prefix is this cyclic prefix.
%
%   [TX, DD, MAP] = ... also returns DD, the M x NSYM DAFT-domain symbols
%   sent (pilot and guard included), and MAP from PAPR_OTFS_MAP with the
%   AFDM symbol as the frame (INFO.N = 1).
%
%   See also PAPR_AFDM_CONFIG, PAPR_AFDM_GRID, PAPR_AFDM_DEMOD, PAPR_OTFS_MAP.

if nargin < 3 || isempty(symOffset)
    symOffset = 0;
end
M = info.M; L = info.nfft;
map = papr_otfs_map(info, nSym, symOffset);
n = (0:M-1).';
chirp1 = exp(1j*2*pi*info.c1*n.^2);
chirp2 = exp(1j*2*pi*info.c2*n.^2);
k = n - M * (n >= M/2);                          % signed DFT bins of s
up = mod(k, L) + 1;

X = zeros(M, nSym);
for t = 1:nSym
    X(:, t) = papr_afdm_grid(info, seed, symOffset + t - 1);
end
S = chirp1 .* (ifft(chirp2 .* X) * sqrt(M));     % critical-rate symbols
B = zeros(L, nSym);
B(up, :) = fft(S);
b = ifft(B) * (L / M);                           % equals S at the critical instants

tx = zeros(map.total, 1);
for t = 1:nSym
    tx(map.start(t) + (1:map.len(t))) = [b(end-map.cpLen(t)+1:end, t); b(:, t)];
end
if nargout > 1
    dd = X;
end
end
