function r = validate_wifi_file(binPath)
%VALIDATE_WIFI_FILE Check one published 802.11 waveform file.
%   R = VALIDATE_WIFI_FILE(BINPATH) reads a wifi<N>_mcs=..._bw=..._osf=..._<M>MB.bin
%   from Signals/Multi Carrier/WiFi and checks the file itself -- the bytes a
%   signal generator plays. WiFi files have no sidecar and no payload seed, so
%   everything is recovered from the file the way an analyzer would:
%
%   1. Integrity. Size within the memory label, no NaN/Inf, peak 1.0, and a
%      length that resamples exactly to the native rate (file length / osf).
%   2. Spectrum. Power beyond the channel edge.
%   3. Layout. Packets found by their energy; they must sit on the stride
%      the generator uses (packet + 16 us idle) from sample 0. Once the
%      payload length is known, the file's peak must not lie in the samples
%      the shaping may change (reported as freePeakOverDb, at most 0.1 dB),
%      and the data-field PAPR at 4x (dataPaprDb, the quantity the generator
%      matched) must be within 0.06 dB of the papr_targets.csv mean.
%   4. Blind receiver, standard toolbox functions only, on the first and the
%      last packet: packet detection and symbol timing, L-SIG parity,
%      wlanFormatDetect (must report the format the file name claims), and
%      the CRC of the format's own signal field (HT-SIG, VHT-SIG-A, HE-SIG-A
%      or U-SIG), whose MCS and bandwidth must match the file name.
%   5. Exact preamble. The payload length is recovered from the file (HT-SIG
%      length, VHT-SIG-B length, or for HE/EHT the length that reproduces the
%      decoded L-SIG bit for bit), the packet is regenerated with that
%      configuration and passed through the same shaping, and every
%      field before the data -- including VHT-SIG-B and EHT-SIG, which this
%      receiver does not decode -- must match the file. A self-test runs the
%      same comparison between two regenerated packets with different
%      payloads, which shows the comparison window is free of payload spill.
%   6. Data. The data field is demodulated (HE/EHT equalized from their own
%      LTF) and its EVM measured against the nearest point of the
%      constellation the file name claims. It must be within 3 dB of what a
%      perfect regenerated packet reaches through the same pipeline and
%      receiver, reported as selfTestDataEvmDb, or below -80 dB. Files made before
%      papr_cp_shape had a floor set by band-limiting -- the steep filter at
%      the channel edge spread the transitions between OFDM symbols into the
%      next FFT window, about -43 dB for HT/VHT at 20 MHz with this receiver
%      -- and still pass against that older pipeline only if regenerated
%      references use it too, so regenerate rather than mix. There is no seed, so
%      the bits themselves cannot be checked; the 802.11 data field carries
%      no frame check sequence.
%
%   R is a flat struct suitable for a table row; R.pass is the verdict and
%   R.failures lists what failed.
%
%   See also VALIDATE_WIFI, VALIDATE_5G_FILE.

scriptDir = fileparts(mfilename('fullpath'));
addpath(scriptDir);

[~, base] = fileparts(binPath);
tok = regexp(base, '^wifi(\d)_mcs=(\d+)_bw=(\d+)_osf=([\d.]+)_(\d+)MB$', 'tokens', 'once');
if isempty(tok)
    error('validate_wifi_file:Name', 'Unrecognised file name %s.', base);
end
gen = str2double(tok{1});
mcs = str2double(tok{2});
bw = str2double(tok{3});
osf = str2double(tok{4});
mb = str2double(tok{5});
stds = {'', '', '', 'ht', 'vht', 'he', 'eht'};
fmts = {'', '', '', 'HT-MF', 'VHT', 'HE-SU', 'EHT-MU'};
std = stds{gen};
cbw = sprintf('CBW%d', bw);
fs = bw * 1e6;
idleUs = 16;

r = struct('file', [base '.bin'], 'standard', sprintf('wifi%d', gen), 'mcs', mcs, ...
    'bw', bw, 'mb', mb);
failures = {};

