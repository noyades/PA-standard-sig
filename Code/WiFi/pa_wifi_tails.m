function pa_wifi_tails(varargin)
%PA_WIFI_TAILS Measured PAPR pools for every WiFi request configuration.
%   PA_WIFI_TAILS('Stage', 'pools') draws a pool of candidates for every
%   configuration the WiFi request path accepts: each standard, bandwidth
%   and MCS with a data row in papr_targets.csv, at 4 and 8 MB. Draw s is
%   seed s (1 to Draws) through PAPR_WIFI_CANDIDATE with a NaN target, so
%   nothing is shaped and the draw costs what a rejected request candidate
%   costs; its value is STATS.p0, the plainly filtered PAPR the request
%   search measures. Shaping moves it by at most 0.04 dB (TODO item 12,
%   pilot 2026-12-30). Each pool is a CSV (seed,paprDb) in PoolDir, written
%   as it goes, so an interrupted run resumes where it stopped.
%
%   PA_WIFI_TAILS('Stage', 'summary') reads the pools and writes TailsCsv:
%   per configuration the mean, std, median, the levels 1 draw in 50 falls
%   below (p2) and above (p98), the same for 1 in 100 (p1, p99), each with
%   a 95% distribution-free interval, and the pool's minimum and maximum
%   with their seeds. A request may ask for a target from p2 to p98
%   (docs/request-rules.js): on the pilot's pools a 3,000-attempt search
%   reaches every such target at least 96% of the time down to 0.02 dB
%   tolerance, where p1 and p99 fall to 45%. These are measured,
%   not fitted: the distributions are right-skewed, so mean +/- k*std
%   misplaces both tails, and the target table's mean is not the request
%   path's for wide channels (TODO item 12).
%
%   Options:
%     'Draws'     pool size (default 1000)
%     'Sizes'     file sizes in MB (default [4 8])
%     'Standards' cell of 'ht', 'vht', 'he', 'eht' (default all)
%     'Shard'     [i k]: this process takes configurations i, i+k, i+2k, ...
%     'PoolDir'   default Code/WiFi/tail_pools
%     'TailsCsv'  default Code/WiFi/wifi_papr_tails.csv
%
%   See also PAPR_WIFI_SETUP, PAPR_WIFI_CANDIDATE, PAPR_SHAPE_LOOP.

here = fileparts(mfilename('fullpath'));
p = inputParser;
p.addParameter('Stage', 'pools');
p.addParameter('Draws', 1000);
p.addParameter('Sizes', [4 8]);
p.addParameter('Standards', {'ht', 'vht', 'he', 'eht'});
p.addParameter('Shard', [1 1]);
p.addParameter('PoolDir', fullfile(here, 'tail_pools'));
p.addParameter('TailsCsv', fullfile(here, 'wifi_papr_tails.csv'));
p.parse(varargin{:});
opt = p.Results;

T = readtable(fullfile(here, 'papr_targets.csv'), 'TextType', 'string');
T = T(T.mode == "data" & ismember(T.standard, string(opt.Standards)), :);
cfgs = struct('standard', {}, 'bw', {}, 'mcs', {}, 'mb', {}, 'tableMean', {}, 'tableStd', {});
for r = 1:height(T)
    for mb = opt.Sizes
        cfgs(end+1) = struct('standard', char(T.standard(r)), 'bw', T.bw(r), 'mcs', T.mcs(r), ...
            'mb', mb, 'tableMean', T.mean_db(r), 'tableStd', T.std_db(r)); %#ok<AGROW>
    end
end

switch opt.Stage
    case 'pools'
        if ~isfolder(opt.PoolDir), mkdir(opt.PoolDir); end
        mine = opt.Shard(1):opt.Shard(2):numel(cfgs);
        fprintf('%d configurations, this process takes %d\n', numel(cfgs), numel(mine));
        for c = mine
            make_pool(cfgs(c), opt);
        end
    case 'summary'
        make_summary(cfgs, opt);
    otherwise
        error('pa_wifi_tails:Stage', 'Stage must be ''pools'' or ''summary''.');
end
end

function f = pool_file(c, opt)
f = fullfile(opt.PoolDir, sprintf('wifi_pool_%s_bw=%d_mcs=%d_%dMB.csv', c.standard, c.bw, c.mcs, c.mb));
end

