%% proto_afdm_papr - throwaway PAPR prototype for TODO item 11 (AFDM)
%  Companion to Code/OTFS/proto_otfs_papr.m: same channel (20 MHz / 15 kHz,
%  106 RB, N = M = 1272 chirp subcarriers), same 8 ms burst (112 symbol
%  durations), same modulator, filter, seed and baselines, so the numbers
%  sit on the same axes as the OTFS prototype and papr_5g_targets.csv.
%
%  AFDM: one AFDM symbol per NR symbol duration. Critical-rate IDAFT
%      s = Lambda_c1^H * F^H * Lambda_c2^H * x,  Lambda_c = diag(exp(-j2*pi*c*n.^2))
%  then DFT-precoded onto the M contiguous NR subcarriers exactly as the
%  DFT-s-OFDM baseline is ("AFDM on an OFDM modulator"). With M even and
%  c1 = q/(2M), the chirp-periodic prefix equals a plain cyclic prefix, so
%  the NR CP is the CPP here.
%
%  c1 = (2*(alphaMax + kNu) + 1) / (2M), the usual rule from the maximum
%  normalized Doppler alphaMax and a fractional-Doppler guard kNu. Three
%  values: q = 1 (alphaMax 0, kNu 0), q = 3 (alphaMax + kNu = 1) and q = 13,
%  the largest q with q*(lMax+1) <= M for lMax = the NR CP in critical
%  samples (89). c2 = 0, plus one check at an irrational c2 = sqrt(2)/M
%  (it only rotates each data symbol, so it should not move PAPR).
%
%  Embedded pilot: one DAFT-domain pilot at the symbol centre with Q zeros
%  each side, Q = (lMax+1)*q - 1 (prototype choice; check against the AFDM
%  literature before relying on it). Energy relative to "energy-neutral"
%  (pilot carries the guard bins' energy). q = 13 has no room for a guard
%  (2Q+1 > M), so it is pilot-off only. A DAFT-domain impulse is a
%  constant-envelope chirp in time, unlike OTFS's delay-domain impulse.
%
%  2026-12-08: after c1 was fixed at q = 3 (c2 irrational), the sweep was cut
%  to those settings and the pilot set by its share of the symbol's power,
%  share = Ep / (Ep + data bins), matching proto_otfs_papr. Outputs carry the
%  suffix _share; the first run's files (pilot relative to energy-neutral,
%  q = 1/3/13) are kept unsuffixed.
%
%  Sampling cases and PAPR definition as proto_otfs_papr: crit (FFT = M),
%  nom (FFT 2048), gen (FFT 8192 + papr_loop_filter to the 5G mask).
%  Results, including the pooled gen-rate CCDF, are written as CSV before
%  anything else so nothing depends on MATLAB graphics.
%
%  Run:  matlab -batch "run('Code/AFDM/proto_afdm_papr.m')"

clear; rng(20261128);
here = fileparts(mfilename('fullpath'));
addpath(fullfile(here, '..', 'WiFi'));          % papr_loop_filter / _mask
outDir = fullfile(here, 'proto_results');
if ~exist(outDir, 'dir'), mkdir(outDir); end

nTrials = str2double(getenv_def('AFDM_PROTO_TRIALS', '60'));
nrb = 106; M = 12*nrb; scs = 15e3; bw = 20e6;
nSym = 112;
passHz = (6*nrb + 0.5) * scs;  stopHz = bw/2;
lMax = round(144 * M / 2048);                   % NR CP in critical samples
mods = {'QPSK', 4; '16QAM', 16; '64QAM', 64};
cases = struct('name', {'crit', 'nom', 'gen'}, 'nfft', {M, 2048, 8192}, 'filt', {false, false, true});

% {label, waveform, q (c1 = q/(2M)), c2, pilotShare, modIdx}
tag = 'share';                                  % output file suffix
cfgs = {};
for mi = 1:size(mods,1)
    m = mods{mi,1};
    cfgs(end+1,:) = {sprintf('CP-OFDM %s', m), 'ofdm', 0, 0, 0, mi}; %#ok<SAGROW>
    cfgs(end+1,:) = {sprintf('DFT-s-OFDM %s', m), 'dfts', 0, 0, 0, mi}; %#ok<SAGROW>
    for p = [0 0.01 0.10]
        if p == 0, ptag = 'off'; else, ptag = sprintf('%g%%', 100*p); end
        cfgs(end+1,:) = {sprintf('AFDM q=3 %s pilot %s', m, ptag), 'afdm', 3, sqrt(2)/M, p, mi}; %#ok<SAGROW>
    end
end
nCfg = size(cfgs, 1);
papr = nan(nCfg, numel(cases), nTrials);
pilotOverDataDb = nan(nCfg, 1);
guardBins = nan(nCfg, 1);
ccdfEdges = 0:0.1:30;
ccdf = zeros(nCfg, numel(ccdfEdges));

