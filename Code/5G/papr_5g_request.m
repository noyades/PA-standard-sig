function result = papr_5g_request(requestPath, outDir)
%PAPR_5G_REQUEST Make a 5G NR file at a requested PAPR (TODO item 14, NR request path).
%   RESULT = PAPR_5G_REQUEST(REQUESTPATH, OUTDIR) reads a request JSON
%   (written by scripts/nr_request.js from a "Request a 5G NR signal" issue)
%   and searches for a seed whose loop meets the requested PAPR, with the
%   same per-candidate steps as pa_5G_dl.m / pa_5G_ul.m (PAPR_5G_SETUP,
%   PAPR_5G_CANDIDATE, PAPR_5G_EXPORT). It writes, in OUTDIR, the file and a
%   sidecar under the generator's own names (5g_<dir>_..._<mb>MB.bin/.json,
%   so VALIDATE_5G_FILE reads them as it reads a library file), and
%   result.json.
%
%   The request:
%     direction 'dl' | 'ul'; waveform 'cp-ofdm' | 'dft-s-ofdm' (ul only);
%     bandwidthMHz, scsKHz, mcs (64QAM table, as the library); mb 4 | 8;
%     target {kind: 'mean'} for the library's measured mean PAPR of this
%     configuration, or {kind: 'db', value}; tolDb in target;
%     searchSeed: seeds the stream the candidate seeds are drawn from, so a
%     search can be repeated; maxAttempts.
%   Fixed as in the library: SSB and PDCCH on (dl), pi/2-BPSK off and every
%   slot allocated (ul), frequency range from the defaults.
%
%   RESULT (also result.json): ok, file, seed, attempts, paprDb, target
%   (kind, value, tolDb), targetMeanDb, targetStdDb, seconds, and message
%   when ok is false.
%
%   See also PAPR_5G_REGENERATE, VALIDATE_5G_FILE.

scriptDir = fileparts(mfilename('fullpath'));
addpath(scriptDir, fullfile(fileparts(scriptDir), 'WiFi'));
t0 = tic;

req = jsondecode(fileread(requestPath));
direction = lower(req.direction);
waveform = lower(req.waveform);
if strcmp(direction, 'dl') && ~strcmp(waveform, 'cp-ofdm')
    error('papr_5g_request:Waveform', 'Downlink is CP-OFDM only.');
end
spec = struct('direction', direction, 'bandwidthMHz', req.bandwidthMHz, 'scsKHz', req.scsKHz, ...
    'mcs', req.mcs, 'mcsTable', '64QAM', 'frequencyRange', '', 'mb', req.mb);
if strcmp(direction, 'ul')
    spec.transformPrecoding = strcmp(waveform, 'dft-s-ofdm');
    spec.pi2bpsk = false;
    spec.slotAllocation = [];
    spec.period = [];
else
    spec.ssb = true;
    spec.pdcch = true;
end
prep = papr_5g_setup(spec);
info = prep.info;

[meanDb, stdDb, nTarget] = papr_5g_target(direction, waveform, '64QAM', req.mcs, ...
    req.bandwidthMHz, req.scsKHz, prep.modeTag);
switch req.target.kind
    case 'mean'
        targetDb = meanDb;
    case 'db'
        targetDb = req.target.value;
    otherwise
        error('papr_5g_request:Target', 'Unknown target kind %s.', req.target.kind);
end
tol = req.target.tolDb;
fprintf('Request: %s %s MCS %d @ %d MHz / %d kHz, %g MB; target %.4f dB +/- %.3f (library mean %.3f, std %.3f, n=%d)\n', ...
    upper(direction), waveform, req.mcs, req.bandwidthMHz, req.scsKHz, req.mb, targetDb, tol, ...
    meanDb, stdDb, nTarget);