%% 1. Integrity
fid = fopen(binPath, 'r', 'ieee-le');
raw = fread(fid, inf, 'single=>double');
fclose(fid);
bytes = 4 * numel(raw);
x = complex(raw(1:2:end), raw(2:2:end));
clear raw
n = numel(x);
nNative = n / osf;
r.samples = n;
r.lengthOK = mod(bytes, 8) == 0 && bytes <= mb * 2^20 && bytes > 0.99 * mb * 2^20 && ...
    abs(nNative - round(nNative)) < 1e-6;
r.finiteOK = all(isfinite(x));
r.peak = max(abs(x));
r.peakOK = abs(r.peak - 1) < 1e-6;
if ~(r.lengthOK && r.finiteOK && r.peakOK)
    failures{end+1} = 'integrity';
end

%% 2. Spectrum
X = abs(fft(x)).^2;
f = ((0:n-1).' - n * ((0:n-1).' >= n/2)) * fs * osf / n;
inBand = abs(f) <= fs / 2;
r.outOfBandDb = 10*log10(sum(X(~inBand)) / max(sum(X(inBand)), realmin));
clear X f
if r.outOfBandDb > -100
    failures{end+1} = 'spectrum';
end

y = papr_loop_resample(x, round(nNative));   % exact: the loop is periodic and band-limited
N = numel(y);

%% Claimed configuration (payload length recovered below)
cfg = papr_std_config(std, bw, mcs, 1);
ind = wlanFieldIndices(cfg);
Ns = fs * 1e-6;                                % samples per microsecond

% A -70 dBc floor, as in the generators' own receiver checks: on a
% noiseless input wlanPacketDetect normalises by signal power and locks onto
% filter ringing in the idle gaps. Seeded, so results are repeatable.
stream = RandStream('twister', 'Seed', 1);
active = abs(y).^2;
level = mean(active(active > 0.1 * mean(active)));
yn = y + sqrt(level) * 10^(-70/20) * ...
    complex(randn(stream, N, 1), randn(stream, N, 1)) / sqrt(2);

%% 3. Layout: packet starts from energy
win = round(4 * Ns);
sm = movmean(abs(y).^2, win);
on = sm > 0.05 * level;
edges = find(diff([false; on]) == 1);
% A packet is on for at least its 20 us legacy preamble. Shorter runs are
% the 0.4 us fade-in of the first packet, which papr_wlan_crossfade puts at
% the end of the file because the file plays as a loop.
ends = find(diff([on; false]) == -1);
edges = edges(ends - edges + 1 >= 8 * Ns);
starts = max(1, edges - round(win/2));        % movmean centres the window
r.numPackets = numel(edges);

%% 4. Blind receiver on the first packet (decides the configuration)
% The legacy receiver functions stop at 160 MHz. A 320 MHz EHT preamble is
% sixteen copies of a 20 MHz one up to U-SIG, so a receiver can work on the
% lowest 20 MHz subchannel alone: mix it to baseband and decimate by 16.
if bw == 320
    rxScale = 16;
    t = (0:N-1).' / fs;
    ySub = resample(yn .* exp(1j*2*pi*150e6*t), 1, rxScale);
    cbwRx = 'CBW20';
    NsRx = Ns / rxScale;
    cfgRx = papr_std_config(std, 20, mcs, 1);
    indRx = wlanFieldIndices(cfgRx);
else
    rxScale = 1;
    ySub = yn;
    cbwRx = cbw;
    NsRx = Ns;
    cfgRx = cfg;
    indRx = ind;
end
lsigIdxRx = 16*NsRx + (1:4*NsRx);
toFull = @(k) (k - 1) * rxScale + 1;      % subchannel sample -> file sample

[rx1, pkt1Rx] = receive_legacy(ySub, ceil(starts(1) / rxScale), cbwRx, NsRx, lsigIdxRx);
pkt1 = toFull(pkt1Rx);
r.lsigParityOK = ~rx1.lsigFail;
r.detectedFormat = rx1.format;
r.formatOK = strcmp(rx1.format, fmts{gen});

g20 = mean(rx1.chEst(1:52));                  % lowest 20 MHz subchannel: gamma = 1
sig = format_sig(ySub, pkt1Rx, std, cfgRx, indRx, cbwRx, rx1, g20);
r.sigCrcOK = sig.crcOK;
r.sigMcs = sig.mcs;
r.sigMatchesName = sig.crcOK && (isnan(sig.mcs) || sig.mcs == mcs) && ...
    (isnan(sig.bw) || sig.bw == bw);
