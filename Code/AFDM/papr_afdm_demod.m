function dd = papr_afdm_demod(y, info, map, fs)
%PAPR_AFDM_DEMOD DAFT-domain symbols from a received AFDM burst.
%   DD = PAPR_AFDM_DEMOD(Y, INFO, MAP, FS) inverts PAPR_AFDM_SYMBOLS for the
%   symbols MAP describes: Y is the burst at FS (the generation rate INFO.fs
%   or an export rate), MAP its layout at INFO.fs. For each symbol it skips
%   the cyclic prefix, keeps the M in-band bins of the body's DFT, which
%   returns the critical-rate symbol s, and applies the DAFT
%       x = Lambda_c2 F Lambda_c1 s
%         = exp(-1j*2*pi*c2*n.^2) .* fft(exp(-1j*2*pi*c1*n.^2) .* s) / sqrt(M).
%   DD is M x symbols, on the scale PAPR_AFDM_SYMBOLS used.
%
%   This is the receiver the library's AFDM files are defined against: an
%   OFDM receiver (CP removal and FFT) followed by the DAFT.
%
%   See also PAPR_AFDM_SYMBOLS, VALIDATE_AFDM_FILE.

if nargin < 4 || isempty(fs)
    fs = info.fs;
end
r = fs / info.fs;
M = info.M;
L = round(map.bodyLen * r);
if abs(L - map.bodyLen * r) > 1e-9
    error('papr_afdm_demod:Rate', 'The symbol body is not a whole number of samples at %.6g Hz.', fs);
end
n = (0:M-1).';
k = n - M * (n >= M/2);
idx = mod(k, L) + 1;
nS = numel(map.start);
S = zeros(M, nS);
for t = 1:nS
    s0 = map.body(t) * r;
    if abs(s0 - round(s0)) > 1e-9
        error('papr_afdm_demod:Rate', 'Symbol %d does not start on a sample at %.6g Hz.', t, fs);
    end
    B = fft(y(round(s0) + (1:L)));
    S(:, t) = ifft(B(idx)) * (M / L);
end
dd = exp(-1j*2*pi*info.c2*n.^2) .* (fft(exp(-1j*2*pi*info.c1*n.^2) .* S) / sqrt(M));
end
