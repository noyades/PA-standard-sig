function r = validate_otfs_file(binPath)
%VALIDATE_OTFS_FILE Check one published OTFS file against its sidecar.
%   R = VALIDATE_OTFS_FILE(BINPATH) reads a .bin from Signals/Speculative/
%   OTFS and the .json beside it, and checks the bytes a signal generator
%   plays, in the groups VALIDATE_5G_FILE uses:
%
%   1. Integrity. Length matches the sidecar and stays within the memory
%      label, no NaN/Inf, peak 1.0, the declared sample rate equals the rate
%      implied by the loop duration, the sidecar is marked non-standard, and
%      the configuration it names rebuilds to the same M, NRB and frames.
%      The peak must not lie in samples the shaping may change
%      (freePeakOverDb at most 0.1 dB).
%   2. Spectrum. Power beyond the channel edge, and power in the idle pad.
%   3. Data-aided receiver. The file is resampled to the generation rate
%      (exact: the loop is periodic and band-limited), demodulated with
%      PAPR_OTFS_DEMOD, scaled by one least-squares gain, and compared with
%      the delay-Doppler grids regenerated from the sidecar seed through
%      PAPR_OTFS_GRID, the path the file was made with. Reported: EVM over
%      the data bins (fail above -60 dB; OTFS here is uncoded, so there is no
%      CRC to lean on), hard-decision symbol errors (must be 0), the pilot's
%      position and energy, and the power left in the guard. Whether the
%      burst peak lies in a pilot pulse (PAPR_OTFS_PILOT_PIN) is recomputed
%      and must match the sidecar's pilotPinned and pilotOnlyPeakDb.
%   4. PAPR. Re-measured on the file at the generation rate with the
%      generator's definition; must equal the sidecar's paprDb within 0.02 dB.
%
%   There is no standard OTFS receiver, so this checks the file against the
%   library's own definition (PAPR_OTFS_FRAMES / PAPR_OTFS_DEMOD), not
%   against an independent implementation.
%
%   R is a flat struct; R.pass is the verdict and R.failures what failed.
%
%   See also PAPR_OTFS_DEMOD, PAPR_OTFS_FRAMES, VALIDATE_5G_FILE.

scriptDir = fileparts(mfilename('fullpath'));
codeDir = fileparts(scriptDir);
addpath(scriptDir, fullfile(codeDir, '5G'), fullfile(codeDir, 'WiFi'));

[folder, base] = fileparts(binPath);
side = jsondecode(fileread(fullfile(folder, [base '.json'])));
r = struct('file', [base '.bin'], 'bw', side.bandwidthMHz, 'scs', side.scsKHz, ...
    'N', side.dopplerBinsN, 'modulation', side.modulation, 'pilotShare', side.pilotShare);
tok = regexp(base, '_(\d+)MB$', 'tokens', 'once');
r.mb = str2double(tok{1});
failures = {};

%% 1. Integrity
fid = fopen(binPath, 'r', 'ieee-le');
raw = fread(fid, inf, 'single=>double');
fclose(fid);
bytes = 4 * numel(raw);
x = complex(raw(1:2:end), raw(2:2:end));
clear raw
r.samples = numel(x);
r.lengthOK = mod(bytes, 8) == 0 && r.samples == side.exportSamples && ...
    bytes <= r.mb * 2^20 && bytes > 0.99 * r.mb * 2^20;
r.finiteOK = all(isfinite(x));
r.peak = max(abs(x));
r.peakOK = abs(r.peak - 1) < 1e-6;
r.nonStandardOK = isfield(side, 'nonStandard') && side.nonStandard && contains(side.standard, 'non-standard');

genOsf = side.generationOversampling;
info = papr_otfs_config(side.bandwidthMHz, side.scsKHz, side.dopplerBinsN, side.modulation, ...
    side.pilotShare, genOsf);
map = papr_otfs_map(info, side.frames, 0);
Lg = side.burstSamples + side.padSamples;
r.configOK = info.M == side.delayBinsM && info.nrb == side.numRB && map.total == side.burstSamples && ...
    isequal(map.cpLen(:), side.frameCpSamplesAtGenerationRate(:)) && ...
    abs(info.pilotEnergy - side.pilotEnergy) <= 1e-9 * max(1, side.pilotEnergy);
fsTrue = r.samples * info.fs / Lg;
r.fsErrPpm = 1e6 * (side.sampleRateHz - fsTrue) / fsTrue;
nameFs = str2double(regexp(base, 'fs=([\d.]+)MSps', 'tokens', 'once')) * 1e6;
r.fsOK = abs(r.fsErrPpm) < 1 && abs(nameFs - fsTrue) < 0.006e6;
if ~(r.lengthOK && r.finiteOK && r.peakOK && r.nonStandardOK && r.configOK && r.fsOK)
    failures{end+1} = 'integrity';
end