if ~(r.lsigParityOK && r.formatOK && r.sigCrcOK && r.sigMatchesName)
    failures{end+1} = 'signal-fields';
end

%% 5. Payload length from the file, then the exact preamble
[cfg, r.lengthRecovered, r.lengthMethod] = recover_length(cfg, std, yn, pkt1, ind, cbw, rx1, sig, mb);
ind = wlanFieldIndices(cfg);
meta = papr_field_meta(cfg, 1, idleUs);
stride = meta.packetLen + meta.idleLen;
dataField = data_field_name(std);
dataStart = double(ind.(dataField)(1));
r.packetUs = meta.packetLen / Ns;
r.dataSymbols = round(double(ind.(dataField)(2) - ind.(dataField)(1) + 1) / papr_symbol_us(cfg) / Ns);

% Every packet must start on the generator's stride from sample 0.
expectedStarts = (0:r.numPackets-1).' * stride + 1;
r.layoutOK = r.numPackets >= 1 && all(abs(starts - expectedStarts) <= win) && ...
    r.numPackets * stride <= N && abs(pkt1 - 1) < rxScale;
if ~r.layoutOK
    failures{end+1} = 'layout';
end

%% 5b. Where the peak is
% The shaping may change the first half of every CP and 0.4 us around each
% packet, which no receiver reads. The file's peak sets its PAPR and its
% 1.0 normalisation, so it must be a sample a receiver reads, not something
% the shaping built where nobody looks. The generator enforces this at 4x;
% here it is checked on the file's own samples. Resampling to the export
% rate moves peaks by hundredths of a dB, hence the 0.1 dB allowance.
if r.layoutOK
    freeX = papr_wlan_free_mask(cfg, osf, r.numPackets, idleUs, n);
    r.freePeakOverDb = 20*log10(max(abs(x(freeX))) / max(abs(x(~freeX))));
else
    r.freePeakOverDb = NaN;
end

%% 5c. Data-field PAPR, the quantity the generator matched
% The generator matched the data-field PAPR (peak and mean over the data
% field of every packet, PAPR_BURST_DB) at 4x to the mean in
% papr_targets.csv, within 0.05 dB. The file is band-limited and periodic,
% so resampling it back to 4x reproduces the matched waveform exactly and
% the figure must come back within that tolerance. The full-file PAPR, peak
% over the mean of everything a PA sees, is measured by build_manifest.py.
if r.layoutOK
    x4 = papr_loop_resample(x, round(nNative * 4));
    r.dataPaprDb = papr_burst_db(x4, papr_field_meta(cfg, 4, idleUs), r.numPackets, true);
    clear x4
    [r.targetMeanDb, r.targetStdDb] = papr_target(std, mcs, bw, 'data');
    r.dataPaprOverTargetDb = r.dataPaprDb - r.targetMeanDb;
else
    r.dataPaprDb = NaN;
    r.targetMeanDb = NaN;
    r.targetStdDb = NaN;
    r.dataPaprOverTargetDb = NaN;
end
% 0.05 dB is the generator's tolerance; 0.01 dB more covers the resampling.
if ~(abs(r.dataPaprOverTargetDb) <= 0.06)
    failures{end+1} = 'papr-target';
end
clear x freeX
if r.freePeakOverDb > 0.1
    failures{end+1} = 'free-peak';
end

passHz = papr_wlan_edge_hz(cfg);
stopHz = fs / 2;
% Compare from 1 us in to one symbol short of the data field. The shaping
% lets the samples just before a packet and at the start of each CP move,
% and the first data symbol's ringing reaches back across the preamble's
% last microseconds. Both depend on the payload and on the neighbouring
% packets, which the file does not let us reproduce.
guard = round(4 * Ns);
cmp = (Ns + 1):(dataStart - 1 - guard);
ref = filtered_packet(cfg, N, fs, passHz, stopHz, 11);
ref2 = filtered_packet(cfg, N, fs, passHz, stopHz, 12);
% The first half of every CP is the shaping's to use and follows the
% payload, so only the samples a receiver reads are compared.
freeN = papr_wlan_free_mask(cfg, 1, 1, 0, numel(ref));
cmp = cmp(~freeN(cmp));
r.selfTestPreambleDb = evm_db(ref(cmp), ref2(cmp));
lastStart = expectedStarts(end);
r.preambleEvmDb = max(evm_db(ref(cmp), y(cmp)), ...
    evm_db(ref(cmp), y(lastStart - 1 + cmp)));
