%% Generate one OTFS reference file (non-standard; TODO.md item 10)
%  OTFS on NR numerology, matched to a measured PAPR target and exported
%  like the 5G NR files: same generation rate (4x NR nominal), PAPR
%  definition, transmit filter, cyclic-prefix shaping, export rate, memory
%  budget and file format. Structure follows the runGen section of
%  pa_5G_ul.m; see papr_otfs_config for every OTFS-specific choice.
%
%  The match is to the target's median, not its mean (see
%  gen_papr_otfs_targets): pilot-pinned PAPR can be bimodal.
%
%  OTFS has no standard. The sidecar marks the file non-standard
%  ("standard": "OTFS (non-standard)", "nonStandard": true) and records
%  every parameter a receiver needs; papr_otfs_demod is the receiver the
%  file is defined against, and validate_otfs_file rebuilds it from the
%  sidecar.
%
%  Shell overrides (defaults in brackets):
%    PAPR_BW [20] MHz, PAPR_SCS [15] kHz, PAPR_OTFS_N [8],
%    PAPR_MOD [QPSK | 16QAM | 64QAM], PAPR_PILOT_SHARE [0] (fraction, e.g. 0.1),
%    PAPR_MB [4], PAPR_GEN_ATTEMPTS [2000], PAPR_GEN_LOCAL_TRIALS [100],
%    PAPR_SIG_DIR [Signals/Speculative/OTFS] (output folder, for test runs).
%
%  Run:  matlab -batch "run('Code/OTFS/pa_otfs.m')"

clear variables; close all; clc;
scriptDir = fileparts(mfilename('fullpath'));
codeDir = fileparts(scriptDir);
addpath(scriptDir, fullfile(codeDir, '5G'), fullfile(codeDir, 'WiFi'), codeDir);
repoRoot = fileparts(codeDir);
sigPath = strtrim(getenv('PAPR_SIG_DIR'));     % override for test runs
if isempty(sigPath)
    sigPath = fullfile(repoRoot, 'Signals', 'Speculative', 'OTFS');
end

osf = 4;                                        % generation / PAPR-matching rate
BW    = env_num('PAPR_BW', 20);
SCS   = env_num('PAPR_SCS', 15);
N     = env_num('PAPR_OTFS_N', 8);
MOD   = upper(strtrim(getenv('PAPR_MOD')));
if isempty(MOD), MOD = 'QPSK'; end
SHARE = env_num('PAPR_PILOT_SHARE', 0);
target_mbytes = env_num('PAPR_MB', 4);
bytes_per_sample = 8;                           % float32 I + float32 Q
tolerance_db = 0.05;
max_attempts = env_num('PAPR_GEN_ATTEMPTS', 2000);
localTrials = env_num('PAPR_GEN_LOCAL_TRIALS', 100);

info = papr_otfs_config(BW, SCS, N, MOD, SHARE, osf);
fprintf('runGen: OTFS N=%d %s pilot %g%% @ %d MHz / %d kHz, M=%d (%d RB), fs=%.2f MS/s, %g MB\n', ...
    N, info.modulation, 100*SHARE, BW, SCS, info.M, info.nrb, info.fs/1e6, target_mbytes);

ex = papr_export_rate(info.fsNominal, info.fs, (target_mbytes * 1024 * 1024) / bytes_per_sample);
fit = papr_otfs_fit_airtime(info, ex.genSamples);
loopLen = ex.genSamples;
fprintf('Export: %.2f MS/s (%gx), %d samples. Burst: %d frame(s) = %.3f ms, %d padding samples at %gx.\n', ...
    ex.fs/1e6, ex.osf, ex.samples, fit.numFrames, fit.airtimeUs/1000, fit.padSamples, osf);

% PAPR over the burst, every sample: the 'full' definition the targets use.
meta = struct('unitLen', fit.burstSamples, 'dataRanges', [0, fit.burstSamples - 1]);
paprFn = @(b) papr_burst_db(b, meta, 1, false);

try
    [target_papr_db, target_std_papr_db, nTarget, target_mean_papr_db] = papr_otfs_target(N, info.modulation, SHARE, BW, SCS);
    fprintf('Target (n=%d): median=%.3f dB, mean=%.3f dB, std=%.3f dB\n', nTarget, target_papr_db, target_mean_papr_db, target_std_papr_db);
catch err
    if ~any(strcmp(err.identifier, {'papr_otfs_target:NoEntry', 'papr_otfs_target:MissingTable'}))
        rethrow(err);
    end
    fprintf('%s\nMeasuring a local target over %d bursts of %d frame(s) instead.\n', ...
        err.message, localTrials, fit.numFrames);
    seedsL = randi([1 2^20], localTrials, 1);
    localPapr = zeros(localTrials, 1);
    parfor t = 1:localTrials
        localPapr(t) = paprFn(papr_otfs_frames(info, fit.numFrames, 0, seedsL(t)));
    end
    target_papr_db = median(localPapr);
    target_mean_papr_db = mean(localPapr);
    target_std_papr_db = std(localPapr);
    nTarget = localTrials;
    fprintf('Local target (n=%d): median=%.3f dB, mean=%.3f dB, std=%.3f dB\n', nTarget, target_papr_db, target_mean_papr_db, target_std_papr_db);
