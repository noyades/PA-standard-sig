function r = validate_5g_file(binPath)
%VALIDATE_5G_FILE Check one published 5G NR waveform file against its sidecar.
%   R = VALIDATE_5G_FILE(BINPATH) reads a .bin from Signals/Multi Carrier/
%   5G NR and the .json sidecar beside it, and checks the file itself -- the
%   bytes a signal generator plays -- rather than the in-memory burst the
%   generation scripts produced. Four groups of checks:
%
%   1. Integrity. Length matches the sidecar and stays within the memory
%      label, no NaN/Inf, peak magnitude 1.0, and the declared sample rate
%      equals the rate implied by the loop duration. For shaped files, the
%      peak must not lie in the samples the shaping may change (reported as
%      freePeakOverDb, at most 0.1 dB).
%   2. Spectrum. Power beyond the channel edge, and power in the idle pad.
%   3. Standard receiver. The file is brought to the nominal Nfft x SCS rate,
%      OFDM-demodulated, scaled by one least-squares gain from DM-RS and
%      decoded (nrPDSCHDecode/nrDLSCHDecoder or nrPUSCHDecode/
%      nrULSCHDecoder). The generator sends each transport block four times,
%      at redundancy versions 0, 2, 3, 1: the RV 0 slot must pass its CRC
%      and give the regenerated payload, and every slot's hard bits must
%      equal the decoded block re-encoded at that slot's RV. The same
%      receiver is run on a freshly generated reference as a self-test, so
%      a receiver bug cannot be mistaken for a bad file.
%   4. Data-aided comparison. The reference is regenerated from the sidecar
%      seed through PAPR_5G_GENERATE, the same payload path the file was made
%      with, and every active resource element of the file's grid (PDSCH or
%      PUSCH, DM-RS, PDCCH, SS block) is compared with it after one complex
%      gain. Decoded bits must equal the regenerated transport blocks.
%
%   The receiver takes channel and DM-RS indices from the generator's own
%   resource report, which handles rate matching around the SS block and
%   CORESET. That makes this a check of the exported file, not an
%   independent check of the generator's 3GPP configuration; that needs a
%   third-party analyzer.
%
%   R is a flat struct suitable for a table row. R.pass is the overall
%   verdict and R.failures lists what failed.
%
%   See also VALIDATE_5G, PAPR_5G_CONFIG, PAPR_5G_GENERATE.

scriptDir = fileparts(mfilename('fullpath'));
addpath(scriptDir, fullfile(fileparts(scriptDir), 'WiFi'));

[folder, base] = fileparts(binPath);
side = jsondecode(fileread(fullfile(folder, [base '.json'])));
isUL = strcmp(side.direction, 'ul');

r = struct();
r.file = [base '.bin'];
r.direction = side.direction;
r.waveform = side.waveform;
r.bw = side.bandwidthMHz;
r.scs = side.scsKHz;
r.mcs = side.mcs;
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

o = struct('FrequencyRange', side.frequencyRange, 'MCSTable', side.mcsTable);
if isUL
    o.TransformPrecoding = side.transformPrecoding;
    o.Pi2BPSK = side.pi2bpsk;
    o.SlotAllocation = side.slotAllocation(:).';
    o.Period = side.period;
else
    o.SSB = side.ssb;
    o.PDCCH = side.pdcch;
end
[cfg, info] = papr_5g_config(side.direction, side.bandwidthMHz, side.scsKHz, side.mcs, 1, o);
r.configOK = info.nrb == side.numRB && strcmp(info.modulation, side.modulation) && ...
    abs(info.codeRate - side.codeRate) < 1e-9;

genOsf = side.generationOversampling;
loopNom = (side.burstSamples + side.padSamples) / genOsf;   % loop length at Nfft x SCS
burstNom = side.burstSamples / genOsf;
r.fsErrPpm = NaN;
if loopNom == round(loopNom) && burstNom == round(burstNom)
    fsTrue = r.samples * info.fsNominal / loopNom;
    r.fsErrPpm = 1e6 * (side.sampleRateHz - fsTrue) / fsTrue;
    nameFs = str2double(regexp(base, 'fs=([\d.]+)MSps', 'tokens', 'once')) * 1e6;
    r.fsOK = abs(r.fsErrPpm) < 1 && abs(nameFs - fsTrue) < 0.006e6;   % name carries 2 decimals
else
    r.fsOK = false;
end
if ~(r.lengthOK && r.finiteOK && r.peakOK && r.configOK && r.fsOK)
    failures{end+1} = 'integrity';
