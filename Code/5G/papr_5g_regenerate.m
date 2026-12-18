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
%   JSONPATH may instead be a registry record (registry/nr/<id>.json, from
%   the request-nr workflow): the configuration and seed then come from
%   its identity, with the library's fixed choices (SSB and PDCCH on in
%   the downlink; pi/2-BPSK off and every slot allocated in the uplink), as
%   PAPR_5G_REQUEST made it. Run it at the record's code.commit and
%   code.matlab release; INFO.paprDiffDb is then against measured.paprDb.
%
%   See also PAPR_5G_SETUP, PAPR_5G_CANDIDATE, PAPR_5G_EXPORT, VALIDATE_5G_FILE.

scriptDir = fileparts(mfilename('fullpath'));
addpath(scriptDir, fullfile(fileparts(scriptDir), 'WiFi'));

side = jsondecode(fileread(jsonPath));
if isfield(side, 'identity')
    [data, info] = from_record(side);
    return
end
if ~isfield(side, 'txShaping') || ~strcmp(side.txShaping, 'papr_cp_shape+crossfade')
    error('papr_5g_regenerate:Pipeline', ...
        '%s predates papr_cp_shape+crossfade; this regenerates only the current pipeline.', jsonPath);
end

% The memory label is in the file name, not the sidecar.
[~, base] = fileparts(jsonPath);
spec = side;
spec.mb = str2double(regexp(base, '_([\d.]+)MB$', 'tokens', 'once'));
if strcmp(side.direction, 'ul')
    spec.slotAllocation = side.slotAllocation(:).';
end
prep = papr_5g_setup(spec);
info = struct('configOK', prep.info.nrb == side.numRB && strcmp(prep.info.modulation, side.modulation) && ...
    abs(prep.info.codeRate - side.codeRate) < 1e-9);

% The sidecar's layout and filter must be the ones fitted to the label: a
% file made with PAPR_GEN_SUBFRAMES or another budget cannot be rebuilt.
if prep.nBurst ~= side.burstSamples || prep.nPad ~= side.padSamples || ...
        prep.ex.samples ~= side.exportSamples || side.generationOversampling ~= prep.osf || ...
        prep.passHz ~= side.txFilterPassHz || prep.stopHz ~= side.txFilterStopHz
    error('papr_5g_regenerate:Layout', ...
        ['%s: the sidecar layout (burst %d, pad %d, export %d) is not the one fitted to %g MB ' ...
         '(%d, %d, %d), or its filter or generation rate differs.'], ...
        base, side.burstSamples, side.padSamples, side.exportSamples, spec.mb, ...
        prep.nBurst, prep.nPad, prep.ex.samples);
end

[loop, paprDb] = papr_5g_candidate(prep, side.seed, side.paprDb, Inf, []);
info.paprDb = paprDb;
info.paprDiffDb = paprDb - side.paprDb;
data = papr_5g_export(prep, loop);
end

function [data, info] = from_record(rec)
id = rec.identity;
if ~strcmp(id.family, 'nr') || ~strcmp(id.format, 'f32le-iq-peak1')
    error('papr_5g_regenerate:Record', 'Not an NR recipe record (family %s, format %s).', id.family, id.format);
end
p = id.params;
spec = struct('direction', p.direction, 'bandwidthMHz', p.bandwidthMHz, 'scsKHz', p.scsKHz, ...
    'mcs', p.mcs, 'mcsTable', p.mcsTable, 'frequencyRange', '', 'mb', p.sizeMB);
if strcmp(p.direction, 'ul')
    spec.transformPrecoding = strcmp(p.waveform, 'dft-s-ofdm');
    spec.pi2bpsk = false;
    spec.slotAllocation = [];
    spec.period = [];
else
    spec.ssb = true;
    spec.pdcch = true;
end
prep = papr_5g_setup(spec);
[loop, paprDb] = papr_5g_candidate(prep, id.rng.seed, rec.measured.paprDb, Inf, []);
info = struct('configOK', prep.info.nrb == rec.measured.numRB && prep.ex.samples == rec.measured.samples, ...
    'paprDb', paprDb, 'paprDiffDb', paprDb - rec.measured.paprDb);
data = papr_5g_export(prep, loop);
end
