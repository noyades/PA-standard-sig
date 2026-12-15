function pa_sc_loop(varargin)
%PA_SC_LOOP Single-carrier QAM files as seamless, exactly band-limited loops.
%   PA_SC_LOOP() regenerates every file under Signals/Single Carrier.
%   PA_SC_LOOP('Stage', S) runs one stage: 'targets', 'files' or 'all'
%   (default). 'Orders', 'Alphas' and 'Lengths' restrict the sweep.
%   The constellation figures come from Code/SC/sc_constellations.py, which
%   reads the written files: MATLAB's print and exportgraphics hang under
%   matlab -batch on this setup.
%
%   Why. The files published in June 2026 were cut from a linearly filtered
%   symbol stream (14-42 symbol truncated RRC, 56 zero symbols each side).
%   A signal generator plays a file as a loop, and none of those files ended
%   where it started: the jump at the wrap was about 1x the RMS amplitude.
%   Looped, it put 25-38 dBc of energy outside the channel (100 and 1k
%   symbols) and lifted the PAPR of five 100-symbol files by 0.1-0.6 dB;
%   at every length the truncated filter left a -38 to -50 dBc floor. The
%   WiFi and 5G NR files, by contrast, loop seamlessly below -125 dBc.
%
%   How. The symbols are placed on a grid of L = N*SPS samples and shaped
%   in the frequency domain by the exact root-raised-cosine spectrum of the
%   loop: Y = U .* H, H = sqrt(SPS * RC(f)). The file is then one period of
%   a periodic signal, band-limited exactly to (1+alpha)/2 of the symbol
%   rate, with no truncation sidelobes and no ISI floor: a matched filter
%   with the same H returns the symbols to numerical precision.
%
%   PAPR. Measured as before, on the stored samples at SPS = 4: peak over
%   mean of |y|^2. Every file is matched within TOL to a target:
%     papr=avg  the mean PAPR of random loops of the same length
%     papr=max  the mean PAPR of random 1M-symbol loops, the value a long
%               measurement converges to (README, "Single-Carrier QAM")
%   The targets are recomputed for this pulse shape by Monte Carlo and saved
%   to Code/SC/sc_papr_targets.csv ('targets' stage). For the truncated
%   filter the loop means matched the cut-window means within 0.01 dB, so
%   loops are not by themselves a different statistic.
%
%   Files. Each .bin is float32 interleaved I,Q, peak-normalized to 1.0 like
%   the multi-carrier files. Its _properties.csv / .mat record the seed and
%   bits, and summary.txt in each folder the targets and results.
%   Validation/sc_validation.csv holds the self-checks run on the bytes
%   written: loop out-of-band power, matched-filter EVM, PAPR vs target,
%   peak, and file length.
%
%   Tails. PA_SC_LOOP('Stage', 'tails') measures the upper tail of the
%   per-loop PAPR distribution (TODO item 12) and writes
%   Code/SC/sc_papr_tails.csv: the levels exceeded by 1 loop in 100, 1,000
%   and 10,000, each with a 95% distribution-free confidence interval, read
%   from a large pool of random loops. They are measured, not fitted: an
%   extreme-value fit to the mean and spread overstates them by up to
%   1.5 dB. Draws follow SELECT_LOOP's seeds and columns, so any draw can be
%   regenerated (docs/sc-gen.js). Not part of 'all'.
%
%   See also SC_LOOP_WAVEFORM.

p = inputParser;
p.addParameter('Stage', 'all');
p.addParameter('Orders', [16 64 256 1024 4096]);
p.addParameter('Alphas', [0.05 0.15 0.25 0.35 0.45]);
p.addParameter('Lengths', [100 1e3 1e4 1e5 1e6]);
p.addParameter('Tol', 0.02);
p.addParameter('Draws', []);        % 'tails' stage: override the draw counts
p.addParameter('PoolDir', '');      % 'tails' stage: where to keep every draw's PAPR
p.addParameter('TailsCsv', '');     % 'tails' stage: output (default Code/SC/sc_papr_tails.csv)
p.parse(varargin{:});
opt = p.Results;