if r.selfTestPreambleDb > -60
    failures{end+1} = 'preamble-self-test';
end
if r.preambleEvmDb > -50
    failures{end+1} = 'preamble';
end

%% 4 (again) and 6: last packet through the same receiver, data EVM on both
[rxL, pktLRx] = receive_legacy(ySub, ceil(starts(end) / rxScale), cbwRx, NsRx, lsigIdxRx);
pktL = toFull(pktLRx);
sigL = format_sig(ySub, pktLRx, std, cfgRx, indRx, cbwRx, rxL, mean(rxL.chEst(1:52)));
r.lastPacketOK = ~rxL.lsigFail && strcmp(rxL.format, fmts{gen}) && sigL.crcOK && ...
    isequal(rxL.lsigBits, rx1.lsigBits) && abs(pktL - lastStart) < rxScale;
if ~r.lastPacketOK
    failures{end+1} = 'last-packet';
end
r.dataEvmDb = max(data_evm_db(y, 1, cfg, std, ind), data_evm_db(y, lastStart, cfg, std, ind));
% The floor a perfect packet reaches through the same generator pipeline
% and receiver. It differs by standard and bandwidth, so the file is judged
% against it rather than a fixed number. Below -80 dB the 3 dB margin only
% measures rounding-level differences (wide EHT floors reach -113 dB, far
% below what any instrument resolves), so a file that low passes outright.
r.selfTestDataEvmDb = data_evm_db(ref, 1, cfg, std, ind);
if (r.dataEvmDb > r.selfTestDataEvmDb + 3 && r.dataEvmDb > -80) || r.dataEvmDb > -30
    failures{end+1} = 'data-evm';
end

r.failures = strjoin(failures, ';');
r.pass = isempty(failures);
end

%% ------------------------------------------------------------------------
function [rx, pkt] = receive_legacy(y, approxStart, cbw, Ns, lsigIdx)
% Packet detection, symbol timing, L-LTF channel estimate, L-SIG, format.
from = max(1, approxStart - 8*Ns);
seg = y(from:min(end, from + 400*Ns));
off = wlanPacketDetect(seg, cbw);
if isempty(off)
    off = 0;
end
t = wlanSymbolTimingEstimate(seg(off + 1:min(end, off + 40*Ns)), cbw);
pkt = from + off + t;                          % 1-based first sample of L-STF
p = y(pkt:end);
lltf = wlanLLTFDemodulate(p(8*Ns + (1:8*Ns)), cbw);
rx.chEst = wlanLLTFChannelEstimate(lltf, cbw);
rx.nVar = max(wlanLLTFNoiseEstimate(lltf), 1e-12);
[rx.lsigBits, rx.lsigFail] = wlanLSIGRecover(p(lsigIdx), rx.chEst, rx.nVar, cbw);
rx.format = wlanFormatDetect(p(16*Ns + (1:16*Ns)), rx.chEst, rx.nVar, cbw);
end

