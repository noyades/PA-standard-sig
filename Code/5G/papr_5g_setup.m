function prep = papr_5g_setup(spec)
%PAPR_5G_SETUP Everything a 5G NR file's export needs that does not depend on the seed.
%   PREP = PAPR_5G_SETUP(SPEC) builds the carrier, the burst layout fitted
%   to the file's memory label, the transmit filter edges and the shaping
%   mask exactly as pa_5G_dl.m and pa_5G_ul.m do before their PAPR search.
%   PAPR_5G_CANDIDATE then turns one seed into a shaped loop and
%   PAPR_5G_EXPORT writes it at the export rate; PAPR_5G_REGENERATE and
%   PAPR_5G_REQUEST are built from the three.
%
%   SPEC has the sidecar's field names:
%     direction ('dl'|'ul'), bandwidthMHz, scsKHz, mcs, mcsTable,
%     frequencyRange ('' picks the default, as the scripts do), mb (the
%     file's memory label, 4 or 8), and
%     dl: ssb, pdcch
%     ul: transformPrecoding, pi2bpsk, slotAllocation ([] = every slot),
%         period ([] = one subframe)
%
%   PREP carries cfg, info, meta, ex (papr_export_rate), fit
%   (papr_5g_fit_airtime), nUnits, nBurst, nPad, passHz, stopHz, freeMask,
%   osf and measureDataFieldOnly.
%
%   See also PAPR_5G_CANDIDATE, PAPR_5G_EXPORT, PAPR_5G_REGENERATE.

scriptDir = fileparts(mfilename('fullpath'));
addpath(scriptDir, fullfile(fileparts(scriptDir), 'WiFi'));

osf = 4;   % generation/PAPR-matching rate, as in pa_5G_dl.m / pa_5G_ul.m
o = struct('FrequencyRange', upper(spec.frequencyRange), 'MCSTable', upper(spec.mcsTable));
if strcmp(spec.direction, 'ul')
    o.TransformPrecoding = logical(spec.transformPrecoding);
    o.Pi2BPSK = logical(spec.pi2bpsk);
    o.SlotAllocation = spec.slotAllocation(:).';
    o.Period = spec.period;
else
    o.SSB = logical(spec.ssb);
    o.PDCCH = logical(spec.pdcch);
end
[cfg, info] = papr_5g_config(spec.direction, spec.bandwidthMHz, spec.scsKHz, spec.mcs, osf, o);
meta = papr_5g_meta(cfg, info);

bytesPerSample = 8;
ex = papr_export_rate(info.fs/osf, info.fs, (spec.mb * 1024 * 1024) / bytesPerSample);
fit = papr_5g_fit_airtime(meta, ex.genSamples, Inf);

[measureDataFieldOnly, modeTag] = papr_measure_mode(true);
prep = struct('spec', spec, 'cfg', cfg, 'info', info, 'meta', meta, 'ex', ex, 'fit', fit, ...
    'osf', osf, 'nUnits', fit.unitsToGen, 'nBurst', fit.burstSamples, 'nPad', fit.padSamples, ...
    'passHz', (6*info.nrb + 0.5) * spec.scsKHz * 1e3, 'stopHz', spec.bandwidthMHz * 1e6 / 2, ...
    'measureDataFieldOnly', measureDataFieldOnly, 'modeTag', modeTag);
prep.freeMask = papr_5g_free_mask(info, cfg, prep.nBurst, prep.nBurst + prep.nPad);
end