function make_pool(c, opt)
f = pool_file(c, opt);
done = 0;
if isfile(f)
    P = readmatrix(f);
    done = size(P, 1);
    if done > 0 && ~isequal(P(:, 1), (1:done).')
        error('pa_wifi_tails:Pool', '%s does not hold seeds 1..%d in order.', f, done);
    end
end
if done >= opt.Draws
    fprintf('%s: %d draws already\n', f, done);
    return
end
prep = papr_wifi_setup(struct('standard', c.standard, 'bandwidthMHz', c.bw, 'mcs', c.mcs, 'mb', c.mb));
if done == 0
    fid = fopen(f, 'w'); fprintf(fid, 'seed,paprDb\n'); fclose(fid);
end
t0 = tic;
fid = fopen(f, 'a');
for s = done+1:opt.Draws
    [~, ~, st] = papr_wifi_candidate(prep, s, NaN, 0, []);
    fprintf(fid, '%d,%.6f\n', s, st.p0);
    if mod(s, 100) == 0
        fclose(fid); fid = fopen(f, 'a');         % keep what is done on disk
    end
end
fclose(fid);
fprintf('%s %3d MHz MCS %2d %d MB: %d draws, %d packets, %.0f s\n', ...
    c.standard, c.bw, c.mcs, c.mb, opt.Draws, prep.numPackets, toc(t0));
end

function make_summary(cfgs, opt)
rows = {};
missing = 0;
for c = cfgs
    f = pool_file(c, opt);
    if ~isfile(f), missing = missing + 1; continue; end
    P = readmatrix(f);
    n = size(P, 1);
    if n < opt.Draws, missing = missing + 1; continue; end
    P = P(1:opt.Draws, :); n = opt.Draws;
    assert(isequal(P(:, 1), (1:n).'), 'pa_wifi_tails:Pool', '%s: seeds are not 1..%d', f, n);
    x = sort(P(:, 2));
    [k1, lo1, hi1] = quantile_ci(n, 0.01);
    [k2, lo2, hi2] = quantile_ci(n, 0.02);
    [k98, lo98, hi98] = quantile_ci(n, 0.98);
    [k99, lo99, hi99] = quantile_ci(n, 0.99);
    [mn, iMin] = min(P(:, 2)); [mx, iMax] = max(P(:, 2));
    rows(end+1, :) = {c.standard, c.bw, c.mcs, c.mb, n, mean(x), std(x), x(ceil(n/2)), ...
        x(k1), x(lo1), x(hi1), x(k2), x(lo2), x(hi2), x(k98), x(lo98), x(hi98), ...
        x(k99), x(lo99), x(hi99), mn, P(iMin, 1), mx, P(iMax, 1), ...
        c.tableMean, c.tableStd}; %#ok<AGROW>
end
if missing
    fprintf('%d of %d pools missing or short of %d draws; not in the table.\n', missing, numel(cfgs), opt.Draws);
end
S = cell2table(rows, 'VariableNames', {'standard', 'bw', 'mcs', 'mb', 'draws', 'mean_db', 'std_db', ...
    'p50_db', 'p1_db', 'p1_lo_db', 'p1_hi_db', 'p2_db', 'p2_lo_db', 'p2_hi_db', ...
    'p98_db', 'p98_lo_db', 'p98_hi_db', 'p99_db', 'p99_lo_db', 'p99_hi_db', ...
    'min_db', 'min_seed', 'max_db', 'max_seed', 'table_mean_db', 'table_std_db'});
writetable(S, opt.TailsCsv);
fprintf('Wrote %s (%d configurations)\n', opt.TailsCsv, height(S));
end

function [k, lo, hi] = quantile_ci(n, p)
% Order statistics for the p-quantile of n draws, as in PA_SC_LOOP: the
% point estimate x(k), k = ceil(p*n), and a 95% distribution-free interval
% [x(lo), x(hi)]: the number of draws below the true quantile is
% Binomial(n, p).
k = ceil(p * n);
sd = sqrt(n * p * (1 - p));
j = max(0, floor(n * p - 8 * sd - 2)):min(n - 1, ceil(n * p + 8 * sd + 2));
cdf = betainc(1 - p, n - j, j + 1);          % P(B <= j)
lo = max(1, j(find(cdf <= 0.025, 1, 'last')) + 1);
hi = min(n, j(find(cdf >= 0.975, 1, 'first')) + 1);
if isempty(lo), lo = 1; end
if isempty(hi), hi = n; end
end