end

%% 1b. Where the peak is
% Shaped files (txShaping in the sidecar) may change the first half of every
% CP and a short fade after the burst, which no receiver reads. The file's
% peak sets its PAPR and its 1.0 normalisation, so it must be a sample a
% receiver reads, not something the shaping built where nobody looks. The
% generator enforces this at its own rate; here it is checked on the file's
% samples, with 0.1 dB for the shift that resampling to the export rate makes.
if isfield(side, 'txShaping')
    r.txShaping = side.txShaping;
    % The mask is built at the generation rate, where the shaping ran, and
    % mapped to the file's samples by time (export rates such as 1.2207x
    % have no integer CP lengths). A file sample counts as free only when
    % the generation-rate samples on both sides of it are free.
    [cfgG, infoG] = papr_5g_config(side.direction, side.bandwidthMHz, side.scsKHz, ...
        side.mcs, genOsf, o);
    Lg = side.burstSamples + side.padSamples;
    freeG = papr_5g_free_mask(infoG, cfgG, side.burstSamples, Lg);
    tg = (0:r.samples-1).' * (Lg / r.samples);
    i0 = floor(tg) + 1;
    freeX = freeG(i0) & freeG(mod(i0, Lg) + 1);
    r.freePeakOverDb = 20*log10(max(abs(x(freeX))) / max(abs(x(~freeX))));
    clear freeG freeX tg i0 cfgG infoG
    if r.freePeakOverDb > 0.1
        failures{end+1} = 'free-peak';
    end
else
    r.txShaping = 'none';
    r.freePeakOverDb = NaN;
end

%% 2. Spectrum
X = abs(fft(x)).^2;
f = ((0:r.samples-1).' - r.samples * ((0:r.samples-1).' >= r.samples/2)) * side.sampleRateHz / r.samples;
inBand = abs(f) <= side.bandwidthMHz * 1e6 / 2;
r.outOfBandDb = 10*log10(sum(X(~inBand)) / sum(X(inBand)));
clear X f

y = papr_loop_resample(x, loopNom);   % exact: the loop is periodic and band-limited
clear x
yb = y(1:burstNom);
if side.padSamples > 0
    r.padDb = 10*log10(mean(abs(y(burstNom+1:end)).^2) / mean(abs(yb).^2));
else
    r.padDb = -Inf;
end
clear y

%% Reference from the sidecar seed
meta = papr_5g_meta(cfg, info);
nUnits = max(1, floor(side.burstSubframes / meta.subframesPerUnit + 1e-9));
[ref, cfgGen, wi] = papr_5g_generate(cfg, meta, nUnits, 0, side.seed);
ref = ref(1:burstNom);

ch = cfgGen.(info.channel){1};
scsIdx = find(cellfun(@(c) c.SubcarrierSpacing == side.scsKHz, cfgGen.SCSCarriers), 1);
carrier = nrCarrierConfig('SubcarrierSpacing', side.scsKHz, 'NSizeGrid', info.nrb, ...
    'NStartGrid', cfgGen.SCSCarriers{scsIdx}.NStartGrid, 'NCellID', cfgGen.NCellID);
gridRx = nrOFDMDemodulate(carrier, yb);
gridRef = nrOFDMDemodulate(carrier, ref);

% Timing: a real receiver has to find the slot boundary from the samples;
% for a file that starts on a slot it must land on one. DFT-s-OFDM DM-RS is
% the same sequence in every slot, so the estimate is only defined modulo a
% slot: report the offset from the nearest slot boundary.
res = wi.WaveformResources.(info.channel)(1).Resources;
slotLen = sum(nrOFDMInfo(carrier).SymbolLengths(1:carrier.SymbolsPerSlot));
carrier.NSlot = res(1).NSlot;
off = nrTimingEstimate(carrier, yb(1:min(end, 2*slotLen)), ...
    res(1).DMRSIndices, res(1).DMRSSymbols);
off = mod(off, slotLen);
r.timingOffset = min(off, slotLen - off);
clear yb ref

%% 4. Data-aided comparison over every active RE
active = abs(gridRef) > 1e-6 * max(abs(gridRef(:)));
a = gridRef(active);
b = gridRx(active);
g = (a' * b) / (a' * a);
r.evmGridDb = 20*log10(norm(b - g*a) / norm(g*a));
r.inactiveDb = 10*log10(mean(abs(gridRx(~active)).^2) / mean(abs(b).^2));

