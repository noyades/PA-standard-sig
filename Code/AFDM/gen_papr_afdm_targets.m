%% Measure AFDM PAPR targets and write papr_afdm_targets.csv
%
% The numbers pa_afdm matches generated files against, measured exactly as
% gen_papr_otfs_targets measures OTFS (TODO.md item 11): bursts of
% PAPR_TARGET_MS (8) ms at 4x the NR nominal rate, unfiltered, peak over
% mean of every sample (papr_burst_stream_db through papr_5g_trials, with
% the AFDM symbol as the unit). One AFDM symbol per NR symbol duration, so
% an 8 ms burst is 8 x 14 x SCS/15 symbols at every channel.
%
% Grid (decided 2026-12-08): every NR channel in papr_5g_combos x
% QPSK / 16QAM / 64QAM x pilot share {0, 1%, 10%}; c1 = 3/(2N) and
% c2 = sqrt(2)/N fixed (PAPR_AFDM_CONFIG). Only 'full' mode exists.
%
% The generator matches the MEDIAN, as for OTFS, so the two families are
% matched to the same statistic. For AFDM the pilot does not pin PAPR and
% the median and mean agree closely.
%
% Rows MERGE into papr_afdm_targets.csv as they are measured; a restart
% skips rows already present (PAPR_TARGET_FORCE=1 re-measures them).
% Filters: PAPR_TARGET_BW, PAPR_TARGET_SCS, PAPR_TARGET_MODS,
% PAPR_TARGET_SHARES (comma lists). Trials: PAPR_TARGET_TRIALS (300),
% reduced above 80 MHz to no fewer than PAPR_TARGET_MIN_TRIALS (80), as NR.
%
%   PAPR_TARGET_BW=20 PAPR_TARGET_SCS=15 matlab -batch "run('gen_papr_afdm_targets.m')"

clear variables; close all; clc;
scriptDir = fileparts(mfilename('fullpath'));
codeDir = fileparts(scriptDir);
addpath(scriptDir, fullfile(codeDir, 'OTFS'), fullfile(codeDir, '5G'), fullfile(codeDir, 'WiFi'), codeDir);

baseTrials = env_num('PAPR_TARGET_TRIALS', 300);
minTrials  = env_num('PAPR_TARGET_MIN_TRIALS', 80);
burstMs    = env_num('PAPR_TARGET_MS', 8);
osf        = env_num('PAPR_TARGET_OSF', 4);
force      = env_num('PAPR_TARGET_FORCE', 0) ~= 0;
bwFilter   = num_list('PAPR_TARGET_BW');
scsFilter  = num_list('PAPR_TARGET_SCS');
shares     = pick(num_list('PAPR_TARGET_SHARES'), [0 0.01 0.10]);
mods       = str_list('PAPR_TARGET_MODS', {'QPSK', '16QAM', '64QAM'});
combos     = papr_5g_combos();

varNames = {'waveform','modulation','pilot_share','bw','scs','mode', ...
            'median_db','mean_db','std_db','max_db','symbols','burst_ms','trials'};
outPath = fullfile(scriptDir, 'papr_afdm_targets.csv');
if isfile(outPath)
    T = readtable(outPath, 'TextType', 'char');
    T = T(:, varNames);
    fprintf('%d rows in %s; %s.\n', height(T), outPath, ...
        ternary(force, 'rows in this sweep will be re-measured', 'rows already present are skipped'));
else
    T = [];
end

nMeasured = 0; nSkipped = 0;
for ic = 1:size(combos, 1)
    scs = combos(ic, 1); bw = combos(ic, 2);
    if (~isempty(bwFilter) && ~ismember(bw, bwFilter)) || (~isempty(scsFilter) && ~ismember(scs, scsFilter))
        continue;
    end
    trials = max(minTrials, round(baseTrials * min(1, 80/bw)));
    workerCap = Inf;
    for im = 1:numel(mods)
        for share = shares
            key = key_of('afdm', mods{im}, share, bw, scs);
            if ~force && ~isempty(T) && any(row_keys(T) == key)
                nSkipped = nSkipped + 1;
                continue;
            end
            info = papr_afdm_config(bw, scs, mods{im}, share, osf);
            plan = papr_afdm_stream_plan(info);
            nSym = round(burstMs * info.symbolsPerSubframe);
            seeds = randi([1 2^20], trials, 1);
            [papr_db, ~, workerCap] = papr_5g_trials(nSym, seeds, plan, [], workerCap);
            papr_db = papr_db(isfinite(papr_db));
            row = {'afdm', info.modulation, share, bw, scs, 'full', ...
                   median(papr_db), mean(papr_db), std(papr_db), max(papr_db), nSym, burstMs, numel(papr_db)};
            fprintf('AFDM %-5s pilot %4.1f%% @ %3d MHz / %3d kHz: %d symbols (%.2f ms), n=%d, median=%.3f mean=%.3f std=%.4f max=%.3f dB\n', ...
                info.modulation, 100*share, bw, scs, nSym, burstMs, ...
                numel(papr_db), row{7}, row{8}, row{9}, row{10});
            T = upsert(T, cell2table(row, 'VariableNames', varNames));
            write_atomic(T, outPath);
            nMeasured = nMeasured + 1;
        end
    end
end
fprintf('\nDone: %d row(s) measured, %d skipped; %s holds %d rows.\n', ...
    nMeasured, nSkipped, outPath, height(T));

function k = key_of(wf, m, s, bw, scs)
k = compose("%s|%s|%.4f|%d|%d", lower(string(wf)), upper(string(m)), s, bw, scs);
end

function k = row_keys(T)
k = strings(height(T), 1);
for r = 1:height(T)
    k(r) = key_of(T.waveform{r}, T.modulation{r}, T.pilot_share(r), T.bw(r), T.scs(r));
end
end

function T = upsert(T, row)
if isempty(T)
    T = row;
    return;
end
T(row_keys(T) == row_keys(row), :) = [];
T = sortrows([T; row], {'scs', 'bw', 'modulation', 'pilot_share'});
end

function write_atomic(T, outPath)
tmp = [outPath '.tmp'];
writetable(T, tmp, 'FileType', 'text', 'Delimiter', ',');
[ok, msg] = movefile(tmp, outPath, 'f');
if ~ok
    error('gen_papr_afdm_targets:WriteFailed', 'Could not update %s: %s', outPath, msg);
end
end

function v = num_list(name)
raw = strtrim(getenv(name));
if isempty(raw)
    v = [];
else
    v = str2double(strsplit(raw, ','));
end
end

function v = pick(v, default)
if isempty(v)
    v = default;
end
end

function v = str_list(name, default)
raw = strtrim(getenv(name));
if isempty(raw)
    v = default;
else
    v = upper(strtrim(strsplit(raw, ',')));
end
end

function s = ternary(c, a, b)
if c, s = a; else, s = b; end
end