here = fileparts(mfilename('fullpath'));
repo = fileparts(fileparts(here));
targetsCsv = fullfile(here, 'sc_papr_targets.csv');
tailsCsv = opt.TailsCsv;
if isempty(tailsCsv), tailsCsv = fullfile(here, 'sc_papr_tails.csv'); end
stage = lower(opt.Stage);

if any(strcmp(stage, {'all', 'targets'}))
    make_targets(opt, targetsCsv);
end
if any(strcmp(stage, {'all', 'files'}))
    make_files(opt, repo, targetsCsv);
end
if strcmp(stage, 'tails')            % not part of 'all': hours of compute
    make_tails(opt, tailsCsv, targetsCsv);
end
end

%% ------------------------------------------------------------------------
function make_targets(opt, targetsCsv)
% Mean and spread of the PAPR of random loops, per order, roll-off, length.
sps = 4;
trials = containers.Map({100, 1e3, 1e4, 1e5, 1e6}, {20000, 5000, 1000, 200, 60});
lengths = unique([opt.Lengths(:); 1e6]).';   % papr=max needs the 1M mean
rows = {};
for M = opt.Orders
    for a = opt.Alphas
        for N = lengths
            nT = trials(N);
            seed = config_seed(M, a, N, 0);
            papr = loop_papr_draws(M, a, N, sps, nT, seed);
            rows(end+1, :) = {M, a, N, mean(papr), std(papr), nT, seed}; %#ok<AGROW>
            fprintf('target %4d-QAM a=%.2f N=%7d: mean %.3f dB, std %.3f dB (%d loops)\n', ...
                M, a, N, mean(papr), std(papr), nT);
        end
    end
end
T = cell2table(rows, 'VariableNames', ...
    {'order', 'alpha', 'nsym', 'mean_db', 'std_db', 'trials', 'seed'});
if isfile(targetsCsv)
    % Keep rows for configurations not swept this time.
    old = readtable(targetsCsv);
    keep = ~ismember(old(:, {'order', 'alpha', 'nsym'}), T(:, {'order', 'alpha', 'nsym'}));
    T = [old(keep, :); T];
end
T = sortrows(T, {'order', 'alpha', 'nsym'});
writetable(T, targetsCsv);
fprintf('Wrote %s\n', targetsCsv);
end

function papr = loop_papr_draws(M, a, N, sps, nT, seed)
% PAPR of nT random loops, in batches that keep memory near 64 MB.
k = log2(M);
L = N * sps;
H = rrc_spectrum(L, sps, a);
batch = max(1, min(nT, floor(4e6 / L)));
papr = zeros(nT, 1);
s = RandStream('mt19937ar', 'Seed', seed);
done = 0;
while done < nT
    b = min(batch, nT - done);
    bits = randi(s, [0 1], N * k, b);
    y = loop_from_bits(bits, M, sps, H);
    pw = abs(y).^2;
    papr(done + (1:b)) = 10 * log10(max(pw, [], 1) ./ mean(pw, 1)).';
    done = done + b;
end
end

