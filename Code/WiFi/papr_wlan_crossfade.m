function z = papr_wlan_crossfade(x, layout)
%PAPR_WLAN_CROSSFADE Smooth an unwindowed 802.11 loop inside its free samples.
%   Z = PAPR_WLAN_CROSSFADE(X, LAYOUT) takes a loop X generated with
%   WindowTransitionTime 0 (burst plus padding, one column) and the LAYOUT
%   returned by PAPR_WLAN_FREE_MASK, and returns the same loop with every
%   symbol transition made smooth -- changing only samples that
%   PAPR_WLAN_FREE_MASK marks free:
%     - over the first half of each CP, a raised-cosine crossfade from the
%       previous symbol, continued cyclically past its end, to the new one;
%     - over 0.4 us before each packet, a fade-in of the L-STF extended
%       backwards (it repeats every 0.8 us);
%     - over 0.4 us after each packet, a fade-out of its last symbol,
%       continued cyclically.
%   This is the transmit windowing of IEEE 802.11 (17.3.2.5), moved so the
%   whole transition lies in samples no receiver reads: the toolbox's own
%   windowing straddles the boundary and reaches into the end of the
%   previous symbol's FFT window.
%
%   Why: PAPR_CP_SHAPE fits a band-limited loop to the ideal waveform. Fit
%   to the hard symbol edges of an unwindowed waveform, it has to cancel
%   their out-of-band energy, and on some data (HT MCS 0 at 20 MHz) it does
%   so with a comb of large samples in the free half-CPs, 20 dB above the
%   waveform's peak. Fit to Z, which has the same samples everywhere a
%   receiver looks but no edges, it needs no such energy: on that HT loop
%   the free samples stay at the waveform's peak and EVM reaches -78 dB.
%
%   See also PAPR_WLAN_FREE_MASK, PAPR_CP_SHAPE, PAPR_5G_CROSSFADE.

if size(x, 2) > 1
    z = x;
    for c = 1:size(x, 2)
        z(:, c) = papr_wlan_crossfade(x(:, c), layout);
    end
    return
end
L = layout.loopLen;
if numel(x) ~= L
    error('papr_wlan_crossfade:Length', 'X has %d samples, the layout %d.', numel(x), L);
end
z = x;
E = layout.edge;
jE = (0:E-1).';
wE = rc(E);
for k = 0:layout.numPackets - 1
    p0 = k * layout.stride;
    for i = 1:numel(layout.starts)
        f = layout.half(i);
        j = (0:f-1).';
        n = p0 + layout.starts(i) + j;
        w = rc(f);
        z(n) = (1 - w) .* x(n - layout.prev(i)) + w .* x(n);
    end
    % Fade in: the L-STF extended backwards by whole 0.8 us periods.
    n = mod(p0 - E + jE, L) + 1;
    back = ceil(E / layout.lstfPeriod) * layout.lstfPeriod;
    z(n) = wE .* x(p0 + 1 - E + jE + back);
    % Fade out: the last symbol continued past the end of the packet.
    n = p0 + layout.pktLen + 1 + jE;
    z(mod(n - 1, L) + 1) = (1 - wE) .* x(n - layout.lastPeriod);
end
end

function w = rc(n)
% Raised-cosine ramp from 0 to 1 over n samples, symmetric about n/2.
w = 0.5 - 0.5 * cos(pi * ((0:n-1).' + 0.5) / n);
end
