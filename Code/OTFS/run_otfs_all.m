function run_otfs_all()
%RUN_OTFS_ALL Generate OTFS files with pa_otfs over a grid of settings.
%   RUN_OTFS_ALL() runs pa_otfs once per (channel, N, modulation, pilot
%   share) in one MATLAB session, so the parallel pool stays warm. Files
%   that already exist are skipped, so the sweep can be stopped and
%   restarted. Each file runs in its own try/catch: one failure is logged
%   and the sweep moves on.
%
%   pa_otfs begins with "clear variables", so it is run in the base
%   workspace through evalin, as RUN_5G_ALL does, to keep this loop's state.
%
%   Filters, all comma lists read from the shell (default: everything):
%     PAPR_ALL_BW, PAPR_ALL_SCS   channels of PAPR_5G_COMBOS
%     PAPR_ALL_N                  [4 8 16 32]
%     PAPR_ALL_MODS               QPSK,16QAM,64QAM
%     PAPR_ALL_SHARES             0,0.01,0.1
%     PAPR_ALL_MB                 [4]
%   PAPR_SIG_DIR and PAPR_GEN_* pass straight through to pa_otfs.
%
%     PAPR_ALL_BW=20 matlab -batch "run_otfs_all"
%
%   Progress goes to run_otfs_all.log next to this file.
%
%   See also PA_OTFS, VALIDATE_OTFS, GEN_PAPR_OTFS_TARGETS.

scriptDir = fileparts(mfilename('fullpath'));
codeDir = fileparts(scriptDir);
addpath(scriptDir, fullfile(codeDir, '5G'), fullfile(codeDir, 'WiFi'), codeDir);
repoRoot = fileparts(codeDir);
sigPath = strtrim(getenv('PAPR_SIG_DIR'));
if isempty(sigPath)
    sigPath = fullfile(repoRoot, 'Signals', 'Speculative', 'OTFS');
end
scriptPath = fullfile(scriptDir, 'pa_otfs.m');

combos = papr_5g_combos();
bwF = num_list('PAPR_ALL_BW');
scsF = num_list('PAPR_ALL_SCS');
if ~isempty(bwF),  combos = combos(ismember(combos(:,2), bwF), :);  end
if ~isempty(scsF), combos = combos(ismember(combos(:,1), scsF), :); end
Ns = pick(num_list('PAPR_ALL_N'), [4 8 16 32]);
shares = pick(num_list('PAPR_ALL_SHARES'), [0 0.01 0.10]);
mbs = pick(num_list('PAPR_ALL_MB'), 4);
mods = upper(strtrim(strsplit(strtrim(getenv('PAPR_ALL_MODS')), ',')));
if isempty(mods{1}), mods = {'QPSK', '16QAM', '64QAM'}; end

logID = fopen(fullfile(scriptDir, 'run_otfs_all.log'), 'a');
cleanupLog = onCleanup(@() fclose(logID));
say = @(varargin) log_line(logID, varargin{:});

jobs = struct('bw', {}, 'scs', {}, 'N', {}, 'mod', {}, 'share', {}, 'mb', {});
nSkipped = 0;
for ic = 1:size(combos, 1)
    for N = Ns
        for im = 1:numel(mods)
            for share = shares
                for mb = mbs
                    job = struct('bw', combos(ic,2), 'scs', combos(ic,1), 'N', N, ...
                        'mod', mods{im}, 'share', share, 'mb', mb);
                    if file_done(sigPath, job)
                        nSkipped = nSkipped + 1;
                    else
                        jobs(end+1) = job; %#ok<AGROW>
                    end
                end
            end
        end
    end
end
say('run_otfs_all: %d file(s) to make, %d already present, into %s', numel(jobs), nSkipped, sigPath);

envNames = {'PAPR_BW', 'PAPR_SCS', 'PAPR_OTFS_N', 'PAPR_MOD', 'PAPR_PILOT_SHARE', 'PAPR_MB'};
envSaved = cellfun(@getenv, envNames, 'UniformOutput', false);
cleanupEnv = onCleanup(@() cellfun(@setenv, envNames, envSaved));

nOk = 0; nFail = 0;
tSweep = tic;
for j = 1:numel(jobs)
    job = jobs(j);
    setenv('PAPR_BW', num2str(job.bw));
    setenv('PAPR_SCS', num2str(job.scs));
    setenv('PAPR_OTFS_N', num2str(job.N));
    setenv('PAPR_MOD', job.mod);
    setenv('PAPR_PILOT_SHARE', num2str(job.share));
    setenv('PAPR_MB', num2str(job.mb));
    say('[%d/%d] start %s', j, numel(jobs), label(job));
    tJob = tic;
    try
        evalin('base', sprintf('run(''%s'');', strrep(scriptPath, '''', '''''')));
        if ~file_done(sigPath, job)
            error('run_otfs_all:NoFile', 'no file written');
        end
        nOk = nOk + 1;
        say('[%d/%d] done  %s (%.1f min)', j, numel(jobs), label(job), toc(tJob)/60);
    catch err
        nFail = nFail + 1;
        say('[%d/%d] FAIL  %s: %s', j, numel(jobs), label(job), err.message);
    end
end
say('run_otfs_all finished: %d ok, %d failed, %.1f min.', nOk, nFail, toc(tSweep)/60);
end

function tf = file_done(sigPath, job)
pat = sprintf('otfs_N=%d_mod=%s_pilot=%g_bw=%d_scs=%d_*_%gMB', ...
    job.N, lower(job.mod), 100*job.share, job.bw, job.scs, job.mb);
bins = dir(fullfile(sigPath, [pat '.bin']));
tf = false;
for k = 1:numel(bins)
    [~, base] = fileparts(bins(k).name);
    tf = tf || isfile(fullfile(sigPath, [base '.json']));
end
end

function s = label(job)
s = sprintf('OTFS N=%d %s pilot %g%% @ %d MHz / %d kHz, %g MB', ...
    job.N, job.mod, 100*job.share, job.bw, job.scs, job.mb);
end

function log_line(fid, varargin)
msg = sprintf('%s  %s', datestr(now, 'yyyy-mm-dd HH:MM:SS'), sprintf(varargin{:})); %#ok<TNOW1,DATST>
fprintf('%s\n', msg);
fprintf(fid, '%s\n', msg);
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
