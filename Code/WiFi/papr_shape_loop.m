function [loop, paprDb, stats] = papr_shape_loop(ideal, fs, passHz, stopHz, free, nBurst, paprFn, target, tol, stats, lambda)
%PAPR_SHAPE_LOOP Band-limit a candidate loop, shaping it only if its PAPR is close.
%   [LOOP, PAPRDB, STATS] = PAPR_SHAPE_LOOP(IDEAL, FS, PASSHZ, STOPHZ, FREE,
%   NBURST, PAPRFN, TARGET, TOL, STATS) is the step every generator's PAPR
%   search runs on each candidate. IDEAL is the whole unfiltered loop (burst
%   plus padding) at FS; PAPRFN(BURST) measures PAPR on its first NBURST
%   samples the same way the targets were measured. Pass STATS = [] on the
%   first candidate and the returned STATS on every later one.
%
%   PAPR_CP_SHAPE costs a few hundred FFTs of the loop (about 40 s for an
%   8 MB file), against a fraction of a second for PAPR_LOOP_FILTER, so a
%   candidate is shaped only when its plainly filtered PAPR predicts a hit.
%   Shaping shifts PAPR by an amount that is nearly the same for every
%   candidate of one file (-0.009 +/- 0.001 dB at 5 MHz NR, -0.08 to
%   +0.003 dB across 8-packet WiFi loops), so STATS learns that shift from the
%   candidates already shaped: until two have been, any candidate within
%   TOL + 0.3 dB is shaped; after that, those whose predicted PAPR is within
%   TOL plus three standard deviations of the shift. Every other candidate
%   is returned filtered and unshaped with PAPRDB = Inf, so the search
%   rejects it. A shaped candidate is measured again, so the PAPR the
%   search compares is always that of the loop it would export.
%   STATS.p0 is the plainly filtered PAPR of this candidate, before any
%   shaping (what the tail pools measure, see PA_WIFI_TAILS).
%
%   [...] = PAPR_SHAPE_LOOP(..., STATS, LAMBDA) is how the generators call
%   it: IDEAL is then the crossfaded ideal (PAPR_WLAN_CROSSFADE,
%   PAPR_5G_CROSSFADE), and the free samples are pulled towards it with
%   weight LAMBDA (0.01) rather than towards the plainly filtered loop.
%
%   See also PAPR_CP_SHAPE, PAPR_LOOP_FILTER.

if nargin < 10 || isempty(stats)
    stats = struct('shift', zeros(0, 1));
end

loop = papr_loop_filter(ideal, fs, passHz, stopHz);
p0 = paprFn(loop(1:nBurst, :));
stats.p0 = p0;
if numel(stats.shift) < 2
    hit = abs(p0 - target) <= tol + 0.3;
else
    hit = abs(p0 + mean(stats.shift) - target) <= tol + 3*std(stats.shift) + 0.005;
end
if ~hit
    paprDb = Inf;
    return
end
t0 = tic;
for c = 1:size(ideal, 2)
    if nargin < 11 || isempty(lambda)
        loop(:, c) = papr_cp_shape(ideal(:, c), fs, passHz, stopHz, free);
    else
        loop(:, c) = papr_cp_shape(ideal(:, c), fs, passHz, stopHz, free, 300, lambda, ideal(:, c));
    end
end
paprDb = paprFn(loop(1:nBurst, :));
% The peak must be a sample of the standard's waveform, not of the shaping.
% Protected samples match the ideal waveform to -65 dB or better; free ones
% only carry the filter's ringing, and occasionally swing above everything
% else (14 of 314 shaped 5G candidates rose 0.1 to 1.1 dB). Such a
% candidate is rejected outright, so every published file's peak sample
% is one a receiver reads.
a = max(abs(loop(1:nBurst, :)), [], 2);
fb = free(1:nBurst);
overDb = 20*log10(max(a(fb)) / max(a(~fb)));
stats.nShaped = getfield_default(stats, 'nShaped', 0) + 1;
if overDb > 0
    stats.nRejected = getfield_default(stats, 'nRejected', 0) + 1;
    fprintf('  shaped candidate %d: PAPR %.3f -> %.3f dB, rejected: a free sample is %.2f dB above the waveform''s peak, %.0f s\n', ...
        stats.nShaped, p0, paprDb, overDb, toc(t0));
    paprDb = Inf;
    return
end
stats.shift(end+1, 1) = paprDb - p0;
fprintf('  shaped candidate %d: PAPR %.3f -> %.3f dB (target %.3f), %.0f s\n', ...
    stats.nShaped, p0, paprDb, target, toc(t0));
end

function v = getfield_default(s, name, v)
if isfield(s, name)
    v = s.(name);
end
end
