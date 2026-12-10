%% Generate one AFDM reference file (non-standard; TODO.md item 11)
%  AFDM on NR numerology, matched to a measured PAPR target and exported
%  like the 5G NR and OTFS files: same generation rate (4x NR nominal), PAPR
%  definition, transmit filter, cyclic-prefix shaping, export rate, memory
%  budget and file format. Structure follows pa_otfs.m with the AFDM symbol
%  in place of the OTFS frame; see papr_afdm_config for every AFDM-specific
%  choice. The layout, airtime, crossfade and free-mask helpers are the OTFS
%  ones (Code/OTFS), used with one AFDM symbol per frame.
%
%  The match is to the target's median, as for OTFS.
%
%  AFDM has no standard. The sidecar marks the file non-standard
%  ("standard": "AFDM (non-standard)", "nonStandard": true) and records
%  every parameter a receiver needs; papr_afdm_demod is the receiver the
%  file is defined against, and validate_afdm_file rebuilds it from the
%  sidecar.
%
%  Shell overrides (defaults in brackets):
%    PAPR_BW [20] MHz, PAPR_SCS [15] kHz, PAPR_MOD [QPSK | 16QAM | 64QAM],
%    PAPR_PILOT_SHARE [0] (fraction, e.g. 0.1), PAPR_MB [4],
%    PAPR_GEN_ATTEMPTS [2000], PAPR_GEN_LOCAL_TRIALS [100],
%    PAPR_SIG_DIR [Signals/Speculative/AFDM] (output folder, for test runs).
%
%  Run:  matlab -batch "run('Code/AFDM/pa_afdm.m')"

clear variables; close all; clc;
scriptDir = fileparts(mfilename('fullpath'));
codeDir = fileparts(scriptDir);
addpath(scriptDir, fullfile(codeDir, 'OTFS'), fullfile(codeDir, '5G'), fullfile(codeDir, 'WiFi'), codeDir);
repoRoot = fileparts(codeDir);
sigPath = strtrim(getenv('PAPR_SIG_DIR'));     % override for test runs
if isempty(sigPath)
    sigPath = fullfile(repoRoot, 'Signals', 'Speculative', 'AFDM');
end

osf = 4;                                        % generation / PAPR-matching rate
BW    = env_num('PAPR_BW', 20);
SCS   = env_num('PAPR_SCS', 15);
MOD   = upper(strtrim(getenv('PAPR_MOD')));
if isempty(MOD), MOD = 'QPSK'; end
SHARE = env_num('PAPR_PILOT_SHARE', 0);
target_mbytes = env_num('PAPR_MB', 4);
bytes_per_sample = 8;                           % float32 I + float32 Q
tolerance_db = 0.05;
max_attempts = env_num('PAPR_GEN_ATTEMPTS', 2000);
localTrials = env_num('PAPR_GEN_LOCAL_TRIALS', 100);

info = papr_afdm_config(BW, SCS, MOD, SHARE, osf);
fprintf('runGen: AFDM %s pilot %g%% @ %d MHz / %d kHz, N=%d chirp subcarriers (%d RB), fs=%.2f MS/s, %g MB\n', ...
    info.modulation, 100*SHARE, BW, SCS, info.M, info.nrb, info.fs/1e6, target_mbytes);

ex = papr_export_rate(info.fsNominal, info.fs, (target_mbytes * 1024 * 1024) / bytes_per_sample);
fit = papr_otfs_fit_airtime(info, ex.genSamples);
loopLen = ex.genSamples;
fprintf('Export: %.2f MS/s (%gx), %d samples. Burst: %d symbol(s) = %.3f ms, %d padding samples at %gx.\n', ...
    ex.fs/1e6, ex.osf, ex.samples, fit.numFrames, fit.airtimeUs/1000, fit.padSamples, osf);

% PAPR over the burst, every sample: the 'full' definition the targets use.
meta = struct('unitLen', fit.burstSamples, 'dataRanges', [0, fit.burstSamples - 1]);
paprFn = @(b) papr_burst_db(b, meta, 1, false);

try
    [target_papr_db, target_std_papr_db, nTarget, target_mean_papr_db] = papr_afdm_target(info.modulation, SHARE, BW, SCS);
    fprintf('Target (n=%d): median=%.3f dB, mean=%.3f dB, std=%.3f dB\n', nTarget, target_papr_db, target_mean_papr_db, target_std_papr_db);
