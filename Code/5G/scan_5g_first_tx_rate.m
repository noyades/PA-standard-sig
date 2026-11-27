function T = scan_5g_first_tx_rate()
%SCAN_5G_FIRST_TX_RATE Downlink files whose first transmission exceeds R = 0.95.
%   T = SCAN_5G_FIRST_TX_RATE() rebuilds the configuration of every published
%   downlink waveform (one per bandwidth/SCS/MCS) and reports, for each, the
%   highest effective code rate TBS/G of any transport block's first
%   transmission (redundancy version 0). It writes
%   Validation/5g_first_tx_rate.csv, which scripts/build_manifest.py reads to
%   attach a note to the affected catalog entries.
%
%   Why it matters: the generator sizes each transport block for a full slot,
%   then rate-matches PDSCH around the SS block. In an SS-block slot at a
%   high MCS that pushes the first transmission above 0.95, which TS 38.214
%   does not expect a UE to decode. The retransmissions in the next slots
%   complete it, so a combining receiver decodes the block; an analyzer that
%   decodes each slot on its own reports a CRC failure in that slot. PAPR and
%   PA behaviour are unaffected.
%
%   Run from anywhere:
%     matlab -batch "addpath('Code/5G'); scan_5g_first_tx_rate"
%
%   See also VALIDATE_5G_FILE, PAPR_5G_CONFIG.

scriptDir = fileparts(mfilename('fullpath'));
addpath(scriptDir, fullfile(fileparts(scriptDir), 'WiFi'));
repoRoot = fileparts(fileparts(scriptDir));

d = dir(fullfile(repoRoot, 'Signals', 'Multi Carrier', '5G NR', 'Downlink', '*.json'));
seen = strings(0);
rows = {};
for i = 1:numel(d)
    s = jsondecode(fileread(fullfile(d(i).folder, d(i).name)));
    key = sprintf('%d_%d_%d', s.bandwidthMHz, s.scsKHz, s.mcs);
    if any(seen == key)
        continue;
    end
    seen(end+1) = key; %#ok<AGROW>
    o = struct('FrequencyRange', s.frequencyRange, 'MCSTable', s.mcsTable, ...
        'SSB', s.ssb, 'PDCCH', s.pdcch);
    cfg = papr_5g_config('dl', s.bandwidthMHz, s.scsKHz, s.mcs, 1, o);
    % Every burst starts at subframe 0, where the SS block sits, so one
    % subframe covers the slots that matter.
    cfg.NumSubframes = 1;
    [~, wi] = nrWaveformGenerator(cfg);
    res = wi.WaveformResources.PDSCH(1).Resources;
    worst = 0;
    for j = 1:numel(res)
        if res(j).TransportBlockSize > 0
            worst = max(worst, res(j).TransportBlockSize / res(j).G);
        end
    end
    rows(end+1, :) = {s.bandwidthMHz, s.scsKHz, s.mcs, worst, worst > 0.95}; %#ok<AGROW>
end

T = cell2table(rows, 'VariableNames', {'bw', 'scs', 'mcs', 'worstFirstTxRate', 'above095'});
T = sortrows(T, {'bw', 'scs', 'mcs'});
outDir = fullfile(repoRoot, 'Validation');
if ~exist(outDir, 'dir')
    mkdir(outDir);
end
writetable(T, fullfile(outDir, '5g_first_tx_rate.csv'));
fprintf('%d of %d downlink configurations have a first transmission above R = 0.95.\n', ...
    sum(T.above095), height(T));
end