%% ------------------------------------------------------------------------
function make_tails(opt, tailsCsv, targetsCsv)
% Upper tail of the per-loop PAPR, measured on a large pool of random loops.
% Draw b*batch + c is column c of seed seed0 + b, as in SELECT_LOOP, with
% seed0 = CONFIG_SEED(..., 3). The CSV is rewritten after every
% configuration, so an interrupted run keeps what it finished; a rerun
% skips configurations already there with the same number of draws.
sps = 4;
% 100k and 1M were 1e4 and 1e3 loops until 2026-12-15; at those sizes only
% about 10 loops exceed 1 in 1,000 (100k) and 1 in 100 (1M).
draws = containers.Map({100, 1e3, 1e4, 1e5, 1e6}, {1e6, 1e6, 1e5, 1e5, 1e4});
levels = [0.99 0.999 0.9999];
names = {'p99', 'p99_9', 'p99_99'};
minExceed = 10;      % report a level only if at least this many loops exceed it
T0 = readtable(targetsCsv);
for M = opt.Orders
    for a = opt.Alphas
        for N = opt.Lengths
            tic;
            if isempty(opt.Draws), n = draws(N); else, n = opt.Draws; end
            L = N * sps;
            batch = max(1, min(20000, floor(4e6 / L)));
            n = ceil(n / batch) * batch;          % whole seeds only
            if isfile(tailsCsv)                   % resume: skip what is done
                old = readtable(tailsCsv);
                if any(old.order == M & abs(old.alpha - a) < 1e-9 & old.nsym == N & old.draws == n)
                    fprintf('tails %4d-QAM a=%.2f N=%7d: already in %s\n', M, a, N, tailsCsv);
                    continue;
                end
            end
            seed0 = config_seed(M, a, N, 3);
            papr = pool_papr(M, a, N, sps, n, batch, seed0);
            x = sort(papr);
            r = struct('order', M, 'alpha', a, 'nsym', N, 'draws', n, ...
                'seed0', seed0, 'batch', batch, 'mean_db', mean(papr), ...
                'std_db', std(papr), 'p50_db', x(ceil(0.5 * n)));
            for j = 1:numel(levels)
                p = levels(j);
                if n * (1 - p) >= minExceed
                    [k, lo, hi] = quantile_ci(n, p);
                    q = x(k);
                    win = sum(abs(papr - q) <= opt.Tol);
                    r.([names{j} '_db']) = q;
                    r.([names{j} '_lo_db']) = x(lo);
                    r.([names{j} '_hi_db']) = x(hi);
                    r.([names{j} '_exceed']) = sum(papr > q);
                    r.([names{j} '_draws_per_hit']) = n / max(win, 1);
                else
                    r.([names{j} '_db']) = NaN;
                    r.([names{j} '_lo_db']) = NaN;
                    r.([names{j} '_hi_db']) = NaN;
                    r.([names{j} '_exceed']) = NaN;
                    r.([names{j} '_draws_per_hit']) = NaN;
                end
            end
            [r.max_db, iMax] = max(papr);
            r.max_seed = seed0 + floor((iMax - 1) / batch);
            r.max_column = mod(iMax - 1, batch) + 1;
            % Consistency with the target table (independent seeds).
            t = T0(T0.order == M & abs(T0.alpha - a) < 1e-9 & T0.nsym == N, :);
            r.target_mean_db = t.mean_db;
            r.mean_z = (r.mean_db - t.mean_db) / sqrt(r.std_db^2 / n + t.std_db^2 / t.trials);
            r.seconds = toc;
            append_tail_row(tailsCsv, r);
            if ~isempty(opt.PoolDir)
                if ~isfolder(opt.PoolDir), mkdir(opt.PoolDir); end
                paprSingle = single(papr); %#ok<NASGU>
                save(fullfile(opt.PoolDir, sprintf('sc_tail_pool_%d_a%03d_N%d.mat', ...
                    M, round(a * 100), N)), 'paprSingle', 'seed0', 'batch', 'M', 'a', 'N');
            end
            fprintf(['tails %4d-QAM a=%.2f N=%7d: %8d loops, mean %.3f (z %+.1f), ' ...
                'p99 %.3f, p99.9 %.3f, p99.99 %.3f, max %.3f dB  [%.0f s]\n'], ...
                M, a, N, n, r.mean_db, r.mean_z, r.p99_db, r.p99_9_db, r.p99_99_db, ...
                r.max_db, r.seconds);
        end
    end
end
fprintf('Wrote %s\n', tailsCsv);
end

function papr = pool_papr(M, a, N, sps, n, batch, seed0)
% PAPR of draws 1..n, seeds and columns as in SELECT_LOOP.
k = log2(M);
H = rrc_spectrum(N * sps, sps, a);
papr = zeros(n, 1);
for b = 0:(n / batch - 1)
    s = RandStream('mt19937ar', 'Seed', seed0 + b);
    B = randi(s, [0 1], N * k, batch);
    pw = abs(loop_from_bits(B, M, sps, H)).^2;
    papr(b * batch + (1:batch)) = 10 * log10(max(pw, [], 1) ./ mean(pw, 1)).';
