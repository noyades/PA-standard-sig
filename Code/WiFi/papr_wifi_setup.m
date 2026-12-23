function prep = papr_wifi_setup(spec)
%PAPR_WIFI_SETUP Everything the WiFi PAPR search needs that does not depend on the seed.
%   PREP = PAPR_WIFI_SETUP(SPEC) builds the configuration, packet layout,
%   transmit filter and shaping mask that pa_wifi_ht.m, pa_wifi_vht.m,
%   pa_wifi_he.m and pa_wifi_eht.m use for one file, so the generators and
%   PAPR_WIFI_REGENERATE share one definition of it. SPEC has fields
%     standard     - 'ht', 'vht', 'he' or 'eht'
%     bandwidthMHz - channel bandwidth
%     mcs          - MCS index
%     mb           - memory label of the file (4, 8 or 16)
%     genSymbols   - HE/EHT only, optional: data symbols asked of one packet
%                    before the memory fit (default 300, capped at the TXOP
%                    limit; PAPR_GEN_SYMBOLS in the generators)
%
%   The payload size is each standard's own rule, unchanged from the
%   generators: HT and VHT ask for 1.5 ms at an approximate data rate, HE
%   and EHT for a data-symbol count. PAPR_FIT_AIRTIME then shortens the
%   packet only if it does not fit the memory label.
%
%   PREP has fields standard, bandwidthMHz, mcs, mb, cfg, osf, idleSec,
%   idleUs, ex (PAPR_EXPORT_RATE), fit (PAPR_FIT_AIRTIME), numPackets,
%   samplesPerPacket, nPad, loopLen, nBits, fsGen, passHz, stopHz, meta
%   (PAPR_FIELD_META), freeMask, freeLayout, measureDataFieldOnly and
%   modeTag.
%
%   See also PAPR_WIFI_CANDIDATE, PAPR_WIFI_EXPORT, PAPR_WIFI_REGENERATE.

std = lower(spec.standard);
BW = spec.bandwidthMHz;
mcs = spec.mcs;
numTX = 1;
osf = 4;                 % generation and PAPR-matching rate, as the targets
bytesPerSample = 8;      % float32 I and Q
chanBW = ['CBW' num2str(BW)];

% Export rate and the sample budget at the generation rate.
ex = papr_export_rate(BW*1e6, BW*1e6*osf, (spec.mb * 1024 * 1024) / bytesPerSample);

switch std
    case {'ht', 'vht'}
        % 16 us idle, held in seconds by these two generators.
        idleSec = 16e-6;
        idleUs = idleSec * 1e6;
        if strcmp(std, 'ht')
            cfg = wlanHTConfig('ChannelBandwidth', chanBW);
            cfg.GuardInterval = 'Long';
            cfg.MCS = mcs;
            cfg.NumSpaceTimeStreams = numTX;
            cfg.NumTransmitAntennas = numTX;
            if BW == 20
                rates = [6.5, 13, 19.5, 26, 39, 52, 58.5, 65] * 1e6;
            else
                rates = [13.5, 27, 40.5, 54, 81, 108, 121.5, 135] * 1e6;
            end
            cfg.PSDULength = min(max(floor((1.5e-3 * rates(mcs + 1)) / 8), 500), 65535);
        else
            cfg = wlanVHTConfig('ChannelBandwidth', chanBW);
            cfg.MCS = mcs;
            cfg.NumSpaceTimeStreams = numTX;
            cfg.NumTransmitAntennas = numTX;
            if BW == 20
                rates = [6.5, 13, 19.5, 26, 39, 52, 58.5, 65, 78, 78] * 1e6;
            elseif BW == 40
                rates = [13.5, 27, 40.5, 54, 81, 108, 121.5, 135, 162, 180] * 1e6;
            elseif BW == 80
                rates = [29.3, 58.5, 87.8, 117, 175.5, 234, 263.3, 292.5, 351, 390] * 1e6;
            else
                rates = [58.5, 117, 175.5, 234, 351, 468, 526.5, 585, 702, 780] * 1e6;
            end
            if BW == 20 && mcs == 9
                error('papr_wifi_setup:Invalid', 'MCS 9 is not valid for a 20 MHz bandwidth in Wi-Fi 5.');
            end
            cfg.APEPLength = min(max(floor((1.5e-3 * rates(mcs + 1)) / 8), 500), 1048575);
        end
        [cfg, fit] = papr_fit_airtime(cfg, osf, idleUs, ex.genSamples);

    case {'he', 'eht'}
        % 16 us idle, held in microseconds by these two generators.
        idleUs = 16;
        idleSec = idleUs * 1e-6;
        maxSymbols = 339;                      % 5.484 ms TXOP at 3.2 us GI, as both scripts
        genSymbols = 300;
        if isfield(spec, 'genSymbols') && ~isempty(spec.genSymbols)
            genSymbols = spec.genSymbols;
        end
        cfg = papr_std_config(std, BW, mcs, numTX);
        cfg = papr_payload(cfg, mcs, 1);       % MCS now, payload length from the fit
        [cfg, fit] = papr_fit_airtime(cfg, osf, idleUs, ex.genSamples, min(genSymbols, maxSymbols));

    otherwise
        error('papr_wifi_setup:UnknownStandard', ...
            'Unknown standard "%s"; expected ht, vht, he or eht.', spec.standard);
end

prep = struct();
prep.standard = std;
prep.bandwidthMHz = BW;
prep.mcs = mcs;
prep.mb = spec.mb;
prep.cfg = cfg;
prep.osf = osf;
prep.idleSec = idleSec;
prep.idleUs = idleUs;
prep.ex = ex;
prep.fit = fit;
prep.numPackets = fit.numPackets;
prep.samplesPerPacket = fit.samplesPerPacket;
prep.nPad = ex.genSamples - fit.numPackets * fit.samplesPerPacket;
prep.loopLen = fit.numPackets * fit.samplesPerPacket + prep.nPad;
prep.nBits = 8 * fit.octets * fit.numPackets;
prep.meta = papr_field_meta(cfg, osf, idleUs);

% Transmit filter: flat across the occupied band, zero from the channel
% edge on, so the file's own sidelobes do not mask the PA's regrowth.
prep.fsGen = wlanSampleRate(cfg) * osf;
prep.passHz = papr_wlan_edge_hz(cfg);
prep.stopHz = BW * 1e6 / 2;

% Samples the shaping may change: the first half of every cyclic prefix
% and a little silence around each packet (see papr_cp_shape).
[prep.freeMask, ~, prep.freeLayout] = papr_wlan_free_mask(cfg, osf, fit.numPackets, idleUs, prep.loopLen);
[prep.measureDataFieldOnly, prep.modeTag] = papr_measure_mode(true);
end
