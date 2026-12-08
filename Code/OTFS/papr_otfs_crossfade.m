function z = papr_otfs_crossfade(x, map)
%PAPR_OTFS_CROSSFADE Smooth an OTFS loop inside the samples PAPR_OTFS_FREE_MASK frees.
%   Z = PAPR_OTFS_CROSSFADE(X, MAP) takes a loop X whose burst is the frames
%   in MAP (PAPR_OTFS_MAP) from sample 1, followed by any zero padding, and,
%   over the first half of every frame's cyclic prefix, crossfades with a
%   raised cosine from the previous frame, continued cyclically past its end,
%   to the new one. The first frame fades in from the padding (silence); with
%   no padding the loop wraps and it fades in from the last frame. After the
%   burst, over half the shortest frame CP, the last frame fades out. Every
%   other sample is X exactly.
%
%   It is the OTFS counterpart of PAPR_5G_CROSSFADE with the frame in place
%   of the OFDM symbol, and exists for the same reason: PAPR_CP_SHAPE fits a
%   waveform without hard edges far better, and its free samples then stay
%   at the level of the waveform.
%
%   One difference: the fade is power-complementary (cos/sin weights, whose
%   squares add to one) rather than linear in amplitude. The two signals
%   being faded are independent, so a linear fade dips to half their power
%   mid-fade and, over half of every frame CP, lowered the burst's mean
%   power by 1.1% and raised its PAPR by a constant 0.046 dB. With an
%   embedded pilot OTFS PAPR is pinned to within a few thousandths of a dB,
%   so that offset alone put every candidate outside the 0.05 dB match.
%
%   See also PAPR_OTFS_FREE_MASK, PAPR_CP_SHAPE, PAPR_5G_CROSSFADE.

L = numel(x);
z = x;
padded = L > map.total;
B = map.bodyLen;
for f = 1:numel(map.start)
    h = floor(map.cpLen(f) / 2);
    n = map.start(f) + (1:h).';
    if f == 1 && padded
        prev = zeros(h, 1);
    else
        % The previous frame continued: its body is B-periodic, and n - B
        % lands in it (wrapping to the last frame for f = 1, unpadded).
        prev = x(mod(n - B - 1, L) + 1);
    end
    [wOut, wIn] = fade(h);
    z(n) = wOut .* prev + wIn .* x(n);
end
if padded
    h = min(floor(min(map.cpLen) / 2), L - map.total);
    n = map.total + (1:h).';
    z(n) = fade(h) .* x(n - B);
end
end

function [wOut, wIn] = fade(n)
% Power-complementary: wOut.^2 + wIn.^2 = 1 at every sample.
u = ((0:n-1).' + 0.5) / n;
wOut = cos(pi/2 * u);
wIn = sin(pi/2 * u);
end
