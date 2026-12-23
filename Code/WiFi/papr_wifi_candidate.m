function [loop, paprDb, stats, burst, scramblerInit, bits] = papr_wifi_candidate(prep, seed, target, tol, stats)
%PAPR_WIFI_CANDIDATE One seed's band-limited, shaped WiFi loop, as the PAPR search makes it.
%   [LOOP, PAPRDB, STATS] = PAPR_WIFI_CANDIDATE(PREP, SEED, TARGET, TOL, STATS)
%   is one pass of the search loop in the pa_wifi_*.m generators. The
%   payload bits and the scrambler initialisation (1 to 127) are drawn, in
%   that order, from a Mersenne Twister stream seeded with SEED, so SEED
%   alone fixes the candidate and the global random generator is left
%   alone. The burst comes from wlanWaveformGenerator without symbol
%   windowing; then the idle pad, papr_wlan_crossfade and papr_shape_loop,
%   which shapes the loop only when its filtered PAPR predicts a hit within
%   TOL of TARGET (PAPRDB is Inf otherwise). LOOP is at the generation rate.
%   Pass STATS = [] on the first candidate and the returned STATS on every
%   later one. TOL = Inf shapes unconditionally, which is how a known seed
%   is regenerated.
%
%   [..., BURST, SCRAMBLERINIT, BITS] = ... also returns the shaped burst
%   without the pad, the scrambler initialisation and the payload bits
%   drawn from SEED, for the generators' receiver checks.
%
%   See also PAPR_WIFI_SETUP, PAPR_WIFI_EXPORT, PAPR_SHAPE_LOOP.

if nargin < 5
    stats = [];
end
s = RandStream('mt19937ar', 'Seed', seed);
bits = randi(s, [0 1], prep.nBits, 1);
scramblerInit = randi(s, [1 127]);

tx = wlanWaveformGenerator(papr_bits_arg(prep.cfg, bits), prep.cfg, ...
    'NumPackets', prep.numPackets, ...
    'IdleTime', prep.idleSec, ...
    'OversamplingFactor', prep.osf, ...
    'WindowTransitionTime', 0, ...
    'ScramblerInitialization', scramblerInit);

nBurst = size(tx, 1);
[loop, paprDb, stats] = papr_shape_loop( ...
    papr_wlan_crossfade([tx; zeros(prep.nPad, size(tx, 2))], prep.freeLayout), ...
    prep.fsGen, prep.passHz, prep.stopHz, prep.freeMask, nBurst, ...
    @(b) papr_burst_db(b, prep.meta, prep.numPackets, prep.measureDataFieldOnly), ...
    target, tol, stats, 0.01);
burst = loop(1:nBurst, :);
end
