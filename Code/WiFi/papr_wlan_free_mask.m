function [free, starts, layout] = papr_wlan_free_mask(cfg, osf, numPackets, idleUs, loopLen)
%PAPR_WLAN_FREE_MASK Samples of an 802.11 loop that PAPR_CP_SHAPE may change.
%   FREE = PAPR_WLAN_FREE_MASK(CFG, OSF, NUMPACKETS, IDLEUS, LOOPLEN) marks,
%   for a burst of NUMPACKETS packets separated by IDLEUS of silence and
%   padded to LOOPLEN samples at OSF times the nominal rate:
%     - the first half of the cyclic prefix of every OFDM symbol;
%     - 0.4 us of silence before each packet and after its last symbol.
%   Every other sample -- the FFT windows, the late half of each CP, the
%   whole L-STF and the rest of the idle time -- stays as generated.
%
%   Symbol boundaries are found rather than tabulated: wlanWaveformGenerator
%   with and without symbol windowing differs only around each boundary,
%   so one probe packet of each gives them for every field of every format.
%   The CP of the symbol that starts at a boundary is the spacing to the
%   next boundary less the longest FFT period (3.2, 6.4 or 12.8 us) that
%   fits, which recovers 1.6 us for L-LTF, 0.8 us for the 4 us symbols and
%   the configured guard interval for HE/EHT LTF and data symbols.
%
%   [FREE, STARTS] also returns the boundary sample indices within one
%   packet (1-based, at OSF). [FREE, STARTS, LAYOUT] also returns what
%   PAPR_WLAN_CROSSFADE needs to smooth the burst inside the free samples.
%
%   See also PAPR_CP_SHAPE, PAPR_WLAN_CROSSFADE.

fs = wlanSampleRate(cfg) * osf;
Ns = fs / 1e6;
tWin = 4 / fs;                                   % a few samples of windowing is enough to mark a boundary
bits = randi([0 1], 8 * probe_octets(cfg), 1);
a = wlanWaveformGenerator(papr_bits_arg(cfg, bits), cfg, 'OversamplingFactor', osf, ...
    'WindowTransitionTime', 0);
b = wlanWaveformGenerator(papr_bits_arg(cfg, bits), cfg, 'OversamplingFactor', osf, ...
    'WindowTransitionTime', tWin);
% The windowed packet is cyclically extended at both ends; align on length.
pktLen = size(a, 1);
d = abs(b(1:pktLen, 1) - a(:, 1)) > 1e-9 * max(abs(a(:, 1)));
d([1:2*ceil(tWin*fs) end-2*ceil(tWin*fs)+1:end]) = false;   % packet edges handled below
run = diff([false; d; false]);
s = find(run == 1); e = find(run == -1) - 1;
% The difference can pass through zero inside one transition and split it
% in two; symbols are at least 3.6 us apart, so merge runs closer than 0.2 us.
keep = [true; s(2:end) - e(1:end-1) > 0.2 * Ns];
e = e([keep(2:end); true]);
s = s(keep);
starts = round((s + e) / 2);
starts = [starts; pktLen + 1];                   % end of the last symbol

ffts = [3.2 6.4 12.8] * Ns;
freeIn = false(pktLen + 1, 1);
nb = numel(starts) - 1;
half = zeros(nb, 1);
period = zeros(nb, 1);
for i = 1:nb
    S = starts(i+1) - starts(i);
    f = ffts(ffts <= S);
    if isempty(f)
        error('papr_wlan_free_mask:Boundary', ...
            'Boundaries at samples %d and %d are %.3f us apart, shorter than any symbol.', ...
            starts(i), starts(i+1), S / Ns);
    end
    period(i) = max(f);
    cp = S - period(i);
    % A missed boundary would merge two symbols and turn part of an FFT
    % window into "CP"; every CP must be one 802.11 defines. The boundary
    % estimate can be a few samples off at 320 MHz and 4x (2 ns), a merged
    % symbol microseconds, so allow 20 ns.
    if all(abs(cp - [0.4 0.8 1.6 3.2] * Ns) > 0.02 * Ns)
        error('papr_wlan_free_mask:Boundary', ...
            'Symbol at sample %d has a %.3f us CP, not an 802.11 guard interval.', ...
            starts(i), cp / Ns);
    end
    half(i) = round(cp/2);
    freeIn(starts(i) + (0:half(i) - 1)) = true;
end
freeIn = freeIn(1:pktLen);

edge = round(0.4 * Ns);
stride = pktLen + round(idleUs * Ns);
if (numPackets - 1) * stride + pktLen > loopLen
    error('papr_wlan_free_mask:Length', '%d packets of %d samples do not fit a %d-sample loop.', ...
        numPackets, pktLen, loopLen);
end
free = false(loopLen, 1);
for k = 0:numPackets-1
    p0 = k * stride;
    free(p0 + (1:pktLen)) = freeIn;
    free(mod(p0 + pktLen + (0:edge-1), loopLen) + 1) = true;   % after the packet
    free(mod(p0 - edge + (0:edge-1), loopLen) + 1) = true;     % before it, wrapping
end
starts = starts(1:end-1);

% What PAPR_WLAN_CROSSFADE needs. The symbol before boundary I repeats with
% period PREV(I): the L-STF every 0.8 us, any other symbol every FFT period
% (or a multiple of it, as for the doubled L-LTF).
layout.starts = starts;
layout.half = half;
layout.prev = [round(0.8 * Ns); period(1:end-1)];
layout.lastPeriod = period(end);
layout.pktLen = pktLen;
layout.stride = stride;
layout.numPackets = numPackets;
layout.edge = edge;
layout.lstfPeriod = round(0.8 * Ns);
layout.loopLen = loopLen;
end

function n = probe_octets(cfg)
switch class(cfg)
    case 'wlanHTConfig'
        n = cfg.PSDULength;
    case 'wlanVHTConfig'
        n = cfg.PSDULength;
    case {'wlanHESUConfig', 'wlanHEMUConfig'}
        n = getPSDULength(cfg);
    case 'wlanEHTMUConfig'
        n = psduLength(cfg);
end
n = sum(n);
end