% Peak location: the free mask at the generation rate, mapped to file samples
% by time; a file sample is free only when both neighbours at that rate are.
freeG = papr_otfs_free_mask(map, Lg);
tg = (0:r.samples-1).' * (Lg / r.samples);
i0 = floor(tg) + 1;
freeX = freeG(i0) & freeG(mod(i0, Lg) + 1);
r.freePeakOverDb = 20*log10(max(abs(x(freeX))) / max(abs(x(~freeX))));
clear freeG freeX tg i0
if r.freePeakOverDb > 0.1
    failures{end+1} = 'free-peak';
end

%% 2. Spectrum
X = abs(fft(x)).^2;
f = ((0:r.samples-1).' - r.samples * ((0:r.samples-1).' >= r.samples/2)) * side.sampleRateHz / r.samples;
inBand = abs(f) <= side.bandwidthMHz * 1e6 / 2;
r.outOfBandDb = 10*log10(sum(X(~inBand)) / sum(X(inBand)));
clear X f

y = papr_loop_resample(x, Lg);          % back to the generation rate
clear x
yb = y(1:side.burstSamples);
if side.padSamples > 0
    r.padDb = 10*log10(mean(abs(y(side.burstSamples+1:end)).^2) / mean(abs(yb).^2));
else
    r.padDb = -Inf;
end

%% 3. Data-aided receiver
rx = papr_otfs_demod(yb, info, map, info.fs);
ref = zeros(size(rx));
for fr = 1:side.frames
    ref(:, :, fr) = papr_otfs_grid(info, side.seed, fr - 1);
end
data = true(info.M, info.N);
if info.pilotShare > 0
    data(info.pilotIndex(1) + info.guardDelay, info.pilotIndex(2) + info.guardDoppler) = false;
end
data = repmat(data, 1, 1, side.frames);
g = (ref(data)' * rx(data)) / (ref(data)' * ref(data));       % one complex gain
rxs = rx / g;
r.evmDb = 20*log10(norm(rxs(data) - ref(data)) / norm(ref(data)));
const = qammod(0:info.modOrder-1, info.modOrder, 'UnitAveragePower', true);
[~, hard] = min(abs(rxs(data) - const), [], 2);
[~, sent] = min(abs(ref(data) - const), [], 2);
r.symbolErrors = sum(hard ~= sent);
r.numSymbols = numel(sent);
if info.pilotShare > 0
    pilotMask = false(info.M, info.N);
    pilotMask(info.pilotIndex(1), info.pilotIndex(2)) = true;
    guardMask = ~data(:, :, 1) & ~pilotMask;
    r.pilotFoundOK = true;
    pe = zeros(side.frames, 1);
    ge = zeros(side.frames, 1);
    for fr = 1:side.frames
        a = abs(rxs(:, :, fr));
        [~, imax] = max(a(:));
        r.pilotFoundOK = r.pilotFoundOK && imax == sub2ind([info.M info.N], info.pilotIndex(1), info.pilotIndex(2));
        pe(fr) = a(info.pilotIndex(1), info.pilotIndex(2))^2;
        ge(fr) = mean(a(guardMask).^2);
    end
    r.pilotEnergyErrDb = 10*log10(mean(pe) / info.pilotEnergy);
    r.guardDb = 10*log10(mean(ge));                              % relative to a unit-power data bin
else
    r.pilotFoundOK = true;
    r.pilotEnergyErrDb = NaN;
    r.guardDb = NaN;
end
if r.evmDb > -60
    failures{end+1} = 'dd-evm';
end
if r.symbolErrors > 0
    failures{end+1} = 'symbol-errors';
end
if ~r.pilotFoundOK || (info.pilotShare > 0 && abs(r.pilotEnergyErrDb) > 0.01)
    failures{end+1} = 'pilot';
end

% Pilot pinning: recomputed on the file, must agree with the sidecar.
pin = papr_otfs_pilot_pin(yb, info, map, side.seed);
r.pilotPinned = pin.pilotPinned;
r.pilotOnlyPeakDb = pin.pilotOnlyPeakDb;
if ~isfield(side, 'pilotPinned') || ~isfield(side, 'pilotOnlyPeakDb')
    r.pilotPinOK = false;
else
    sidePeak = side.pilotOnlyPeakDb;
    if isempty(sidePeak), sidePeak = NaN; end          % jsonencode writes NaN as null
    r.pilotPinOK = isequal(logical(side.pilotPinned), pin.pilotPinned) && ...
        ((isnan(sidePeak) && isnan(pin.pilotOnlyPeakDb)) || abs(sidePeak - pin.pilotOnlyPeakDb) <= 0.02);
end
if ~r.pilotPinOK
    failures{end+1} = 'pilot-pin';
end

%% 4. PAPR
meta = struct('unitLen', side.burstSamples, 'dataRanges', [0, side.burstSamples - 1]);
r.paprDb = papr_burst_db(yb, meta, 1, false);
r.paprErrDb = r.paprDb - side.paprDb;
if abs(r.paprErrDb) > 0.02
    failures{end+1} = 'papr';
end

r.pass = isempty(failures);
r.failures = strjoin(failures, ',');
end
