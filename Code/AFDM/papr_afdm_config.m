function info = papr_afdm_config(bw, scs, modulation, pilotShare, osf)
%PAPR_AFDM_CONFIG Parameters of one AFDM configuration on NR numerology.
%   INFO = PAPR_AFDM_CONFIG(BW, SCS, MODULATION, PILOTSHARE, OSF) with BW in
%   MHz, SCS in kHz, MODULATION 'QPSK', '16QAM' or '64QAM', PILOTSHARE the
%   embedded pilot's share of transmitted power (0 = no pilot) and OSF the
%   oversampling over the NR nominal rate (4 for generation and targets).
%
%   AFDM is not standardized (TODO.md item 11). Every choice here is the
%   library's, fixed on 2026-12-08:
%     - NR numerology: the channel's NR resource-block count (the same NRB
%       the 5G files use, from PAPR_5G_CONFIG) gives N = 12*NRB chirp
%       subcarriers, and one AFDM symbol per NR symbol duration, each with
%       the NR cyclic prefix of that symbol.
%     - The AFDM symbol is the critical-rate IDAFT of Bemani, Ksairi and
%       Kountouris (IEEE TWC 2023),
%           s = Lambda_c1^H * F^H * Lambda_c2^H * x,
%           Lambda_c = diag(exp(-1j*2*pi*c*n.^2)),  n = 0..N-1,
%       F the unitary N-point DFT, band-limited to the N NR subcarriers
%       (PAPR_AFDM_SYMBOLS).
%     - c1 = 3/(2N), i.e. q = 2*(alpha_max + xi_nu) + 1 = 3: one Doppler bin
%       plus a fractional-Doppler guard. PAPR does not depend on c1.
%     - c2 = sqrt(2)/N, irrational as Bemani et al. recommend. It only
%       rotates each DAFT-domain symbol, so it does not move PAPR either.
%     - With N even and 2*N*c1 an integer, the chirp-periodic prefix equals
%       a plain cyclic prefix, so the NR cyclic prefix is the CPP.
%     - Embedded pilot: one DAFT-domain pilot at bin N/2+1 of every symbol,
%       with Q zero bins each side, Q = (lmax+1)*q - 1 (Bemani et al., the
%       guard for an integer-Doppler channel), lmax = the NR cyclic prefix in
%       critical samples, rounded up as for OTFS. Its energy Ep sets
%       PILOTSHARE = Ep / (Ep + data bins). The guard takes about 42% of the
%       symbol at every NR channel: a real cost of the guard rule on NR
%       numerology, recorded in the sidecar.
%
%   The OTFS helpers that only need the frame layout (PAPR_OTFS_MAP,
%   PAPR_OTFS_FIT_AIRTIME, PAPR_OTFS_CROSSFADE, PAPR_OTFS_FREE_MASK) are
%   reused with one AFDM symbol as the frame: INFO.N = 1 is the number of NR
%   symbols per frame, not the number of chirp subcarriers, which is INFO.M.
%
%   INFO has fields bw, scs, nrb, M (chirp subcarriers), N (= 1), q, c1, c2,
%   modulation, modOrder, pilotShare, osf, fs, fsNominal, nfft (at fs),
%   frequencyRange, cpPattern and symPattern (cyclic-prefix and symbol
%   lengths of one subframe at fs), symbolsPerSubframe, lmax, guardQ,
%   guardIndex (1-based bins zeroed, pilot included), guardBins,
%   pilotEnergy, pilotIndex (1-based) and dataBins.
%
%   See also PAPR_AFDM_SYMBOLS, PAPR_OTFS_CONFIG, PAPR_5G_CONFIG.

validateattributes(pilotShare, {'numeric'}, {'scalar', '>=', 0, '<', 1}, mfilename, 'pilotShare');
orders = struct('QPSK', 4, 'X16QAM', 16, 'X64QAM', 64);
key = upper(modulation);
if ~isletter(key(1))
    key = ['X' key];
end
if ~isfield(orders, key)
    error('papr_afdm_config:Modulation', 'MODULATION must be QPSK, 16QAM or 64QAM, got "%s".', modulation);
end

% NRB, sample rate and frequency range exactly as the 5G files have them.
[~, nr] = papr_5g_config('ul', bw, scs, 0, osf);
M = 12 * nr.nrb;
nfft = round(nr.fs / (scs * 1e3));
oi = nrOFDMInfo(nrCarrierConfig('SubcarrierSpacing', scs, 'NSizeGrid', nr.nrb), 'SampleRate', nr.fs);
cpPattern = double(oi.CyclicPrefixLengths(:));
symPattern = double(oi.SymbolLengths(:));
if any(symPattern - cpPattern ~= nfft)
    error('papr_afdm_config:Grid', 'nrOFDMInfo symbol lengths do not match an FFT of %d.', nfft);
end

q = 3;
c1 = q / (2*M);
c2 = sqrt(2) / M;
if mod(M, 2) ~= 0 || abs(2*M*c1 - round(2*M*c1)) > 1e-12
    error('papr_afdm_config:CPP', 'The chirp-periodic prefix equals a cyclic prefix only for even N and integer 2*N*c1.');
end

% Pilot and guard. The normal NR CP is 144/2048 of the useful symbol at
% every SCS; in critical samples (1/(N*SCS)) that is 144*N/2048.
lmax = ceil(144 / 2048 * M);
guardQ = (lmax + 1) * q - 1;
pilotIndex = M/2 + 1;
guardIndex = pilotIndex + (-guardQ:guardQ);
if guardIndex(1) < 1 || guardIndex(end) > M
    error('papr_afdm_config:Guard', 'A %d-bin guard does not fit %d chirp subcarriers.', numel(guardIndex), M);
end
if pilotShare > 0
    guardBins = numel(guardIndex);
    pilotEnergy = pilotShare * (M - guardBins) / (1 - pilotShare);
else
    guardBins = 0;
    pilotEnergy = 0;
end

info = struct( ...
    'waveform', 'afdm', 'bw', bw, 'scs', scs, 'nrb', nr.nrb, 'M', M, 'N', 1, ...
    'q', q, 'c1', c1, 'c2', c2, ...
    'modulation', upper(modulation), 'modOrder', orders.(key), ...
    'pilotShare', pilotShare, 'osf', osf, 'fs', nr.fs, 'fsNominal', nr.fsNominal, ...
    'nfft', nfft, 'frequencyRange', nr.frequencyRange, ...
    'cpPattern', cpPattern, 'symPattern', symPattern, ...
    'symbolsPerSubframe', numel(cpPattern), ...
    'lmax', lmax, 'guardQ', guardQ, 'guardIndex', guardIndex, 'guardBins', guardBins, ...
    'pilotEnergy', pilotEnergy, 'pilotIndex', pilotIndex, 'dataBins', M - guardBins);
end
