function [data, info] = papr_5g_regenerate(jsonPath)
%PAPR_5G_REGENERATE Rebuild a published 5G NR file from its sidecar seed.
%   DATA = PAPR_5G_REGENERATE(JSONPATH) reads a .json sidecar written by
%   pa_5G_dl.m or pa_5G_ul.m and repeats that script's export steps for the
%   accepted seed only: papr_5g_generate at the generation rate, the idle
%   pad, papr_5g_crossfade, papr_cp_shape through papr_shape_loop, the
%   resample to the export rate and the peak normalisation. DATA is the
%   interleaved float32 I,Q column the script wrote with fwrite, so
%   SHA-256 of typecast(DATA,'uint8') can be compared with the file's.
%
%   The search itself is not replayed: shaping is a fixed function of the
%   candidate, and the search's running statistics only decide whether a
%   candidate is shaped. The accepted candidate was shaped, so it is shaped
%   here unconditionally (tolerance Inf).
%
%   [DATA, INFO] = ... also returns the measured PAPR and the configuration
%   check, so a mismatch can be told apart from a different configuration.
%
%   See also PA_5G_DL, PA_5G_UL, VALIDATE_5G_FILE.

scriptDir = fileparts(mfilename('fullpath'));
addpath(scriptDir, fullfile(fileparts(scriptDir), 'WiFi'));

side = jsondecode(fileread(jsonPath));
if ~isfield(side, 'txShaping') || ~strcmp(side.txShaping, 'papr_cp_shape+crossfade')
    error('papr_5g_regenerate:Pipeline', ...
        '%s predates papr_cp_shape+crossfade; this regenerates only the current pipeline.', jsonPath);
end

o = struct('FrequencyRange', side.frequencyRange, 'MCSTable', side.mcsTable);
if strcmp(side.direction, 'ul')
    o.TransformPrecoding = side.transformPrecoding;
    o.Pi2BPSK = side.pi2bpsk;
    o.SlotAllocation = side.slotAllocation(:).';
    o.Period = side.period;
else
    o.SSB = side.ssb;
    o.PDCCH = side.pdcch;
end
osf = side.generationOversampling;
[cfgNR, cinfo] = papr_5g_config(side.direction, side.bandwidthMHz, side.scsKHz, side.mcs, osf, o);
info = struct('configOK', cinfo.nrb == side.numRB && strcmp(cinfo.modulation, side.modulation) && ...
    abs(cinfo.codeRate - side.codeRate) < 1e-9);

genMeta = papr_5g_meta(cfgNR, cinfo);
% The burst layout as the script fitted it to the file's memory label, so
% the unit count passed to papr_5g_generate and papr_burst_db is the one
% the search used. The sidecar's sample counts must agree.
[~, base] = fileparts(jsonPath);
mb = str2double(regexp(base, '_([\d.]+)MB$', 'tokens', 'once'));
ex = papr_export_rate(cinfo.fs/osf, cinfo.fs, mb * 2^20 / 8);
fit = papr_5g_fit_airtime(genMeta, ex.genSamples, Inf);
if fit.burstSamples ~= side.burstSamples || fit.padSamples ~= side.padSamples || ...
        ex.samples ~= side.exportSamples
    error('papr_5g_regenerate:Layout', ...
        ['%s: the sidecar layout (burst %d, pad %d, export %d) is not the one fitted to %g MB ' ...
         '(%d, %d, %d); it was made with PAPR_GEN_SUBFRAMES or another budget.'], ...
        base, side.burstSamples, side.padSamples, side.exportSamples, mb, ...
        fit.burstSamples, fit.padSamples, ex.samples);
end
nUnits = fit.unitsToGen;
nBurst = fit.burstSamples;
nPad = fit.padSamples;

tx = papr_5g_generate(cfgNR, genMeta, nUnits, 0, side.seed);
tx = tx(1:nBurst, :);

[measureDataFieldOnly, ~] = papr_measure_mode(true);
passHz = side.txFilterPassHz;
stopHz = side.txFilterStopHz;
freeMask = papr_5g_free_mask(cinfo, cfgNR, nBurst, nBurst + nPad);
[loop, paprDb] = papr_shape_loop( ...
    papr_5g_crossfade([tx; zeros(nPad, size(tx, 2))], cinfo, cfgNR, nBurst), ...
    cinfo.fs, passHz, stopHz, freeMask, nBurst, ...
    @(b) papr_burst_db(b, genMeta, nUnits, measureDataFieldOnly), ...
    side.paprDb, Inf, [], 0.01);
info.paprDb = paprDb;
info.paprDiffDb = paprDb - side.paprDb;

loop = papr_loop_resample(loop, side.exportSamples);
loop = loop / max(abs(loop(:)));
data = zeros(2*size(loop, 1), 1, 'single');
data(1:2:end) = real(loop(:, 1));
data(2:2:end) = imag(loop(:, 1));
end
