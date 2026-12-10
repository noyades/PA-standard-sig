function X = papr_otfs_grid(info, seed, frameIndex)
%PAPR_OTFS_GRID Delay-Doppler grid of one OTFS frame.
%   X = PAPR_OTFS_GRID(INFO, SEED, FRAMEINDEX) is the M x N grid frame
%   FRAMEINDEX (0-based) of the burst seeded with SEED carries: random QAM of
%   order INFO.modOrder (Gray, unit average power), then, when
%   INFO.pilotShare > 0, the guard zeroed and the pilot set. It is the one
%   place the data draw is defined, so the generator and the validator
%   cannot disagree on it.
%
%   See also PAPR_OTFS_FRAMES, PAPR_OTFS_CONFIG.

M = info.M; N = info.N; Q = info.modOrder;
rng(mod(double(seed) * 1000003 + frameIndex, 2^32), 'twister');
X = reshape(qammod(randi([0 Q-1], M*N, 1), Q, 'UnitAveragePower', true), M, N);
if info.pilotShare > 0
    X(info.pilotIndex(1) + info.guardDelay, info.pilotIndex(2) + info.guardDoppler) = 0;
    X(info.pilotIndex(1), info.pilotIndex(2)) = sqrt(info.pilotEnergy);
end
end
