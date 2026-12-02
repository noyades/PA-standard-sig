function free = papr_5g_free_mask(info, cfg, nBurst, loopLen)
%PAPR_5G_FREE_MASK Samples of an NR loop that PAPR_CP_SHAPE may change.
%   FREE = PAPR_5G_FREE_MASK(INFO, CFG, NBURST, LOOPLEN) marks the first
%   half of the cyclic prefix of every OFDM symbol of the data carrier in
%   the first NBURST samples of a LOOPLEN-sample loop, plus half a CP after
%   the burst ends. INFO and CFG are what PAPR_5G_CONFIG returns; the burst
%   starts on a subframe boundary, as nrWaveformGenerator writes it.
%
%   Symbol lengths come from nrOFDMInfo at the generation rate, so the
%   longer CP every half subframe is in the right place. Every carrier in
%   CFG, and a downlink SS burst, must share the data carrier's subcarrier
%   spacing (true of every configuration in the library: SSB Case A at
%   15 kHz, B at 30 kHz, D at 120 kHz). A different numerology has other
%   symbol boundaries, and freeing the data grid's CP starts would put
%   free samples inside its FFT windows, so that is an error.
%
%   See also PAPR_CP_SHAPE, PAPR_WLAN_FREE_MASK.

scsAll = cellfun(@(c) c.SubcarrierSpacing, cfg.SCSCarriers);
if any(scsAll ~= info.scs)
    error('papr_5g_free_mask:Numerology', ...
        'Carriers at %s kHz but data at %d kHz; the free mask follows one symbol grid.', ...
        mat2str(scsAll), info.scs);
end
if isprop(cfg, 'SSBurst') && cfg.SSBurst.Enable
    caseScs = struct('CaseA', 15, 'CaseB', 30, 'CaseC', 30, 'CaseD', 120, ...
        'CaseE', 240, 'CaseF', 480, 'CaseG', 960);
    ssbScs = caseScs.(strrep(cfg.SSBurst.BlockPattern, ' ', ''));
    if ssbScs ~= info.scs
        error('papr_5g_free_mask:SSBNumerology', ...
            'SS burst %s is at %d kHz, data at %d kHz; the free mask follows one symbol grid.', ...
            cfg.SSBurst.BlockPattern, ssbScs, info.scs);
    end
end

scsIdx = find(cellfun(@(c) c.SubcarrierSpacing == info.scs, cfg.SCSCarriers), 1);
carrier = nrCarrierConfig('SubcarrierSpacing', info.scs, 'NSizeGrid', info.nrb, ...
    'NStartGrid', cfg.SCSCarriers{scsIdx}.NStartGrid);
oi = nrOFDMInfo(carrier, 'SampleRate', cfg.SampleRate);
symLen = oi.SymbolLengths(:);
cpLen = oi.CyclicPrefixLengths(:);
free = false(loopLen, 1);
p = 0;
k = 0;
while p < nBurst
    i = mod(k, numel(symLen)) + 1;
    free(p + (1:floor(cpLen(i)/2))) = true;
    p = p + symLen(i);
    k = k + 1;
end
free(mod(nBurst + (0:floor(min(cpLen)/2) - 1), loopLen) + 1) = true;
free = free(1:loopLen);
end
