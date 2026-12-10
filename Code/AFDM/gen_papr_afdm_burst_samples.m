%% Per-burst PAPR samples for the AFDM PDF panels (afdm_ccdf_figures.py)
%
% For each NR channel and modulation, measures the burst PAPR of every trial
% of AFDM with the pilot off, 1 % and 10 %, the same way gen_papr_afdm_targets
% does (bursts of PAPR_TARGET_MS (8) ms at 4x, papr_5g_trials, the same trial
% counts). The targets keep only summary statistics; these keep every trial.
% This is a separate run and does not change the targets the files were
% matched to.
%
% The 5G NR uplink CP-OFDM and DFT-s-OFDM series the figures compare against
% are not measured again: afdm_ccdf_figures.py reads them from the OTFS burst
% samples (Code/OTFS/burst_samples/), measured the same way.
%
% One CSV per channel and modulation in Code/AFDM/burst_samples/, columns
% series,papr_db. A restart skips CSVs already written. Filters:
% PAPR_TARGET_BW, PAPR_TARGET_SCS, PAPR_TARGET_MODS (comma lists).
%
%   matlab -batch "run('Code/AFDM/gen_papr_afdm_burst_samples.m')"

clear variables; close all; clc;
scriptDir = fileparts(mfilename('fullpath'));
codeDir = fileparts(scriptDir);
addpath(scriptDir, fullfile(codeDir, 'OTFS'), fullfile(codeDir, '5G'), fullfile(codeDir, 'WiFi'), codeDir);
outDir = fullfile(scriptDir, 'burst_samples');
if ~exist(outDir, 'dir'), mkdir(outDir); end

baseTrials = env_num('PAPR_TARGET_TRIALS', 300);
minTrials  = env_num('PAPR_TARGET_MIN_TRIALS', 80);
burstMs    = env_num('PAPR_TARGET_MS', 8);
osf = 4;
bwF = num_list('PAPR_TARGET_BW');
scsF = num_list('PAPR_TARGET_SCS');
mods = str_list('PAPR_TARGET_MODS', {'QPSK', '16QAM', '64QAM'});
shares = [0 0.01 0.10];
combos = papr_5g_combos();

for ic = 1:size(combos, 1)
    scs = combos(ic, 1); bw = combos(ic, 2);
    if (~isempty(bwF) && ~ismember(bw, bwF)) || (~isempty(scsF) && ~ismember(scs, scsF))
        continue;
    end
    trials = max(minTrials, round(baseTrials * min(1, 80/bw)));
    workerCap = Inf;
    for im = 1:numel(mods)
        mod = mods{im};
        outPath = fullfile(outDir, sprintf('burst_papr_mod=%s_bw=%d_scs=%d.csv', lower(mod), bw, scs));
        if isfile(outPath)
            fprintf('skip (exists): %s\n', outPath);
            continue;
        end
        labels = {}; values = {};
        for share = shares
            info = papr_afdm_config(bw, scs, mod, share, osf);
            plan = papr_afdm_stream_plan(info);
            nSym = round(burstMs * info.symbolsPerSubframe);
            [p, ~, workerCap] = papr_5g_trials(nSym, randi([1 2^20], trials, 1), plan, [], workerCap);
            labels{end+1} = sprintf('afdm_pilot=%g', 100*share); %#ok<SAGROW>
            values{end+1} = p(isfinite(p)); %#ok<SAGROW>
            fprintf('%3d MHz / %3d kHz %-5s %-16s n=%d median=%.3f mean=%.3f std=%.4f dB\n', ...
                bw, scs, mod, labels{end}, numel(values{end}), median(values{end}), mean(values{end}), std(values{end}));
        end
        series = repelem(labels(:), cellfun(@numel, values(:)));
        T = table(series, vertcat(values{:}), 'VariableNames', {'series', 'papr_db'});
        writetable(T, [outPath '.tmp'], 'FileType', 'text');
        movefile([outPath '.tmp'], outPath, 'f');
        fprintf('wrote %s\n', outPath);
    end
end

function v = num_list(name)
raw = strtrim(getenv(name));
if isempty(raw), v = []; else, v = str2double(strsplit(raw, ',')); end
end

function v = str_list(name, default)
raw = strtrim(getenv(name));
if isempty(raw), v = default; else, v = upper(strtrim(strsplit(raw, ','))); end
end
