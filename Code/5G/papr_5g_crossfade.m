function z = papr_5g_crossfade(x, info, cfg, nBurst)
%PAPR_5G_CROSSFADE Smooth an NR loop inside the samples PAPR_5G_FREE_MASK frees.
%   Z = PAPR_5G_CROSSFADE(X, INFO, CFG, NBURST) takes a loop X (burst of
%   NBURST samples plus padding, generated with WindowingPercent 0) and,
%   over the first half of every cyclic prefix, crossfades with a raised
%   cosine from the previous symbol, continued cyclically past its end, to
%   the new one. The burst fades in from the silence before it (the loop's
%   padding) and, over half the shortest CP after it, its last symbol fades
%   out. Every other sample is X exactly.
%
%   It is the NR counterpart of PAPR_WLAN_CROSSFADE, and exists for the
%   same reason: PAPR_CP_SHAPE fits better to a waveform without hard
%   symbol edges, and its free samples then stay at the level of the
%   waveform instead of growing to cancel the edges' out-of-band energy.
%   INFO and CFG are what PAPR_5G_CONFIG returns; PAPR_5G_FREE_MASK has
%   already checked that every carrier shares one numerology.
%
%   See also PAPR_5G_FREE_MASK, PAPR_CP_SHAPE, PAPR_WLAN_CROSSFADE.

if size(x, 2) > 1
    z = x;
    for c = 1:size(x, 2)
        z(:, c) = papr_5g_crossfade(x(:, c), info, cfg, nBurst);
    end
    return
end
L = numel(x);
scsIdx = find(cellfun(@(c) c.SubcarrierSpacing == info.scs, cfg.SCSCarriers), 1);
carrier = nrCarrierConfig('SubcarrierSpacing', info.scs, 'NSizeGrid', info.nrb, ...
    'NStartGrid', cfg.SCSCarriers{scsIdx}.NStartGrid);
oi = nrOFDMInfo(carrier, 'SampleRate', cfg.SampleRate);
symLen = oi.SymbolLengths(:);
cpLen = oi.CyclicPrefixLengths(:);
nfft = symLen - cpLen;                 % the same for every symbol
z = x;
p = 0;
k = 0;
while p < nBurst
    i = mod(k, numel(symLen)) + 1;
    f = floor(cpLen(i) / 2);
    n = p + (1:f).';
    prev = mod(n - nfft(i) - 1, L) + 1;   % before the burst this is the padding: a fade-in
    w = rc(f);
    z(n) = (1 - w) .* x(prev) + w .* x(n);
    p = p + symLen(i);
    k = k + 1;
end
f = floor(min(cpLen) / 2);
n = mod(nBurst + (0:f-1).', L) + 1;
z(n) = (1 - rc(f)) .* x(mod(n - nfft(1) - 1, L) + 1);
end

function w = rc(n)
w = 0.5 - 0.5 * cos(pi * ((0:n-1).' + 0.5) / n);
end