%% 3. Standard receiver, on the file and on the reference
nSlotsBurst = round(side.burstSubframes * info.slotsPerSubframe);
res = res([res.NSlot] < nSlotsBurst);

if isUL
    pxsch = nrPUSCHConfig('NSizeBWP', info.nrb, 'NStartBWP', cfgGen.BandwidthParts{1}.NStartBWP, ...
        'Modulation', ch.Modulation, 'NumLayers', ch.NumLayers, 'MappingType', ch.MappingType, ...
        'SymbolAllocation', ch.SymbolAllocation, 'PRBSet', ch.PRBSet, 'NID', ch.NID, ...
        'RNTI', ch.RNTI, 'TransformPrecoding', ch.TransformPrecoding, 'DMRS', ch.DMRS);
else
    pxsch = nrPDSCHConfig('NSizeBWP', info.nrb, 'NStartBWP', cfgGen.BandwidthParts{1}.NStartBWP, ...
        'Modulation', ch.Modulation, 'NumLayers', ch.NumLayers, 'MappingType', ch.MappingType, ...
        'SymbolAllocation', ch.SymbolAllocation, 'PRBSet', ch.PRBSet, 'NID', ch.NID, ...
        'RNTI', ch.RNTI, 'DMRS', ch.DMRS);
end

for pass = 1:2
    if pass == 1, grid = gridRx; else, grid = gridRef; end
    out = run_receiver(grid, res, carrier, pxsch, ch, info, isUL);
    if pass == 1, file = out; else, self = out; end
end
r.numTB = numel(file.crc);
r.crcPass = sum(file.crc == 0);
r.rv0Decodable = sum(file.rv0Ok);         % informational: see highRateTB
r.highRateTB = sum(file.highRate);        % first transmission above R = 0.95
r.bitsMatch = r.numTB > 0 && all(file.bits);
r.numSlots = numel(file.cwErrors);
r.slotsBitExact = sum(file.cwErrors == 0);
r.evmEqDb = 20*log10(sqrt(mean(file.evm.^2)));
r.selfTestOK = all(self.crc == 0) && all(self.bits) && all(self.cwErrors == 0);
r.lbrmReadingDiffers = file.lbrmDiffer;   % informational; see lbrm_nref

if ~r.selfTestOK
    failures{end+1} = 'receiver-self-test';
end
if r.crcPass < r.numTB || r.numTB == 0
    failures{end+1} = 'crc';
end
if ~r.bitsMatch
    failures{end+1} = 'payload-mismatch';
end
if r.slotsBitExact < r.numSlots
    failures{end+1} = 'retransmission-bits';
end
if r.evmGridDb > -40
    failures{end+1} = 'grid-evm';
end
% timingOffset is reported but not a failure: the DM-RS correlation is
% ambiguous for short low-PAPR uplink sequences, and the grid EVM above is
% computed with the slot grid taken from sample 0, which already fails any
% file that does not start on a slot boundary.
r.failures = strjoin(failures, ';');
r.pass = isempty(failures);
end

function out = run_receiver(grid, res, carrier, pxsch, ch, info, isUL)
% Demodulate every slot, then work per transport block. The generator sends
% each block at redundancy versions 0, 2, 3, 1 in consecutive slots. Decode
% with HARQ soft combining until the CRC passes, as a UE would, and check
% the bits against the regenerated payload. Then re-encode the decoded block
% at each slot's redundancy version and count hard-bit differences against
% that slot's descrambled codeword, which checks the retransmissions exactly
% at any code rate. RV0DECODABLE records whether the first transmission was
% enough on its own; HIGHRATE flags blocks whose first slot runs above the
% R = 0.95 TS 38.214 does not expect a UE to decode (SS-block slots at the
% top MCS, where rate matching around the SSB shrinks the slot).
nSym = carrier.SymbolsPerSlot;
R = ch.TargetCodeRate;
n = numel(res);
llrs = cell(n, 1);
evm = zeros(1, n);
for k = 1:n
    s = res(k).NSlot;
    carrier.NSlot = s;
    slotGrid = grid(:, s*nSym + (1:nSym));
    % The file is a cabled baseband waveform: there is no channel, only an
    % unknown complex scale. One least-squares gain from the DM-RS is the
    % right estimator, and it lets any in-band ripple in the file show up in
    % the EVM rather than be equalized away. nrChannelEstimate is not used:
    % its interpolation breaks in SS-block slots, where PDSCH DM-RS is
    % rate-matched around a 20-PRB hole.
    dm = res(k).DMRSSymbols;
    rxDm = slotGrid(res(k).DMRSIndices);
    g = (dm' * rxDm) / (dm' * dm);
    nVar = max(mean(abs(rxDm - g*dm).^2) / abs(g)^2, 1e-10);
    eq = slotGrid(res(k).ChannelIndices) / g;
    refSym = res(k).ChannelSymbols;
    evm(k) = norm(eq - refSym) / norm(refSym);
    if isUL
        llrs{k} = nrPUSCHDecode(carrier, pxsch, eq, nVar);
    else
        c = nrPDSCHDecode(carrier, pxsch, eq, nVar);
        llrs{k} = c{1};
    end
