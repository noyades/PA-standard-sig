function result = papr_wifi_request(requestPath, outDir)
%PAPR_WIFI_REQUEST Make a WiFi file at a requested PAPR (TODO item 14, WiFi request path).
%   RESULT = PAPR_WIFI_REQUEST(REQUESTPATH, OUTDIR) reads a request JSON
%   (written by scripts/wifi_request.js from a "Request a WiFi signal"
%   issue) and searches for a seed whose loop meets the requested PAPR,
%   with the same per-candidate steps as the pa_wifi_*.m generators
%   (PAPR_WIFI_SETUP, PAPR_WIFI_CANDIDATE, PAPR_WIFI_EXPORT). It writes, in
%   OUTDIR, the file and its sidecar under the generators' own names
%   (wifi<N>_mcs=..._bw=..._osf=2_<mb>MB.bin/.json, so VALIDATE_WIFI_FILE
%   reads them as it reads a library file), and result.json.
%
%   The request:
%     phy 'ht' | 'vht' | 'he' | 'eht'; bandwidthMHz; mcs; mb 4 | 8;
%     target {kind: 'mean'} for the library's measured mean PAPR of this
%     configuration (data field, 4x oversampled), or {kind: 'db', value};
%     tolDb in target; searchSeed: seeds the stream the candidate seeds are
%     drawn from, so a search can be repeated; maxAttempts.
%   Fixed as in the library: one spatial stream, 16 us idle, the
%   generators' payload rule (1.5 ms at an approximate rate for HT and VHT,
%   300 data symbols for HE and EHT, shortened only to fit the memory).
%
%   RESULT (also result.json): ok, file, seed, scramblerInit, attempts,
%   paprDb, target (kind, value, tolDb), targetMeanDb, targetStdDb,
%   seconds, and message when ok is false.
%
%   See also PAPR_WIFI_REGENERATE, VALIDATE_WIFI_FILE.

addpath(fileparts(mfilename('fullpath')));
t0 = tic;

req = jsondecode(fileread(requestPath));
phy = lower(req.phy);
gen = struct('ht', 4, 'vht', 5, 'he', 6, 'eht', 7);
if ~isfield(gen, phy)
    error('papr_wifi_request:Phy', 'Unknown phy %s; expected ht, vht, he or eht.', req.phy);
end
prep = papr_wifi_setup(struct('standard', phy, 'bandwidthMHz', req.bandwidthMHz, ...
    'mcs', req.mcs, 'mb', req.mb));

[meanDb, stdDb, nTarget] = papr_target(phy, req.mcs, req.bandwidthMHz, prep.modeTag);
switch req.target.kind
    case 'mean'
        targetDb = meanDb;
    case 'db'
        targetDb = req.target.value;
    otherwise
        error('papr_wifi_request:Target', 'Unknown target kind %s.', req.target.kind);
end
tol = req.target.tolDb;
fprintf('Request: WiFi %d (%s) MCS %d @ %d MHz, %g MB; target %.4f dB +/- %.3f (library mean %.3f, std %.3f, n=%d)\n', ...
    gen.(phy), upper(phy), req.mcs, req.bandwidthMHz, req.mb, targetDb, tol, meanDb, stdDb, nTarget);
fprintf('Layout: %d packets of %d data symbols, %d payload octets, pad %d samples.\n', ...
    prep.numPackets, prep.fit.symbols, prep.fit.octets, prep.nPad);

% Candidate seeds come from their own stream, seeded by the request, so the
% search can be repeated; each candidate draws its payload and scrambler
% init from its own seed. Same seed range as the generators.
rs = RandStream('mt19937ar', 'Seed', req.searchSeed);
stats = [];
result = struct('ok', false, 'file', '', 'seed', NaN, 'scramblerInit', NaN, 'attempts', 0, 'paprDb', NaN, ...
    'target', struct('kind', req.target.kind, 'value', targetDb, 'tolDb', tol), ...
    'targetMeanDb', meanDb, 'targetStdDb', stdDb, 'seconds', NaN, 'message', '');
for attempt = 1:req.maxAttempts
    seed = randi(rs, [1 2^20]);
    [loop, paprDb, stats, ~, scramblerInit] = papr_wifi_candidate(prep, seed, targetDb, tol, stats);
    if abs(paprDb - targetDb) <= tol
        result.ok = true;
        result.seed = seed;
        result.scramblerInit = scramblerInit;
        result.attempts = attempt;
        result.paprDb = paprDb;
        break
    end
    if mod(attempt, 50) == 0
        fprintf('  %d attempts, %.0f s\n', attempt, toc(t0));
    end
end
result.attempts = max(result.attempts, attempt);
if ~exist(outDir, 'dir')
    mkdir(outDir);
end
if ~result.ok
    result.seconds = toc(t0);
    result.message = sprintf('No seed within %.3f dB of %.4f dB in %d attempts.', tol, targetDb, req.maxAttempts);
    write_json(fullfile(outDir, 'result.json'), result);
    fprintf('%s\n', result.message);
    return
end
fprintf('Seed %d on attempt %d: PAPR %.4f dB (%.0f s)\n', result.seed, result.attempts, result.paprDb, toc(t0));

data = papr_wifi_export(prep, loop);
base = sprintf('wifi%d_mcs=%d_bw=%d_osf=%g_%dMB', gen.(phy), req.mcs, req.bandwidthMHz, prep.ex.osf, req.mb);
fid = fopen(fullfile(outDir, [base '.bin']), 'w');
fwrite(fid, data, 'single');
fclose(fid);
papr_wifi_sidecar(prep, fullfile(outDir, [base '.json']), result.seed, result.scramblerInit, ...
    result.paprDb, meanDb, stdDb);

result.file = [base '.bin'];
result.seconds = toc(t0);
write_json(fullfile(outDir, 'result.json'), result);
end

function write_json(p, s)
fid = fopen(p, 'w');
fwrite(fid, jsonencode(s, 'PrettyPrint', true), 'char');
fclose(fid);
end