catch err
    if ~any(strcmp(err.identifier, {'papr_afdm_target:NoEntry', 'papr_afdm_target:MissingTable'}))
        rethrow(err);
    end
    fprintf('%s\nMeasuring a local target over %d bursts of %d symbol(s) instead.\n', ...
        err.message, localTrials, fit.numFrames);
    seedsL = randi([1 2^20], localTrials, 1);
    localPapr = zeros(localTrials, 1);
    parfor t = 1:localTrials
        localPapr(t) = paprFn(papr_afdm_symbols(info, fit.numFrames, 0, seedsL(t)));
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
    tx = papr_afdm_symbols(info, fit.numFrames, 0, seed);
    ideal = papr_otfs_crossfade([tx; zeros(fit.padSamples, 1)], fit.map);
    [loop, current_papr_db, shapeStats] = papr_shape_loop(ideal, info.fs, passHz, stopHz, ...
        free, fit.burstSamples, paprFn, target_papr_db, tolerance_db, shapeStats, 0.01);
    if abs(current_papr_db - target_papr_db) > tolerance_db
        continue;
    end
    % The peak must sit in data samples, not in the shaped half-CPs: the
    % validator allows 0.1 dB at the export rate, so hold 0.05 dB here.
    freePeakOverDb = 20*log10(max(abs(loop(free))) / max(abs(loop(~free))));
    if freePeakOverDb > 0.05
        fprintf('Attempt %d: PAPR matched but the peak is in shaped samples (+%.3f dB); retrying.\n', ...
            attempt, freePeakOverDb);
        continue;
    end
    matched = true;
    fprintf('Success on attempt %d! Matched PAPR: %.3f dB\n', attempt, current_papr_db);
    pin = papr_afdm_pilot_pin(loop(1:fit.burstSamples), info, fit.map, seed);
    if pin.pilotPinned
        warning('pa_afdm:PilotPinnedPAPR', ...
            'The pilot carries the burst maximum (%.2f dB burst PAPR); the sidecar records pilotPinned.', ...
            current_papr_db);
    end

    out = papr_loop_resample(loop, ex.samples);
    out = out / max(abs(out));
    iq = zeros(2*numel(out), 1, 'single');
    iq(1:2:end) = real(out);
    iq(2:2:end) = imag(out);

    baseName = sprintf('afdm_mod=%s_pilot=%g_bw=%d_scs=%d_osf=%g_fs=%.2fMSps_%gMB', ...
        lower(info.modulation), 100*SHARE, BW, SCS, ex.osf, ex.fs/1e6, target_mbytes);
    if ~exist(sigPath, 'dir')
        mkdir(sigPath);
    end
    fid = fopen(fullfile(sigPath, [baseName '.bin']), 'w');
    if fid < 0
        error('pa_afdm:CannotWrite', 'Could not open %s for writing.', fullfile(sigPath, [baseName '.bin']));
    end
    fwrite(fid, iq, 'single');
    fclose(fid);

    side = struct('standard', 'AFDM (non-standard)', 'nonStandard', true, 'waveform', 'afdm', ...
        'frequencyRange', info.frequencyRange, 'bandwidthMHz', BW, 'scsKHz', SCS, 'numRB', info.nrb, ...
        'chirpSubcarriersN', info.M, 'modulation', info.modulation, ...
        'c1', info.c1, 'c1Definition', '3/(2N)', 'c2', info.c2, 'c2Definition', 'sqrt(2)/N', ...
        'transform', 'critical-rate IDAFT s = Lambda_c1^H F^H Lambda_c2^H x (unitary F), band-limited to the N NR subcarriers', ...
        'prefix', 'NR cyclic prefix per AFDM symbol; equals the chirp-periodic prefix (N even, 2*N*c1 integer)', ...
        'symbolsPerNrSymbol', 1, ...
        'pilotShare', SHARE, 'pilotIndex1Based', info.pilotIndex, 'pilotEnergy', info.pilotEnergy, ...
        'guardHalfWidthQ', info.guardQ, 'guardLmax', info.lmax, 'guardBins', info.guardBins, ...
        'oversampling', ex.osf, 'sampleRateHz', ex.fs, 'generationOversampling', osf, ...
        'generationRateHz', info.fs, 'nfftAtGenerationRate', info.nfft, ...
        'cpPatternAtGenerationRate', info.cpPattern.', ...
        'symbols', fit.numFrames, ...
        'burstSamples', fit.burstSamples, 'padSamples', fit.padSamples, 'exportSamples', ex.samples, ...
        'airtimeUs', fit.airtimeUs, 'measureMode', 'full', 'paprDb', current_papr_db, ...
        'targetMedianDb', target_papr_db, 'targetMeanDb', target_mean_papr_db, 'targetStdDb', target_std_papr_db, 'targetTrials', nTarget, ...
        'txFilterPassHz', passHz, 'txFilterStopHz', stopHz, 'txShaping', 'papr_cp_shape+crossfade', ...
        'format', 'float32 interleaved I,Q, peak 1.0', 'seed', seed, ...
        'seedScheme', 'symbol t (0-based): rng(mod(seed*1000003+t, 2^32), ''twister''); papr_afdm_grid', ...
        'pilotPinned', pin.pilotPinned, 'pilotOnlyPeakDb', pin.pilotOnlyPeakDb);
    fid = fopen(fullfile(sigPath, [baseName '.json']), 'w');
    fwrite(fid, jsonencode(side, 'PrettyPrint', true), 'char');
    fclose(fid);
    fprintf('Wrote %s.bin and .json\n', fullfile(sigPath, baseName));
    break;
end
if ~matched
    error('pa_afdm:NoMatch', ...
        'No burst landed within %.2f dB of the %.3f dB median target in %d attempts (spread %.3f dB).', ...
        tolerance_db, target_papr_db, max_attempts, target_std_papr_db);
end
