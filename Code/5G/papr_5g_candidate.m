function [loop, paprDb, stats] = papr_5g_candidate(prep, seed, target, tol, stats)
%PAPR_5G_CANDIDATE One seed's band-limited, shaped loop, as the PAPR search makes it.
%   [LOOP, PAPRDB, STATS] = PAPR_5G_CANDIDATE(PREP, SEED, TARGET, TOL, STATS)
%   is one pass of the search loop in pa_5G_dl.m / pa_5G_ul.m: the burst
%   from papr_5g_generate with SEED, the idle pad, papr_5g_crossfade, and
%   papr_shape_loop, which shapes the loop only when its filtered PAPR
%   predicts a hit within TOL of TARGET (PAPRDB is Inf otherwise). LOOP is
%   at the generation rate. Pass STATS = [] on the first candidate and the
%   returned STATS on every later one. TOL = Inf shapes unconditionally,
%   which is how a known seed is regenerated.
%
%   See also PAPR_5G_SETUP, PAPR_5G_EXPORT, PAPR_SHAPE_LOOP.

if nargin < 5
    stats = [];
end
tx = papr_5g_generate(prep.cfg, prep.meta, prep.nUnits, 0, seed);
tx = tx(1:prep.nBurst, :);
[loop, paprDb, stats] = papr_shape_loop( ...
    papr_5g_crossfade([tx; zeros(prep.nPad, size(tx, 2))], prep.info, prep.cfg, prep.nBurst), ...
    prep.info.fs, prep.passHz, prep.stopHz, prep.freeMask, prep.nBurst, ...
    @(b) papr_burst_db(b, prep.meta, prep.nUnits, prep.measureDataFieldOnly), ...
    target, tol, stats, 0.01);
end