t0 = tic;
for c = 1:nCfg
    [~, wf, q, c2, pShare, mi] = cfgs{c,:};
    Q = mods{mi,2};
    for t = 1:nTrials
        seed = randi(2^31-1);
        for k = 1:numel(cases)
            rng(seed);
            [x, pr, gb] = build(wf, q, c2, pShare, Q, M, nSym, lMax, cases(k).nfft);
            if cases(k).filt
                x = papr_loop_filter(x, cases(k).nfft*scs, passHz, stopHz);
            end
            pw = abs(x).^2; mp = mean(pw);
            papr(c,k,t) = 10*log10(max(pw)/mp);
            if k == 3
                ccdf(c,:) = ccdf(c,:) + sum(10*log10(pw/mp) > ccdfEdges, 1) / numel(pw);
            end
        end
        pilotOverDataDb(c) = pr; guardBins(c) = gb;
    end
    fprintf('[%2d/%d] %-34s gen %6.2f dB  nom %6.2f  crit %6.2f  (%.0f s)\n', c, nCfg, cfgs{c,1}, ...
        mean(papr(c,3,:)), mean(papr(c,2,:)), mean(papr(c,1,:)), toc(t0));
end
ccdf = ccdf / nTrials;

T = table(string(cfgs(:,1)), string(cfgs(:,2)), cell2mat(cfgs(:,3)), cell2mat(cfgs(:,4)), ...
    string(mods(cell2mat(cfgs(:,6)),1)), cell2mat(cfgs(:,5)), guardBins, pilotOverDataDb, ...
    mean(papr(:,1,:),3), mean(papr(:,2,:),3), mean(papr(:,3,:),3), std(papr(:,3,:),0,3), ...
    'VariableNames', {'label','waveform','c1_q','c2','modulation','pilot_share','guard_bins', ...
    'pilot_over_data_db','crit_mean_db','nom_mean_db','gen_mean_db','gen_std_db'});
writetable(T, fullfile(outDir, sprintf('proto_afdm_papr_%s.csv', tag)));
C = array2table(ccdf.', 'VariableNames', cfgs(:,1).');
C = [table(ccdfEdges.', 'VariableNames', {'level_db'}) C];
writetable(C, fullfile(outDir, sprintf('proto_afdm_ccdf_%s.csv', tag)));
save(fullfile(outDir, sprintf('proto_afdm_papr_%s.mat', tag)), 'T', 'papr', 'ccdf', 'ccdfEdges', 'cfgs', 'nTrials');
fprintf('Data saved in %.1f min. Results in %s\n', toc(t0)/60, outDir);

% ===========================================================================
function [x, pilotOverDataDb, guardBins] = build(wf, q, c2, pShare, Q, M, nSym, lMax, nfft)
cpLen = round(144 * nfft / 2048) * ones(nSym, 1);
cpLen(1:7:end) = round(160 * nfft / 2048);
pilotOverDataDb = NaN; guardBins = 0;
qam = @(n) qammod(randi([0 Q-1], n, 1), Q, 'UnitAveragePower', true);
D = reshape(qam(M*nSym), M, nSym);
switch wf
    case 'ofdm'
        Xtf = D;
    case 'dfts'
        Xtf = fft(D) / sqrt(M);
    case 'afdm'
        n = (0:M-1).';
        c1 = q / (2*M);
        if pShare > 0
            Qg = (lMax+1)*q - 1;
            mp = M/2 + 1;
            D(mp-Qg:mp+Qg, :) = 0;
            guardBins = 2*Qg + 1;
            Ep = pShare * (M - guardBins) / (1 - pShare);   % Ep / (Ep + data) = share
            D(mp, :) = sqrt(Ep);
            pilotOverDataDb = 10*log10(Ep);
        end
        % IDAFT at the critical rate, then DFT-precode onto the subcarriers.
        s = exp(1j*2*pi*c1*n.^2) .* (ifft(exp(1j*2*pi*c2*n.^2) .* D) * sqrt(M));
        Xtf = fft(s) / sqrt(M);
end
x = ofdm_mod(Xtf, nfft, cpLen);
end

function x = ofdm_mod(Xtf, nfft, cpLen)
% Same modulator as proto_otfs_papr: subcarriers -M/2..M/2-1, IFFT, CP.
[M, L] = size(Xtf);
bins = mod((-M/2:M/2-1).', nfft) + 1;
G = zeros(nfft, L);
G(bins, :) = Xtf;
s = ifft(G) * sqrt(nfft);
x = zeros(sum(cpLen) + L*nfft, 1);
p = 0;
for l = 1:L
    nn = cpLen(l) + nfft;
    x(p+(1:nn)) = [s(end-cpLen(l)+1:end, l); s(:, l)];
    p = p + nn;
end
end

function v = getenv_def(name, def)
v = getenv(name);
if isempty(v), v = def; end
end
