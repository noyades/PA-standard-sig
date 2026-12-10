function [tx, dd, map] = papr_otfs_frames(info, nFrames, frameOffset, seed)
%PAPR_OTFS_FRAMES Waveform of NFRAMES consecutive OTFS frames.
%   TX = PAPR_OTFS_FRAMES(INFO, NFRAMES, FRAMEOFFSET, SEED) returns frames
%   FRAMEOFFSET .. FRAMEOFFSET+NFRAMES-1 of a burst at INFO.fs (column
%   vector), INFO from PAPR_OTFS_CONFIG. Each frame's delay-Doppler data are
%   drawn after seeding the generator from SEED and the frame's index, so a
%   burst built in chunks equals the burst built at once, and a validator
%   that knows SEED can rebuild any frame:
%       rng(mod(SEED * 1000003 + frameIndex, 2^32), 'twister')
%       X = qammod(randi([0 Q-1], M, N), Q, 'UnitAveragePower', true)
%   (Gray mapping, column-major: delay fastest). Guard bins are then zeroed
%   and the pilot placed at INFO.pilotIndex with energy INFO.pilotEnergy.
%
%   Per frame:
%     1. ISFFT:  Xtf = fft(ifft(X, [], 2) * sqrt(N), [], 1) / sqrt(M)
%        (rows: subcarriers -M/2 .. M/2-1; columns: symbols)
%     2. Rectangular-pulse OFDM modulation at the critical rate (an M-point
%        IFFT per symbol, no per-symbol CP), giving the M*N-sample frame
%        body whose samples are the textbook OTFS frame.
%     3. Band-limited interpolation of that body as one period: its M*N-point
%        DFT, zero-padded to N*nfft points about DC. Between the critical
%        samples the waveform is the unique periodic band-limited signal
%        through them, so there are no hard symbol edges inside the frame.
%     4. Cyclic prefix: the last cpLen samples of the interpolated body.
%   The critical samples keep unit mean power for data; TX is that scale at
%   the critical instants.
%
%   [TX, DD, MAP] = ... also returns DD, the M x N x NFRAMES delay-Doppler
%   grids sent (pilot and guard included), and MAP from PAPR_OTFS_MAP.
%
%   See also PAPR_OTFS_CONFIG, PAPR_OTFS_MAP, PAPR_OTFS_DEMOD.

if nargin < 3 || isempty(frameOffset)
    frameOffset = 0;
end
M = info.M; N = info.N; Q = info.modOrder; nfft = info.nfft;
map = papr_otfs_map(info, nFrames, frameOffset);
MN = M * N;
L = N * nfft;
k = (0:MN-1).' - MN * ((0:MN-1).' >= MN/2);      % signed frame-DFT bins
up = mod(k, L) + 1;
subc = mod((-M/2:M/2-1).', M) + 1;               % subcarrier -> M-point IFFT bin

tx = zeros(map.total, 1);
wantDD = nargout > 1;
if wantDD
    dd = zeros(M, N, nFrames);
end
for f = 1:nFrames
    X = papr_otfs_grid(info, seed, frameOffset + f - 1);
    if wantDD
        dd(:, :, f) = X;
    end
    Xtf = fft(ifft(X, [], 2) * sqrt(N), [], 1) / sqrt(M);
    G = zeros(M, N);
    G(subc, :) = Xtf;
    bc = reshape(ifft(G) * sqrt(M), [], 1);      % critical-rate frame body
    B = zeros(L, 1);
    B(up) = fft(bc);
    b = ifft(B) * (L / MN);                      % equals bc at the critical instants
    tx(map.start(f) + (1:map.len(f))) = [b(end-map.cpLen(f)+1:end); b];
end
end
