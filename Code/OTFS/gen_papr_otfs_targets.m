%% Measure OTFS PAPR targets and write papr_otfs_targets.csv
%
% The numbers pa_otfs matches generated files against, measured the way
% gen_papr_5g_targets measures NR (TODO.md item 10): bursts of about
% PAPR_TARGET_MS (8) ms at 4x the NR nominal rate, unfiltered, peak over
% mean of every sample (papr_burst_stream_db through papr_5g_trials, with the
% frame as the unit). A burst is a whole number of frames, the count nearest
% PAPR_TARGET_MS: at N = 32 and 15 kHz a frame is 2.29 ms, so 4 frames,
% 9.14 ms. The burst length is written to every row.
%
% Grid (decided 2026-11-30 and 2026-12-08): every NR channel in
% papr_5g_combos x N in {4, 8, 16, 32} x QPSK / 16QAM / 64QAM x pilot share
% {0, 1%, 10%}. Only 'full' mode exists for OTFS.
%
% The generator matches the MEDIAN, not the mean as the 5G and WiFi
% generators do: with an embedded pilot the PAPR is pinned and can be
% bimodal (20 MHz, N = 8, 10% pilot: 15% of bursts at 21.59 dB, 85% at
% 21.73 dB, each within 0.002 dB), and the mean then lies between the modes
% where no burst is. Without a pilot the two agree.
%
% Rows MERGE into papr_otfs_targets.csv as they are measured; a restart
% skips rows already present (PAPR_TARGET_FORCE=1 re-measures them).
% Filters: PAPR_TARGET_BW, PAPR_TARGET_SCS, PAPR_TARGET_N, PAPR_TARGET_MODS,
% PAPR_TARGET_SHARES (comma lists). Trials: PAPR_TARGET_TRIALS (300),
% reduced above 80 MHz to no fewer than PAPR_TARGET_MIN_TRIALS (80), as NR.
%
%   PAPR_TARGET_BW=20 PAPR_TARGET_SCS=15 matlab -batch "run('gen_papr_otfs_targets.m')"

clear variables; close all; clc;
scriptDir = fileparts(mfilename('fullpath'));
codeDir = fileparts(scriptDir);
addpath(scriptDir, fullfile(codeDir, '5G'), fullfile(codeDir, 'WiFi'), codeDir);

baseTrials = env_num('PAPR_TARGET_TRIALS', 300);
minTrials  = env_num('PAPR_TARGET_MIN_TRIALS', 80);
burstMs    = env_num('PAPR_TARGET_MS', 8);
osf        = env_num('PAPR_TARGET_OSF', 4);
force      = env_num('PAPR_TARGET_FORCE', 0) ~= 0;
bwFilter   = num_list('PAPR_TARGET_BW');
scsFilter  = num_list('PAPR_TARGET_SCS');
Ns         = pick(num_list('PAPR_TARGET_N'), [4 8 16 32]);
shares     = pick(num_list('PAPR_TARGET_SHARES'), [0 0.01 0.10]);
mods       = str_list('PAPR_TARGET_MODS', {'QPSK', '16QAM', '64QAM'});
combos     = papr_5g_combos();

varNames = {'waveform','n','modulation','pilot_share','bw','scs','mode', ...
            'median_db','mean_db','std_db','max_db','frames','burst_ms','trials'};
outPath = fullfile(scriptDir, 'papr_otfs_targets.csv');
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
    for N = Ns
        for im = 1:numel(mods)
            for share = shares
                key = key_of('otfs', N, mods{im}, share, bw, scs);
                if ~force && ~isempty(T) && any(row_keys(T) == key)
                    nSkipped = nSkipped + 1;
                    continue;
                end
                info = papr_otfs_config(bw, scs, N, mods{im}, share, osf);
                plan = papr_otfs_stream_plan(info);
                frameMs = 1000 * N / (info.symbolsPerSubframe * 1000);
                nFrames = max(1, round(burstMs / frameMs));
                seeds = randi([1 2^20], trials, 1);
                [papr_db, ~, workerCap] = papr_5g_trials(nFrames, seeds, plan, [], workerCap);
                papr_db = papr_db(isfinite(papr_db));
                row = {'otfs', N, info.modulation, share, bw, scs, 'full', ...
                       median(papr_db), mean(papr_db), std(papr_db), max(papr_db), nFrames, nFrames * frameMs, numel(papr_db)};
                fprintf('OTFS N=%-2d %-5s pilot %4.1f%% @ %3d MHz / %3d kHz: %d frames (%.2f ms), n=%d, median=%.3f mean=%.3f std=%.4f max=%.3f dB\n', ...
                    N, info.modulation, 100*share, bw, scs, nFrames, nFrames * frameMs, ...
                    numel(papr_db), row{8}, row{9}, row{10}, row{11});
                T = upsert(T, cell2table(row, 'VariableNames', varNames));
                write_atomic(T, outPath);
                nMeasured = nMeasured + 1;
            end
        end
    end
end
fprintf('\nDone: %d row(s) measured, %d skipped; %s holds %d rows.\n', ...
    nMeasured, nSkipped, outPath, height(T));

function k = key_of(wf, N, m, s, bw, scs)
k = compose("%s|%d|%s|%.4f|%d|%d", lower(string(wf)), N, upper(string(m)), s, bw, scs);
end

function k = row_keys(T)
k = strings(height(T), 1);
for r = 1:height(T)
    k(r) = key_of(T.waveform{r}, T.n(r), T.modulation{r}, T.pilot_share(r), T.bw(r), T.scs(r));
end
end

function T = upsert(T, row)
if isempty(T)
    T = row;
    return;
end
T(row_keys(T) == row_keys(row), :) = [];
T = sortrows([T; row], {'scs', 'bw', 'n', 'modulation', 'pilot_share'});
end

function write_atomic(T, outPath)
tmp = [outPath '.tmp'];
writetable(T, tmp, 'FileType', 'text', 'Delimiter', ',');
[ok, msg] = movefile(tmp, outPath, 'f');
if ~ok
    error('gen_papr_otfs_targets:WriteFailed', 'Could not update %s: %s', outPath, msg);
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