end
end

function [k, lo, hi] = quantile_ci(n, p)
% Order statistics for the p-quantile of n draws: the point estimate x(k),
% k = ceil(p*n), and a 95% distribution-free interval [x(lo), x(hi)]: the
% number of draws below the true quantile is Binomial(n, p).
k = ceil(p * n);
sd = sqrt(n * p * (1 - p));
j = max(0, floor(n * p - 8 * sd - 2)):min(n - 1, ceil(n * p + 8 * sd + 2));
cdf = betainc(1 - p, n - j, j + 1);          % P(B <= j)
lo = max(1, j(find(cdf <= 0.025, 1, 'last')) + 1);   % P(B < lo) <= 0.025
hi = min(n, j(find(cdf >= 0.975, 1, 'first')) + 1);  % P(B >= hi) <= 0.025
if isempty(lo), lo = 1; end
if isempty(hi), hi = n; end
end

function append_tail_row(tailsCsv, r)
T = struct2table(r);
if isfile(tailsCsv)
    old = readtable(tailsCsv);
    keep = ~(old.order == r.order & abs(old.alpha - r.alpha) < 1e-9 & old.nsym == r.nsym);
    T = [old(keep, :); T];
end
T = sortrows(T, {'order', 'alpha', 'nsym'});
writetable(T, tailsCsv);
end

%% ------------------------------------------------------------------------
function make_files(opt, repo, targetsCsv)
sps = 4;
T = readtable(targetsCsv);
target = @(M, a, N) T.mean_db(T.order == M & abs(T.alpha - a) < 1e-9 & T.nsym == N);
checks = {};
for M = opt.Orders
    for a = opt.Alphas
        for N = opt.Lengths
            d = sc_folder(repo, M, a, N);
            if ~isfolder(d)
                mkdir(d);
            end
            tAvg = target(M, a, N);
            tMax = target(M, a, 1e6);
            res = struct();
            for variant = {'avg', 'max'}
                v = variant{1};
                if strcmp(v, 'avg'), tgt = tAvg; else, tgt = tMax; end
                [bits, y, papr, seed, col, nDraws] = select_loop(M, a, N, sps, tgt, opt.Tol, ...
                    config_seed(M, a, N, 1 + strcmp(v, 'max')));
                base = sc_name(M, a, N, sps, v);
                write_file(d, base, y, bits, M, a, sps, papr, tgt, seed, col);
                c = check_file(fullfile(d, [base '.bin']), bits, M, a, sps, tgt, opt.Tol);
                c.draws = nDraws;
                checks(end+1, :) = struct2cell(c).'; %#ok<AGROW>
                res.(v) = c;
                fprintf('%-52s PAPR %.3f dB (target %.3f, %d draws)  OOB %.0f dBc  EVM %.0f dB  %s\n', ...
                    [base '.bin'], c.paprDb, tgt, nDraws, c.oobDbc, c.evmDb, pass_word(c.pass));
            end
            write_summary(d, M, a, N, tAvg, tMax, res);
        end
    end
end
names = fieldnames(c).';
C = cell2table(checks, 'VariableNames', names);
out = fullfile(repo, 'Validation', 'sc_validation.csv');
if isfile(out)
    old = readtable(out, 'TextType', 'char');
    old = old(~ismember(old.file, C.file), :);
    C = [old; C];
end
writetable(sortrows(C, 'file'), out);
fprintf('\n%d of %d SC files in this run passed. Report: %s\n', ...
    sum(cell2mat(checks(:, strcmp(names, 'pass')))), size(checks, 1), out);
end