% Candidate seeds come from their own stream, seeded by the request, so
% the search can be repeated; papr_5g_generate reseeds the global stream
% from each candidate seed. Same seed range as the generators.
rs = RandStream('mt19937ar', 'Seed', req.searchSeed);
stats = [];
result = struct('ok', false, 'file', '', 'seed', NaN, 'attempts', 0, 'paprDb', NaN, ...
    'target', struct('kind', req.target.kind, 'value', targetDb, 'tolDb', tol), ...
    'targetMeanDb', meanDb, 'targetStdDb', stdDb, 'seconds', NaN, 'message', '');
for attempt = 1:req.maxAttempts
    seed = randi(rs, [1 2^20]);
    [loop, paprDb, stats] = papr_5g_candidate(prep, seed, targetDb, tol, stats);
    if abs(paprDb - targetDb) <= tol
        result.ok = true;
        result.seed = seed;
        result.attempts = attempt;
        result.paprDb = paprDb;
        break
    end
end
result.attempts = max(result.attempts, attempt);
if ~result.ok
    result.seconds = toc(t0);
    result.message = sprintf('No seed within %.3f dB of %.4f dB in %d attempts.', tol, targetDb, req.maxAttempts);
    write_json(fullfile(outDir, 'result.json'), result);
    fprintf('%s\n', result.message);
    return
end
fprintf('Seed %d on attempt %d: PAPR %.4f dB\n', result.seed, result.attempts, result.paprDb);

data = papr_5g_export(prep, loop);
if strcmp(direction, 'ul')
    tag = sprintf('%s_mcs=%d_bw=%d_scs=%d', strrep(waveform, '-', ''), req.mcs, req.bandwidthMHz, req.scsKHz);
else
    tag = sprintf('mcs=%d_bw=%d_scs=%d', req.mcs, req.bandwidthMHz, req.scsKHz);
end
base = sprintf('5g_%s_%s_osf=%g_fs=%.2fMSps_%gMB', direction, tag, prep.ex.osf, prep.ex.fs/1e6, req.mb);
if ~exist(outDir, 'dir')
    mkdir(outDir);
end
fid = fopen(fullfile(outDir, [base '.bin']), 'w');
fwrite(fid, data, 'single');
fclose(fid);

% The sidecar of pa_5G_dl.m / pa_5G_ul.m, field for field, so
% VALIDATE_5G_FILE and PAPR_5G_REGENERATE read it as a library file's.
fit = prep.fit;
side = struct('standard', '5G NR', 'direction', direction, 'waveform', waveform, ...
    'frequencyRange', info.frequencyRange, 'bandwidthMHz', req.bandwidthMHz, 'scsKHz', req.scsKHz, ...
    'numRB', info.nrb, 'mcs', req.mcs, 'mcsTable', '64QAM', ...
    'modulation', info.modulation, 'codeRate', info.codeRate, ...
    'oversampling', prep.ex.osf, 'sampleRateHz', prep.ex.fs, 'generationOversampling', prep.osf, ...
    'burstSubframes', fit.subframes, 'burstSamples', fit.burstSamples, 'exportSamples', prep.ex.samples, ...
    'padSamples', fit.padSamples, 'airtimeReduced', fit.reduced);
if strcmp(direction, 'ul')
    side.transformPrecoding = info.transformPrecoding;
    side.pi2bpsk = false;
    side.slotAllocation = info.slotAllocation;
    side.period = info.period;
else
    side.ssb = true;
    side.pdcch = true;
end
side.measureMode = prep.modeTag;
side.paprDb = result.paprDb;
side.targetMeanDb = meanDb;
side.targetStdDb = stdDb;
side.txFilterPassHz = prep.passHz;
side.txFilterStopHz = prep.stopHz;
side.txShaping = 'papr_cp_shape+crossfade';
side.format = 'float32 interleaved I,Q, peak 1.0';
side.seed = result.seed;
write_json(fullfile(outDir, [base '.json']), side);

result.file = [base '.bin'];
result.seconds = toc(t0);
write_json(fullfile(outDir, 'result.json'), result);
end

function write_json(p, s)
fid = fopen(p, 'w');
fwrite(fid, jsonencode(s, 'PrettyPrint', true), 'char');
fclose(fid);
end