function sig = format_sig(y, pkt, std, cfg, ind, cbw, rx, g20)
% CRC-protected signal field of each format, decoded with standard functions.
sig = struct('crcOK', false, 'mcs', NaN, 'bw', NaN, 'length', NaN, 'bits', []);
p = y(pkt:end);
switch std
    case 'ht'
        [b, fail] = wlanHTSIGRecover(p(double(ind.HTSIG(1)):double(ind.HTSIG(2))), rx.chEst, rx.nVar, cbw);
        b = double(b);
        sig.crcOK = ~fail;
        sig.mcs = b(1:7).' * 2.^(0:6).';
        sig.bw = 20 * (1 + b(8));
        sig.length = b(9:24).' * 2.^(0:15).';
    case 'vht'
        [b, fail] = wlanVHTSIGARecover(p(double(ind.VHTSIGA(1)):double(ind.VHTSIGA(2))), rx.chEst, rx.nVar, cbw);
        b = double(b);
        sig.crcOK = ~fail;
        sig.bw = 20 * 2^(b(1:2).' * [1; 2]);
        sig.mcs = b(29:32).' * 2.^(0:3).';
    case 'he'
        d = wlanHEDemodulate(p(double(ind.HESIGA(1)):double(ind.HESIGA(2))), 'HE-SIG-A', cbw);
        info = wlanHEOFDMInfo('HE-SIG-A', cbw);
        s = d(info.DataIndices, :) / g20;
        [b, fail] = wlanHESIGABitRecover(s(1:52, :), rx.nVar);
        b = double(b);
        sig.crcOK = ~fail;
        sig.mcs = b(4:7).' * 2.^(0:3).';      % HE-SIG-A1 B3-B6
        sig.bw = 20 * 2^(b(20:21).' * [1; 2]);% HE-SIG-A1 B19-B20
    case 'eht'
        d = wlanEHTDemodulate(p(double(ind.USIG(1)):double(ind.USIG(2))), 'U-SIG', cfg);
        info = wlanEHTOFDMInfo('U-SIG', cfg);
        s = d(info.DataIndices, :) / g20;
        [b, fail] = wlanUSIGBitRecover(s(1:52, :), rx.nVar);
        b = double(b);
        sig.crcOK = ~any(fail);
        bwCode = b(4:6).' * 2.^(0:2).';       % U-SIG-1 B3-B5
        bwMap = [20 40 80 160 320 320];
        sig.bw = bwMap(min(bwCode + 1, numel(bwMap)));
        % The EHT MCS lives in EHT-SIG, which is checked through the exact
        % preamble comparison rather than decoded here.
end
sig.bits = b;
end

function [cfg, ok, method] = recover_length(cfg, std, y, pkt, ind, cbw, rx, sig, mb)
% Payload length that reproduces this packet's signal fields.
ok = false;
method = '';
switch std
    case 'ht'
        method = 'HT-SIG';
        if ~isnan(sig.length) && sig.length > 0
            cfg.PSDULength = sig.length;
            ok = lsig_matches(cfg, rx.lsigBits);
        end
    case 'vht'
        method = 'VHT-SIG-B';
        p = y(pkt:end);
        ltf = wlanVHTLTFDemodulate(p(double(ind.VHTLTF(1)):double(ind.VHTLTF(2))), cfg);
        chVht = wlanVHTLTFChannelEstimate(ltf, cfg);
        b = double(wlanVHTSIGBRecover(p(double(ind.VHTSIGB(1)):double(ind.VHTSIGB(2))), ...
            chVht, rx.nVar, cbw));
        nLen = containers.Map({20, 40, 80, 160}, {17, 19, 21, 21});
        L = b(1:nLen(sig.bw)).' * 2.^(0:nLen(sig.bw)-1).';
        for apep = 4*L : -1 : max(1, 4*L - 3)
            cfg.APEPLength = apep;
            if lsig_matches(cfg, rx.lsigBits)
                ok = true;
                return;
            end
        end
    otherwise
        % HE and EHT carry no length outside L-SIG, whose LENGTH field fixes
        % the packet duration: TXTIME = 20 + 4 (LENGTH + 3 + m) / 3 us, with
        % m = 1 or 2 for HE (IEEE 802.11ax 27.3.11.5) and m = 0 for EHT,
        % whose LENGTH is always a multiple of 3 (802.11be 36.3.12.5).
        % HE-SIG-A / U-SIG also carry the pre-FEC padding factor, the LDPC
        % extra symbol and PE disambiguity, which depend on the exact
        % length, so a length that merely gives the right duration is not
        % enough. The generators pick it deterministically -- 300 data
        % symbols fitted to the memory budget by papr_fit_airtime -- so
        % rebuild that first and accept it if its duration matches.
        L = lsig_length(rx.lsigBits);
        m = find(mod(L + 3 + (0:2), 3) == 0, 1) - 1;
        fs = wlanSampleRate(cfg);
        target = round((20 + 4 * (L + 3 + m) / 3) * fs * 1e-6);
        genOsf = 4;
        ex = papr_export_rate(fs, genOsf * fs, mb * 2^20 / 8);
        try
            cfgGen = papr_fit_airtime(cfg, genOsf, 16, ex.genSamples, 300);
            if packet_samples(cfgGen) == target
                cfg = cfgGen;
                ok = true;
                method = 'generator rule';
                return;
            end
        catch
        end
        % Fallback: any length with the right duration. The preamble
        % comparison will then report whether the padding fields agree.
        method = 'duration bisection';
        lo = 1;
        hi = 2^22;
        while lo < hi
            mid = floor((lo + hi) / 2);
            cfg = papr_payload(cfg, [], mid);
            if packet_samples(cfg) < target
                lo = mid + 1;
            else
                hi = mid;
            end
        end
        cfg = papr_payload(cfg, [], lo);
        ok = isequal(packet_samples(cfg), target);
end
end

function n = packet_samples(cfg)
% Inf past the standard's maximum packet duration, which the toolbox rejects.
try
    ind = wlanFieldIndices(cfg);
catch
    n = Inf;
    return;
end
n = 0;
for f = fieldnames(ind).'
    v = double(ind.(f{1}));
    if ~isempty(v)                          % e.g. HE-SIG-B in an HE-SU packet
        n = max(n, max(v(:)));
    end
end
end

function tf = lsig_matches(cfg, bits)
tf = isequal(double(lsig_bits(cfg)), double(bits(:)));
end

function b = lsig_bits(cfg)
[~, b] = wlanLSIG(cfg);
b = b(:);
end

function L = lsig_length(bits)
bits = double(bits(:));
L = bits(6:17).' * 2.^(0:11).';
end

function name = data_field_name(std)
names = struct('ht', 'HTData', 'vht', 'VHTData', 'he', 'HEData', 'eht', 'EHTData');
name = names.(std);
end

function ref = filtered_packet(cfg, N, fs, passHz, stopHz, seed)
% One regenerated packet through the generator's own pipeline: generated at
% 4x without symbol windowing, crossfaded inside the free half-CPs
% (papr_wlan_crossfade), band-limited by papr_cp_shape at 4x, then
% resampled exactly to the native rate. The shaping is local -- its
% ringing dies out within a few microseconds -- so the packet sits in a
% loop with 64 us of silence rather than one of the file's length.
genOsf = 4;
s = RandStream('twister', 'Seed', seed);
bits = randi(s, [0 1], 8 * payload_octets(cfg), 1);
pkt = wlanWaveformGenerator(papr_bits_arg(cfg, bits), cfg, 'NumPackets', 1, ...
    'IdleTime', 0, 'OversamplingFactor', genOsf, 'WindowTransitionTime', 0);
M = min(N, ceil(size(pkt, 1) / genOsf) + round(64e-6 * fs));
loop = zeros(genOsf * M, 1);
loop(1:size(pkt, 1)) = pkt(:, 1);
[free, ~, lay] = papr_wlan_free_mask(cfg, genOsf, 1, 0, numel(loop));
loop = papr_wlan_crossfade(loop, lay);
loop = papr_cp_shape(loop, genOsf * fs, passHz, stopHz, free, 300, 0.01, loop);
loop = papr_loop_resample(loop, M);
ref = loop(1:round(size(pkt, 1) / genOsf));
end

function n = payload_octets(cfg)
switch class(cfg)
    case {'wlanHTConfig', 'wlanVHTConfig'}
        n = sum(double(cfg.PSDULength));
    case 'wlanHESUConfig'
        n = sum(double(getPSDULength(cfg)));
    otherwise
        n = sum(double(psduLength(cfg)));
end
end

function e = evm_db(ref, rx)
g = (ref' * rx) / (ref' * ref);
e = 20*log10(norm(rx - g*ref) / norm(g*ref));
end

function d = fft_demod(x, info)
% Data subcarriers of each OFDM symbol. The FFT window starts three quarters
% of the way through the cyclic prefix, as receivers do (the toolbox
% default OFDMSymbolOffset), which keeps it clear of the symbol transition,
% where windowing and band-limiting spread energy from the next symbol. The
% cyclic shift this introduces is removed per subcarrier. There is no channel in a
% file, so no equalizer; the gain fit in DATA_EVM_DB absorbs scale and phase.
nfft = info.FFTLength;
cp = info.CPLength(1);
L = nfft + cp;
off = round(0.75 * cp);
nSym = floor(numel(x) / L);
X = reshape(x(1:nSym*L), L, nSym);
F = fft(X(off + (1:nfft), :), nfft, 1);
k = double(info.ActiveFrequencyIndices(:));
bins = mod(k, nfft) + 1;
A = F(bins, :) .* exp(1j * 2*pi * k * (cp - off) / nfft);
d = A(info.DataIndices, :);
end

function e = data_evm_db(y, pkt, cfg, std, ind)
% Data symbols equalized from the format's own LTF; EVM to the nearest point
% of the claimed constellation.
p = y(pkt:end);
f = @(name) p(double(ind.(name)(1)):double(ind.(name)(2)));
switch std
    case 'ht'
        eq = fft_demod(f('HTData'), wlanHTOFDMInfo('HT-Data', cfg));
    case 'vht'
        eq = fft_demod(f('VHTData'), wlanVHTOFDMInfo('VHT-Data', cfg));
    case 'he'
        ch = wlanHELTFChannelEstimate(wlanHEDemodulate(f('HELTF'), 'HE-LTF', cfg), cfg);
        d = wlanHEDemodulate(f('HEData'), 'HE-Data', cfg);
        info = wlanHEOFDMInfo('HE-Data', cfg);
        eq = d(info.DataIndices, :) ./ ch(info.DataIndices, 1, 1);
    case 'eht'
        ch = wlanEHTLTFChannelEstimate(wlanEHTDemodulate(f('EHTLTF'), 'EHT-LTF', cfg), cfg);
        d = wlanEHTDemodulate(f('EHTData'), 'EHT-Data', cfg);
        info = wlanEHTOFDMInfo('EHT-Data', cfg);
        eq = d(info.DataIndices, :) ./ ch(info.DataIndices, 1, 1);
end
if isa(cfg, 'wlanEHTMUConfig')
    c = double(wlanReferenceSymbols(cfg, 1));
else
    c = double(wlanReferenceSymbols(cfg));
end
% Remove the static phase before the first decisions. A file has no
% channel, but the standard itself rotates parts of the band (the upper
% 20 MHz of an HT/VHT 40 MHz packet by 90 degrees). QAM is symmetric under
% that rotation, so one fourth-power estimate over all symbols does. BPSK is
% not, so it gets one squared estimate per subcarrier. Per-subcarrier
% estimates are not used for QAM: with 256 to 4096 points the fourth-power
% statistic is too weak per subcarrier and would cap the measured EVM near
% -32 dB. Amplitude is never adjusted per subcarrier, so in-band ripple in a
% file still shows up as EVM.
if all(abs(imag(c)) < 1e-9)
    eq = eq .* exp(-1j * angle(mean(eq.^2, 2) / mean(c.^2)) / 2);
    eq = eq(:);
else
    eq = eq(:);
    eq = eq * exp(-1j * angle(mean(eq.^4) / mean(c.^4)) / 4);
end
eq = eq / sqrt(mean(abs(eq).^2));          % unit power, as the reference constellation
% Nearest point, in chunks to bound memory for 4096-QAM.
near = zeros(size(eq));
for k = 1:65536:numel(eq)
    j = k:min(numel(eq), k + 65535);
    [~, idx] = min(abs(eq(j) - c.'), [], 2);
    near(j) = c(idx);
end
% One complex gain absorbs any scale difference between the LTF the
% channel was estimated on and the data field; then decide again.
g = (near' * eq) / (near' * near);
eq = eq / g;
for k = 1:65536:numel(eq)
    j = k:min(numel(eq), k + 65535);
    [~, idx] = min(abs(eq(j) - c.'), [], 2);
    near(j) = c(idx);
end
e = 20*log10(norm(eq - near) / norm(near));
end
