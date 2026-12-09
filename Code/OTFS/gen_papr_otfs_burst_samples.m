%% Per-burst PAPR samples for the OTFS PDF panels (otfs_ccdf_figures.py)
%
% For each NR channel and modulation, measures the burst PAPR of every trial,
% the same way gen_papr_otfs_targets and gen_papr_5g_targets do (bursts of
% about PAPR_TARGET_MS (8) ms at 4x, 'full' mode, papr_5g_trials, the same
% trial counts), for what the figures plot:
%   OTFS N = 4, 8, 16, 32 without a pilot, N = 8 with a 1 % and a 10 % pilot,
%   5G NR uplink CP-OFDM and DFT-s-OFDM at the MCS of the published file the
%   figure uses (the median MCS of the 4 MB files carrying that modulation).
% The targets keep only summary statistics; these keep every trial. This is a
% separate run and does not change the targets the files were matched to.
% Seeds come from MATLAB's generator in its start-up state, as in the target
% sweep, so a configuration can repeat the target sweep's draws (the first
% one measured in a session does).
%
% One CSV per channel and modulation in Code/OTFS/burst_samples/, columns
% series,papr_db. A restart skips CSVs already written. Filters:
% PAPR_TARGET_BW, PAPR_TARGET_SCS, PAPR_TARGET_MODS (comma lists).
%
%   matlab -batch "run('Code/OTFS/gen_papr_otfs_burst_samples.m')"

clear variables; close all; clc;
scriptDir = fileparts(mfilename('fullpath'));
codeDir = fileparts(scriptDir);
addpath(scriptDir, fullfile(codeDir, '5G'), fullfile(codeDir, 'WiFi'), codeDir);
repoRoot = fileparts(codeDir);
ulDir = fullfile(repoRoot, 'Signals', 'Multi Carrier', '5G NR', 'Uplink');
outDir = fullfile(scriptDir, 'burst_samples');
if ~exist(outDir, 'dir'), mkdir(outDir); end

baseTrials = env_num('PAPR_TARGET_TRIALS', 300);
minTrials  = env_num('PAPR_TARGET_MIN_TRIALS', 80);
burstMs    = env_num('PAPR_TARGET_MS', 8);
osf = 4;
bwF = num_list('PAPR_TARGET_BW');
scsF = num_list('PAPR_TARGET_SCS');
mods = str_list('PAPR_TARGET_MODS', {'QPSK', '16QAM', '64QAM'});
otfsSet = [4 0; 8 0; 16 0; 32 0; 8 0.01; 8 0.10];          % [N, pilot share]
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
        for k = 1:size(otfsSet, 1)
            N = otfsSet(k, 1); share = otfsSet(k, 2);
            info = papr_otfs_config(bw, scs, N, mod, share, osf);
            plan = papr_otfs_stream_plan(info);
            frameMs = N / info.symbolsPerSubframe;
            nFrames = max(1, round(burstMs / frameMs));
            [p, ~, workerCap] = papr_5g_trials(nFrames, randi([1 2^20], trials, 1), plan, [], workerCap);
            labels{end+1} = sprintf('otfs_N=%d_pilot=%g', N, 100*share); %#ok<SAGROW>
            values{end+1} = p(isfinite(p)); %#ok<SAGROW>
            report(labels{end}, values{end}, bw, scs, mod);
        end
        for wf = {'cp-ofdm', 'dft-s-ofdm'}
            mcs = figure_mcs(ulDir, strrep(wf{1}, '-', ''), mod, bw, scs);
            opts = struct('MCSTable', '64QAM', 'TransformPrecoding', strcmp(wf{1}, 'dft-s-ofdm'));
            [cfg, info] = papr_5g_config('ul', bw, scs, mcs, osf, opts);
            plan = papr_5g_stream_plan(cfg, info, false);
            nUnits = max(1, round(burstMs / plan.meta.subframesPerUnit));
            [p, ~, workerCap] = papr_5g_trials(nUnits, randi([1 2^20], trials, 1), plan, [], workerCap);
            labels{end+1} = sprintf('5g_ul_%s_mcs=%d', strrep(wf{1}, '-', ''), mcs); %#ok<SAGROW>
            values{end+1} = p(isfinite(p)); %#ok<SAGROW>
            report(labels{end}, values{end}, bw, scs, mod);
        end
        series = repelem(labels(:), cellfun(@numel, values(:)));
        T = table(series, vertcat(values{:}), 'VariableNames', {'series', 'papr_db'});
        writetable(T, [outPath '.tmp'], 'FileType', 'text');
        movefile([outPath '.tmp'], outPath, 'f');
        fprintf('wrote %s\n', outPath);
    end
end

function report(label, v, bw, scs, mod)
fprintf('%3d MHz / %3d kHz %-5s %-28s n=%d median=%.3f mean=%.3f std=%.4f dB\n', ...
    bw, scs, mod, label, numel(v), median(v), mean(v), std(v));
end

function mcs = figure_mcs(ulDir, wfTag, mod, bw, scs)
% The rule otfs_ccdf_figures.py uses: median MCS of the 4 MB files with MOD.
d = dir(fullfile(ulDir, sprintf('5g_ul_%s_mcs=*_bw=%d_scs=%d_*_4MB.bin', wfTag, bw, scs)));
m = [];
for k = 1:numel(d)
    side = jsondecode(fileread(fullfile(d(k).folder, [d(k).name(1:end-4) '.json'])));
    if strcmpi(side.modulation, mod)
        m(end+1) = str2double(regexp(d(k).name, '_mcs=(\d+)_', 'tokens', 'once')); %#ok<AGROW>
    end
end
if isempty(m)
    error('gen_papr_otfs_burst_samples:NoFile', 'No 5G UL %s %s file at %d MHz / %d kHz.', wfTag, mod, bw, scs);
end
m = sort(m);
mcs = m(floor((numel(m) - 1) / 2) + 1);
end

function v = num_list(name)
raw = strtrim(getenv(name));
if isempty(raw), v = []; else, v = str2double(strsplit(raw, ',')); end
end

function v = str_list(name, default)
raw = strtrim(getenv(name));
if isempty(raw), v = default; else, v = upper(strtrim(strsplit(raw, ','))); end
end
