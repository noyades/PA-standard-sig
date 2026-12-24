function [data, info] = papr_wifi_regenerate(jsonPath)
%PAPR_WIFI_REGENERATE Rebuild a WiFi file from its sidecar seed.
%   DATA = PAPR_WIFI_REGENERATE(JSONPATH) reads a .json sidecar written by
%   pa_wifi_ht.m, pa_wifi_vht.m, pa_wifi_he.m or pa_wifi_eht.m (through
%   PAPR_WIFI_SIDECAR) and repeats that script's export steps for the
%   accepted seed only: PAPR_WIFI_SETUP for the configuration and layout,
%   PAPR_WIFI_CANDIDATE with the seed, and PAPR_WIFI_EXPORT. DATA is the
%   interleaved float32 I,Q column the script wrote with fwrite, so SHA-256
%   of typecast(DATA,'uint8') can be compared with the file's.
%
%   The search itself is not replayed: shaping is a fixed function of the
%   candidate, and the search's running statistics only decide whether a
%   candidate is shaped. The accepted candidate was shaped, so it is shaped
%   here unconditionally (tolerance Inf).
%
%   [DATA, INFO] = ... also returns the measured PAPR, its difference from
%   the sidecar's and the configuration check (INFO.configOK: payload,
%   packet count and symbol count as recorded), so a mismatch can be told
%   apart from a different configuration.
%
%   JSONPATH may instead be a registry record (registry/wifi/<id>.json,
%   from the request-wifi workflow): the configuration and seed then come
%   from its identity, as PAPR_WIFI_REQUEST made it. Run it at the record's
%   code.commit and code.matlab release; INFO.paprDiffDb is then against
%   measured.paprDb, and INFO.configOK checks the export length.
%
%   Files made before sidecars carry no seed and cannot be rebuilt.
%
%   See also PAPR_WIFI_SETUP, PAPR_WIFI_CANDIDATE, PAPR_WIFI_EXPORT, CHECK_5G_REGEN.

addpath(fileparts(mfilename('fullpath')));

side = jsondecode(fileread(jsonPath));
if isfield(side, 'identity')
    [data, info] = from_record(side);
    return
end
if ~isfield(side, 'seed') || ~isfield(side, 'phy')
    error('papr_wifi_regenerate:NoSeed', '%s is not a WiFi sidecar with a seed.', jsonPath);
end
if ~strcmp(side.txShaping, 'papr_cp_shape+crossfade')
    error('papr_wifi_regenerate:Pipeline', ...
        '%s is not papr_cp_shape+crossfade; this regenerates only the current pipeline.', jsonPath);
end

spec = struct('standard', side.phy, 'bandwidthMHz', side.bandwidthMHz, 'mcs', side.mcs, ...
    'mb', side.sizeMB, 'genSymbols', side.requestedSymbols);
prep = papr_wifi_setup(spec);
info = struct('configOK', prep.fit.octets == side.payloadOctets && ...
    prep.numPackets == side.numPackets && prep.fit.symbols == side.dataSymbols);

% The sidecar's layout and filter must be the ones fitted to the label.
[~, base] = fileparts(jsonPath);
if prep.samplesPerPacket ~= side.samplesPerPacket || prep.nPad ~= side.padSamples || ...
        prep.ex.samples ~= side.exportSamples || side.generationOversampling ~= prep.osf || ...
        prep.passHz ~= side.txFilterPassHz || prep.stopHz ~= side.txFilterStopHz || ~info.configOK
    error('papr_wifi_regenerate:Layout', ...
        ['%s: the sidecar layout (%d packets of %d samples, pad %d, export %d) is not the one ' ...
         'papr_wifi_setup fits to %g MB (%d of %d, pad %d, export %d), or its filter or rate differs.'], ...
        base, side.numPackets, side.samplesPerPacket, side.padSamples, side.exportSamples, side.sizeMB, ...
        prep.numPackets, prep.samplesPerPacket, prep.nPad, prep.ex.samples);
end

[loop, paprDb, ~, ~, scramblerInit] = papr_wifi_candidate(prep, side.seed, side.paprDb, Inf, []);
if scramblerInit ~= side.scramblerInit
    error('papr_wifi_regenerate:Scrambler', ...
        '%s: seed %d gives scrambler init %d, the sidecar records %d.', ...
        base, side.seed, scramblerInit, side.scramblerInit);
end
info.paprDb = paprDb;
info.paprDiffDb = paprDb - side.paprDb;
data = papr_wifi_export(prep, loop);
end

function [data, info] = from_record(rec)
id = rec.identity;
if ~strcmp(id.family, 'wifi') || ~strcmp(id.format, 'f32le-iq-peak1')
    error('papr_wifi_regenerate:Record', 'Not a WiFi recipe record (family %s, format %s).', id.family, id.format);
end
p = id.params;
prep = papr_wifi_setup(struct('standard', p.phy, 'bandwidthMHz', p.bandwidthMHz, 'mcs', p.mcs, 'mb', p.sizeMB));
[loop, paprDb] = papr_wifi_candidate(prep, id.rng.seed, rec.measured.paprDb, Inf, []);
info = struct('configOK', prep.ex.samples == rec.measured.samples && prep.numPackets == rec.measured.numPackets, ...
    'paprDb', paprDb, 'paprDiffDb', paprDb - rec.measured.paprDb);
data = papr_wifi_export(prep, loop);
end
