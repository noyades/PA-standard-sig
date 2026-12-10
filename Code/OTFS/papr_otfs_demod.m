function dd = papr_otfs_demod(y, info, map, fs)
%PAPR_OTFS_DEMOD Delay-Doppler grids from a received OTFS burst.
%   DD = PAPR_OTFS_DEMOD(Y, INFO, MAP, FS) inverts PAPR_OTFS_FRAMES for the
%   frames MAP describes: Y is the burst at FS (the generation rate INFO.fs
%   or an export rate), MAP its frame layout at INFO.fs. For each frame it
%   takes the body window (cyclic prefix skipped), keeps the M*N in-band
%   bins of its DFT, which returns the critical-rate frame body, then
%   applies an M-point FFT per symbol and the SFFT. DD is M x N x frames,
%   on the scale PAPR_OTFS_FRAMES used.
%
%   This is the receiver the library's OTFS files are defined against. A
%   per-symbol OFDM receiver does not fit them: the frame body is
%   band-limited as a whole, not symbol by symbol, and per-symbol windows
%   see about -30 dB of error from that alone.
%
%   See also PAPR_OTFS_FRAMES, VALIDATE_OTFS_FILE.

if nargin < 4 || isempty(fs)
    fs = info.fs;
end
r = fs / info.fs;                       % samples at FS per sample at INFO.fs
M = info.M; N = info.N; MN = M * N;
L = round(map.bodyLen * r);
if abs(L - map.bodyLen * r) > 1e-9
    error('papr_otfs_demod:Rate', 'The frame body is not a whole number of samples at %.6g Hz.', fs);
end
k = (0:MN-1).' - MN * ((0:MN-1).' >= MN/2);
idx = mod(k, L) + 1;
subc = mod((-M/2:M/2-1).', M) + 1;
nF = numel(map.start);
dd = zeros(M, N, nF);
for f = 1:nF
    s0 = map.body(f) * r;
    if abs(s0 - round(s0)) > 1e-9
        error('papr_otfs_demod:Rate', 'Frame %d does not start on a sample at %.6g Hz.', f, fs);
    end
    B = fft(y(round(s0) + (1:L)));
    bc = ifft(B(idx)) * (MN / L);
    Ytf = fft(reshape(bc, M, N)) / sqrt(M);
    Ytf = Ytf(subc, :);
    % SFFT, the inverse of the ISFFT in PAPR_OTFS_FRAMES:
    %   Xtf = fft(ifft(X,[],2)*sqrt(N),[],1)/sqrt(M)  =>  X = fft(ifft(Xtf,[],1)*sqrt(M),[],2)/sqrt(N)
    dd(:, :, f) = fft(ifft(Ytf, [], 1) * sqrt(M), [], 2) / sqrt(N);
end
end