end

passHz = (6*info.nrb + 0.5) * SCS * 1e3;        % the 5G transmit filter
stopHz = BW * 1e6 / 2;
free = papr_otfs_free_mask(fit.map, loopLen);
shapeStats = [];
matched = false;
for attempt = 1:max_attempts
    seed = randi([1 2^20]);
    tx = papr_otfs_frames(info, fit.numFrames, 0, seed);
    ideal = papr_otfs_crossfade([tx; zeros(fit.padSamples, 1)], fit.map);
    [loop, current_papr_db, shapeStats] = papr_shape_loop(ideal, info.fs, passHz, stopHz, ...
        free, fit.burstSamples, paprFn, target_papr_db, tolerance_db, shapeStats, 0.01);
    if abs(current_papr_db - target_papr_db) > tolerance_db
        continue;
    end
    matched = true;
    fprintf('Success on attempt %d! Matched PAPR: %.3f dB\n', attempt, current_papr_db);
    pin = papr_otfs_pilot_pin(loop(1:fit.burstSamples), info, fit.map, seed);
    if pin.pilotPinned
        warning('pa_otfs:PilotPinnedPAPR', ...
            ['The burst maximum lies in a pilot pulse (the pilot alone sets %.2f of the %.2f dB). ' ...
             'This PAPR is set by the embedded pilot, not by OTFS; the sidecar records pilotPinned.'], ...
            pin.pilotOnlyPeakDb, current_papr_db);
    end

    out = papr_loop_resample(loop, ex.samples);
    out = out / max(abs(out));
    iq = zeros(2*numel(out), 1, 'single');
    iq(1:2:end) = real(out);
    iq(2:2:end) = imag(out);

    baseName = sprintf('otfs_N=%d_mod=%s_pilot=%g_bw=%d_scs=%d_osf=%g_fs=%.2fMSps_%gMB', ...
        N, lower(info.modulation), 100*SHARE, BW, SCS, ex.osf, ex.fs/1e6, target_mbytes);
    if ~exist(sigPath, 'dir')
        mkdir(sigPath);
    end
    fid = fopen(fullfile(sigPath, [baseName '.bin']), 'w');
    if fid < 0
        error('pa_otfs:CannotWrite', 'Could not open %s for writing.', fullfile(sigPath, [baseName '.bin']));
    end
    fwrite(fid, iq, 'single');
    fclose(fid);

    side = struct('standard', 'OTFS (non-standard)', 'nonStandard', true, 'waveform', 'otfs', ...
        'frequencyRange', info.frequencyRange, 'bandwidthMHz', BW, 'scsKHz', SCS, 'numRB', info.nrb, ...
        'delayBinsM', info.M, 'dopplerBinsN', N, 'modulation', info.modulation, ...
        'pulse', 'rectangular', 'prefix', 'one cyclic prefix per frame (sum of the N NR CPs)', ...
        'interpolation', 'frame body band-limited as one period from the critical-rate frame', ...
        'pilotShare', SHARE, 'pilotIndex1Based', info.pilotIndex, 'pilotEnergy', info.pilotEnergy, ...
        'guardDelayBins', [info.guardDelay(1) info.guardDelay(end)], ...
        'guardDopplerBins', [info.guardDoppler(1) info.guardDoppler(end)], 'guardBins', info.guardBins, ...
        'oversampling', ex.osf, 'sampleRateHz', ex.fs, 'generationOversampling', osf, ...
        'generationRateHz', info.fs, 'nfftAtGenerationRate', info.nfft, ...
        'frames', fit.numFrames, 'frameCpSamplesAtGenerationRate', fit.map.cpLen.', ...
        'burstSamples', fit.burstSamples, 'padSamples', fit.padSamples, 'exportSamples', ex.samples, ...
        'airtimeUs', fit.airtimeUs, 'measureMode', 'full', 'paprDb', current_papr_db, ...
        'targetMedianDb', target_papr_db, 'targetMeanDb', target_mean_papr_db, 'targetStdDb', target_std_papr_db, 'targetTrials', nTarget, ...
        'txFilterPassHz', passHz, 'txFilterStopHz', stopHz, 'txShaping', 'papr_cp_shape+crossfade', ...
        'format', 'float32 interleaved I,Q, peak 1.0', 'seed', seed, ...
        'seedScheme', 'frame f (0-based): rng(mod(seed*1000003+f, 2^32), ''twister''); papr_otfs_grid', ...
        'pilotPinned', pin.pilotPinned, 'pilotOnlyPeakDb', pin.pilotOnlyPeakDb);
    fid = fopen(fullfile(sigPath, [baseName '.json']), 'w');
    fwrite(fid, jsonencode(side, 'PrettyPrint', true), 'char');
    fclose(fid);
    fprintf('Wrote %s.bin and .json\n', fullfile(sigPath, baseName));
    break;
end
if ~matched
    error('pa_otfs:NoMatch', ...
        'No burst landed within %.2f dB of the %.3f dB median target in %d attempts (spread %.3f dB).', ...
        tolerance_db, target_papr_db, max_attempts, target_std_papr_db);
end