function [bits, y, papr, seed, col, nDraws] = select_loop(M, a, N, sps, tgt, tol, seed0)
% First random loop whose PAPR lies within tol of tgt.
k = log2(M);
L = N * sps;
H = rrc_spectrum(L, sps, a);
batch = max(1, min(20000, floor(4e6 / L)));
nDraws = 0;
maxDraws = 5e7;
for b = 0:intmax
    seed = seed0 + b;
    s = RandStream('mt19937ar', 'Seed', seed);
    B = randi(s, [0 1], N * k, batch);
    Y = loop_from_bits(B, M, sps, H);
    pw = abs(Y).^2;
    pp = 10 * log10(max(pw, [], 1) ./ mean(pw, 1));
    hit = find(abs(pp - tgt) <= tol, 1);
    if ~isempty(hit)
        col = hit;
        bits = logical(B(:, hit));
        y = Y(:, hit);
        papr = pp(hit);
        nDraws = nDraws + hit;
        return;
    end
    nDraws = nDraws + batch;
    if nDraws >= maxDraws
        error('pa_sc_loop:NoMatch', ['%d-QAM alpha %.2f, %d symbols: no loop within ' ...
            '%.2f dB of %.3f dB in %d draws.'], M, a, N, tol, tgt, nDraws);
    end
end
end

function y = loop_from_bits(bits, M, sps, H)
% Exact-RRC loop(s) from bit column(s). Unit-average-power constellation.
sym = qammod(bits, M, 'InputType', 'bit', 'UnitAveragePower', true);
L = size(sym, 1) * sps;
u = zeros(L, size(sym, 2));
u(1:sps:end, :) = sym;
y = ifft(fft(u) .* H);
end

function H = rrc_spectrum(L, sps, a)
% Root-raised-cosine frequency response of an L-sample loop at sps samples
% per symbol, scaled so a matched filter returns the symbols exactly.
f = (0:L-1).' / L;
f(f >= 0.5) = f(f >= 0.5) - 1;
x = abs(f) * sps;                      % frequency in units of the symbol rate
rc = zeros(L, 1);
rc(x <= (1 - a) / 2) = 1;
band = x > (1 - a) / 2 & x <= (1 + a) / 2;
rc(band) = 0.5 * (1 + cos(pi / a * (x(band) - (1 - a) / 2)));
H = sqrt(sps * rc);
end

function write_file(d, base, y, bits, M, a, sps, papr, tgt, seed, col)
y = y / max(abs(y));
iq = zeros(2 * numel(y), 1, 'single');
iq(1:2:end) = real(y);
iq(2:2:end) = imag(y);
fid = fopen(fullfile(d, [base '.bin']), 'w', 'ieee-le');
fwrite(fid, iq, 'single');
fclose(fid);

shaping = 'exact RRC in the frequency domain (seamless loop)';
fid = fopen(fullfile(d, [base '_properties.csv']), 'w');
fprintf(fid, 'Modulation Order,%d\n', M);
fprintf(fid, 'RRC Roll-off Factor,%.6f\n', a);
fprintf(fid, 'Pulse Shaping,%s\n', shaping);
fprintf(fid, 'Oversampling Factor,%d\n', sps);
fprintf(fid, 'PAPR_dB,%.4f\n', papr);
fprintf(fid, 'Target_PAPR_dB,%.4f\n', tgt);
fprintf(fid, 'rngSeed,%d\n', seed);
fprintf(fid, 'rngColumn,%d\n', col);
fprintf(fid, 'Generator,Code/SC/pa_sc_loop.m\n');
fclose(fid);

rolloff = a; PAPR_dB = papr; targetPAPR_dB = tgt; rngSeed = seed; rngColumn = col; %#ok<NASGU>
randBits = bits; pulseShaping = shaping; %#ok<NASGU>
save(fullfile(d, [base '_properties.mat']), 'M', 'rolloff', 'sps', 'pulseShaping', ...
    'PAPR_dB', 'targetPAPR_dB', 'rngSeed', 'rngColumn', 'randBits');
end

