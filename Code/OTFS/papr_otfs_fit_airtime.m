function fit = papr_otfs_fit_airtime(info, budgetSamples, maxFrames)
%PAPR_OTFS_FIT_AIRTIME Longest OTFS burst of whole frames that fits the memory budget.
%   FIT = PAPR_OTFS_FIT_AIRTIME(INFO, BUDGETSAMPLES) packs as many whole
%   frames as fit BUDGETSAMPLES samples at INFO.fs; the rest of the loop is
%   zero padding. It follows the policy of PAPR_5G_FIT_AIRTIME and
%   PAPR_FIT_AIRTIME: the memory budget is the hard limit and airtime gives
%   way. A frame cannot be cut (its cyclic prefix and body only mean anything
%   whole), so when not even one frame fits it is an error naming the
%   shortfall; every channel and file size in the library fits at least one.
%
%   FIT = PAPR_OTFS_FIT_AIRTIME(..., MAXFRAMES) also caps the frame count.
%
%   FIT has fields numFrames, map (PAPR_OTFS_MAP of the burst), burstSamples,
%   padSamples, airtimeUs and symbols (NR symbol durations covered).
%
%   See also PAPR_5G_FIT_AIRTIME, PAPR_OTFS_MAP.

if nargin < 3 || isempty(maxFrames)
    maxFrames = Inf;
end
% Upper bound from the shortest possible frame, then exact.
minLen = info.N * info.nfft + info.N * min(info.cpPattern);
n = min(floor(budgetSamples / minLen), maxFrames);
while n > 0
    map = papr_otfs_map(info, n, 0);
    if map.total <= budgetSamples
        break;
    end
    n = n - 1;
end
if n == 0
    map = papr_otfs_map(info, 1, 0);
    error('papr_otfs_fit_airtime:NoRoom', ...
        'One %d-symbol frame (%d samples) does not fit the %d-sample budget.', ...
        info.N, map.total, budgetSamples);
end
fit = struct('numFrames', n, 'map', map, 'burstSamples', map.total, ...
    'padSamples', budgetSamples - map.total, ...
    'airtimeUs', 1e6 * map.total / info.fs, 'symbols', n * info.N);
end
