function x = papr_afdm_grid(info, seed, symbolIndex)
%PAPR_AFDM_GRID DAFT-domain symbols of one AFDM symbol.
%   X = PAPR_AFDM_GRID(INFO, SEED, SYMBOLINDEX) is the INFO.M x 1 vector that
%   AFDM symbol SYMBOLINDEX (0-based) of the burst seeded with SEED carries:
%   random QAM of order INFO.modOrder (Gray, unit average power), then, when
%   INFO.pilotShare > 0, the guard zeroed and the pilot set. It is the one
%   place the data draw is defined, so the generator and the validator
%   cannot disagree on it. The seeding is the OTFS scheme with the AFDM
%   symbol in place of the frame:
%       rng(mod(SEED * 1000003 + SYMBOLINDEX, 2^32), 'twister')
%
%   See also PAPR_AFDM_SYMBOLS, PAPR_AFDM_CONFIG.

M = info.M; Q = info.modOrder;
rng(mod(double(seed) * 1000003 + symbolIndex, 2^32), 'twister');
x = qammod(randi([0 Q-1], M, 1), Q, 'UnitAveragePower', true);
if info.pilotShare > 0
    x(info.guardIndex) = 0;
    x(info.pilotIndex) = sqrt(info.pilotEnergy);
end
end