function c = check_file(binPath, bits, M, a, sps, tgt, tol)
% Self-checks on the bytes written.
fid = fopen(binPath, 'r', 'ieee-le');
raw = fread(fid, inf, 'single=>double');
fclose(fid);
y = complex(raw(1:2:end), raw(2:2:end));
L = numel(y);
N = numel(bits) / log2(M);
[~, name, ext] = fileparts(binPath);
c.file = [name ext];
c.lengthOK = L == N * sps;
c.peak = max(abs(y));
c.peakOK = abs(c.peak - 1) < 1e-6;
pw = abs(y).^2;
c.paprDb = 10 * log10(max(pw) / mean(pw));
c.targetDb = tgt;
c.paprOK = abs(c.paprDb - tgt) <= tol + 1e-3;   % float32 rounding
% Out-of-band power of the loop's line spectrum, beyond the RRC band edge.
Y = abs(fft(y)).^2;
f = abs(((0:L-1).' - L * ((0:L-1).' >= L/2)) / L) * sps;
c.oobDbc = 10 * log10(sum(Y(f > (1 + a) / 2 + 1e-9)) / sum(Y) + realmin);
c.oobOK = c.oobDbc < -100;
% Matched filter, symbol-spaced samples, against the symbols the bits give.
H = rrc_spectrum(L, sps, a);
r = ifft(fft(y) .* H);
r = r(1:sps:end);
ref = qammod(double(bits), M, 'InputType', 'bit', 'UnitAveragePower', true);
g = (ref' * r) / (ref' * ref);
c.evmDb = 10 * log10(mean(abs(r / g - ref).^2) / mean(abs(ref).^2) + realmin);
c.evmOK = c.evmDb < -100;
c.pass = c.lengthOK && c.peakOK && c.paprOK && c.oobOK && c.evmOK;
end

function write_summary(d, M, a, N, tAvg, tMax, res)
fid = fopen(fullfile(d, 'summary.txt'), 'w');
fprintf(fid, '--- Sweep Summary %dQAM alpha %.2f ---\n', M, a);
fprintf(fid, 'Symbol Count: %s_symbols\n', sym_label(N));
fprintf(fid, 'Date and Time: %s\n', char(datetime('now', 'Format', 'yyyy-MM-dd HH:mm:ss')));
fprintf(fid, 'Pulse shaping: exact root-raised-cosine, frequency domain; each file is one period of a seamless loop\n');
fprintf(fid, 'Number of Data Symbols: %d\n', N);
fprintf(fid, 'Reference Avg. PAPR: %.2f dB (mean of random %d-symbol loops)\n', tAvg, N);
fprintf(fid, 'Reference Max. PAPR: %.4f dB (mean of random 1M-symbol loops)\n', tMax);
fprintf(fid, '-----------------------------------------------\n');
fprintf(fid, 'Found PAPR_average: %.2f dB\n', res.avg.paprDb);
fprintf(fid, 'EVM_RMS (matched filter): %.1f dB\n', res.avg.evmDb);
fprintf(fid, '-----------------------------------------------\n');
fprintf(fid, 'Found PAPR_max: %.2f dB\n', res.max.paprDb);
fprintf(fid, 'EVM_RMS (matched filter): %.1f dB\n', res.max.evmDb);
fprintf(fid, '-----------------------------------------------\n');
fprintf(fid, 'Generator: Code/SC/pa_sc_loop.m\n');
fclose(fid);
end

%% ------------------------------------------------------------------------
function d = sc_folder(repo, M, a, N)
d = fullfile(repo, 'Signals', 'Single Carrier', [sym_label(N) ' symbols'], ...
    sprintf('%dQAM', M), sprintf('alpha%03d', round(a * 100)));
end

function base = sc_name(M, a, N, sps, v)
base = sprintf('sc_%dqam_rrc_alpha=%.2f_sym=%s_osf=%d_papr=%s', M, a, sym_label(N), sps, v);
end

function s = sym_label(N)
labels = containers.Map({100, 1e3, 1e4, 1e5, 1e6}, {'100', '1k', '10k', '100k', '1M'});
s = labels(N);
end

function seed = config_seed(M, a, N, purpose)
% Deterministic, distinct seed per configuration and purpose
% (0 = targets, 1 = papr=avg selection, 2 = papr=max selection).
seed = mod(M * 1000003 + round(a * 100) * 10007 + round(log10(N)) * 101 + purpose * 7919, 2^31 - 1e6);
end

function w = pass_word(ok)
if ok, w = 'PASS'; else, w = 'FAIL'; end
end
