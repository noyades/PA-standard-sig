function info = papr_otfs_config(bw, scs, N, modulation, pilotShare, osf)
%PAPR_OTFS_CONFIG Parameters of one OTFS configuration on NR numerology.
%   INFO = PAPR_OTFS_CONFIG(BW, SCS, N, MODULATION, PILOTSHARE, OSF) with BW
%   in MHz, SCS in kHz, N the Doppler bins (OFDM symbol durations) per
%   frame, MODULATION 'QPSK', '16QAM' or '64QAM', PILOTSHARE the embedded
%   pilot's share of transmitted power (0 = no pilot) and OSF the
%   oversampling over the NR nominal rate (4 for generation and targets).
%
%   OTFS is not standardized (TODO.md item 10). Every choice here is the
%   library's, fixed on 2026-11-30 and 2026-12-08:
%     - NR numerology: the channel's NR resource-block count (the same NRB
%       the 5G files use, from PAPR_5G_CONFIG) gives M = 12*NRB delay bins,
%       and one Doppler bin per NR symbol duration.
%     - Rectangular pulse, one cyclic prefix per frame, as long as the N NR
%       cyclic prefixes it replaces, so N frames last N NR symbols and the
%       airtime matches the 5G files.
%     - The frame body is the rectangular-pulse OTFS frame at the critical
%       rate (M samples per symbol), band-limited by interpolating the whole
%       frame period, not each symbol. That gives the same PAPR as
%       per-symbol interpolation (within 0.03 dB) without the hard symbol
%       edges inside the frame, which after the 5G transmit filter left a
%       -40 dB EVM floor. See PAPR_OTFS_FRAMES.
%     - Embedded pilot (Raviteja, Phan and Hong, IEEE TVT 2019): one
%       delay-Doppler impulse at the frame centre in a zero guard of
%       (2*lmax+1) delay x (4*kmax+1) Doppler bins, lmax = the NR cyclic
%       prefix in delay bins, kmax = 1 (only 3 Doppler bins fit at N = 4).
%       Its energy Ep sets PILOTSHARE = Ep / (Ep + data bins).
%
%   INFO has fields bw, scs, nrb, M, N, modulation, modOrder, pilotShare,
%   osf, fs, fsNominal, nfft (at fs), frequencyRange, cpPattern and
%   symPattern (cyclic-prefix and symbol lengths of one subframe at fs),
%   symbolsPerSubframe, lmax, kmax, guardDelay, guardDoppler (offsets about
%   the pilot), guardBins, pilotEnergy, pilotIndex ([delay doppler],
%   1-based) and dataBins.
%
%   See also PAPR_OTFS_FRAMES, PAPR_OTFS_MAP, PAPR_5G_CONFIG.

validateattributes(N, {'numeric'}, {'scalar', 'integer', '>=', 4, 'even'}, mfilename, 'N');
validateattributes(pilotShare, {'numeric'}, {'scalar', '>=', 0, '<', 1}, mfilename, 'pilotShare');
orders = struct('QPSK', 4, 'X16QAM', 16, 'X64QAM', 64);
key = upper(modulation);
if ~isletter(key(1))
    key = ['X' key];
end
if ~isfield(orders, key)
    error('papr_otfs_config:Modulation', 'MODULATION must be QPSK, 16QAM or 64QAM, got "%s".', modulation);
end

% NRB, sample rate and frequency range exactly as the 5G files have them.
[~, nr] = papr_5g_config('ul', bw, scs, 0, osf);
M = 12 * nr.nrb;
nfft = round(nr.fs / (scs * 1e3));
oi = nrOFDMInfo(nrCarrierConfig('SubcarrierSpacing', scs, 'NSizeGrid', nr.nrb), 'SampleRate', nr.fs);
cpPattern = double(oi.CyclicPrefixLengths(:));
symPattern = double(oi.SymbolLengths(:));
if any(symPattern - cpPattern ~= nfft)
    error('papr_otfs_config:Grid', 'nrOFDMInfo symbol lengths do not match an FFT of %d.', nfft);
end

% Pilot and guard. The normal NR CP is 144/2048 of the useful symbol at
% every SCS; in delay bins of 1/(M*SCS) that is 144*M/2048.
lmax = ceil(144 / 2048 * M);
kmax = 1;
guardDelay = -lmax:lmax;
guardDoppler = -min(2*kmax, floor((N-1)/2)) : min(2*kmax, floor(N/2) - 1);
pilotIndex = [M/2 + 1, N/2 + 1];
if pilotShare > 0
    guardBins = numel(guardDelay) * numel(guardDoppler);
    pilotEnergy = pilotShare * (M*N - guardBins) / (1 - pilotShare);
else
    guardBins = 0;
    pilotEnergy = 0;
end

info = struct( ...
    'bw', bw, 'scs', scs, 'nrb', nr.nrb, 'M', M, 'N', N, ...
    'modulation', upper(modulation), 'modOrder', orders.(key), ...
    'pilotShare', pilotShare, 'osf', osf, 'fs', nr.fs, 'fsNominal', nr.fsNominal, ...
    'nfft', nfft, 'frequencyRange', nr.frequencyRange, ...
    'cpPattern', cpPattern, 'symPattern', symPattern, ...
    'symbolsPerSubframe', numel(cpPattern), ...
    'lmax', lmax, 'kmax', kmax, 'guardDelay', guardDelay, 'guardDoppler', guardDoppler, ...
    'guardBins', guardBins, 'pilotEnergy', pilotEnergy, 'pilotIndex', pilotIndex, ...
    'dataBins', M*N - guardBins);
end