end

first = find([res.TransportBlockSize] > 0);
nTB = numel(first);
out = struct('crc', nan(1, nTB), 'bits', false(1, nTB), 'rv0Ok', false(1, nTB), ...
    'highRate', false(1, nTB), 'cwErrors', nan(1, n), 'evm', evm, 'lbrmDiffer', 0);
for t = 1:nTB
    ends = [first(2:end) - 1, n];
    slots = first(t):ends(t);
    k0 = slots(1);
    tbs = res(k0).TransportBlockSize;
    out.highRate(t) = tbs / numel(llrs{k0}) > 0.95;
    nref = 25344;
    if isUL
        dec = nrULSCHDecoder('TargetCodeRate', R, 'TransportBlockLength', tbs);
    else
        [nref, differ] = lbrm_nref(tbs, R, info.nrb, ch);
        out.lbrmDiffer = out.lbrmDiffer + differ;
        dec = nrDLSCHDecoder('TargetCodeRate', R, 'TransportBlockLength', tbs, ...
            'LimitedBufferSize', nref);
    end
    blkErr = true;
    for j = 1:numel(slots)
        k = slots(j);
        [bits, blkErr] = dec(llrs{k}, ch.Modulation, ch.NumLayers, res(k).RV);
        if j == 1
            out.rv0Ok(t) = ~blkErr;
        end
        if ~blkErr
            break;      % the decoder clears its buffer on success, as a UE would ACK
        end
    end
    out.crc(t) = blkErr;
    if blkErr
        continue;
    end
    out.bits(t) = isequal(double(bits(:)), double(res(k0).TransportBlock(:)));
    for k = slots
        if isUL
            enc = nrULSCH('TargetCodeRate', R);
        else
            enc = nrDLSCH('TargetCodeRate', R, 'LimitedBufferSize', nref);
        end
        setTransportBlock(enc, bits);
        cw = enc(ch.Modulation, ch.NumLayers, numel(llrs{k}), res(k).RV);
        out.cwErrors(k) = sum(double(llrs{k}(:) < 0) ~= double(cw(:)));
    end
end
end

function [nref, readingsDiffer] = lbrm_nref(tbs, R, nrb, ch)
% Limited-buffer size Nref, TS 38.212 5.4.2.1, with TBS_LBRM from TS 38.214
% 5.1.3.2: the buffer is sized for the largest allocation the UE could get.
%
% NREF follows nrWaveformGenerator (nr5g.internal.wavegen.getNRef), which
% takes the code-block count C from TBS_LBRM at R = 948/1024. Reading C as
% the code-block count of the transport block actually sent gives a
% different Nref for some sizes. READINGSDIFFER is true when that changes
% the effective circular buffer min(N, Nref), i.e. when a receiver using the
% other reading would fail to combine redundancy versions 1-3.
switch lower(ch.MCSTable)
    case {'qam256', 'qam1024'}
        qm = '256QAM';
    otherwise
        qm = '64QAM';
end
if strcmpi(ch.MCSTable, 'qam1024') || strcmpi(ch.Modulation, '1024QAM')
    qm = '1024QAM';
end
v = min(4, max(ch.NumLayers, ch.MaxNumLayers));
edges = [33 67 108 136 163 218];
prbs = [32 66 107 135 162 217 273];
nPRB = prbs(find([edges inf] > nrb, 1));
tbsLbrm = nrTBS(qm, v, nPRB, 156, 948/1024);
nref = floor(tbsLbrm / (nrDLSCHInfo(tbsLbrm, 948/1024).C * 2/3));

tbInfo = nrDLSCHInfo(tbs, R);
nrefAlt = floor(tbsLbrm / (tbInfo.C * 2/3));
readingsDiffer = min(tbInfo.N, nref) ~= min(tbInfo.N, nrefAlt);
end
