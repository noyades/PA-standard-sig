function H = papr_loop_mask(n, fs, passHz, stopHz)
%PAPR_LOOP_MASK DFT-domain mask PAPR_LOOP_FILTER applies to an N-sample loop.
%   H = PAPR_LOOP_MASK(N, FS, PASSHZ, STOPHZ) is 1 out to PASSHZ, 0 from
%   STOPHZ on and a raised cosine between, per DFT bin of an N-point loop
%   sampled at FS. It is real and even in frequency, so filtering with it is
%   zero-phase and its own adjoint (PAPR_CP_SHAPE relies on that).
%
%   See also PAPR_LOOP_FILTER, PAPR_CP_SHAPE.

if stopHz <= passHz
    error('papr_loop_filter:BadEdges', ...
        'stopHz (%.0f) must be above passHz (%.0f).', stopHz, passHz);
end
if stopHz > fs/2
    error('papr_loop_filter:BadEdges', ...
        'stopHz (%.0f) is beyond Nyquist (%.0f).', stopHz, fs/2);
end
f = abs(((0:n-1).' - n*((0:n-1).' >= ceil(n/2))) * fs / n);   % |frequency| per DFT bin
H = zeros(n, 1);
H(f <= passHz) = 1;
band = f > passHz & f < stopHz;
H(band) = 0.5 * (1 + cos(pi * (f(band) - passHz) / (stopHz - passHz)));
end
