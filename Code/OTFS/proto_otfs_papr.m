%% proto_otfs_papr - throwaway PAPR prototype for TODO item 10 (OTFS)
%  Question: where does OTFS land between CP-OFDM and DFT-s-OFDM once it is
%  sampled and band-limited the way the library's 5G files are?
%
%  One channel: 20 MHz / 15 kHz (106 RB, M = 1272 subcarriers), 8 ms burst
%  (112 symbol durations), the same airtime as gen_papr_5g_targets. Every
%  waveform here goes through the same hand-written OFDM modulator, so the
%  comparison is internally consistent; CP-OFDM and DFT-s-OFDM are also
%  checked against papr_5g_targets.csv to tie it to the library.
%
%  OTFS: rectangular pulse, ISFFT (FFT along delay, IFFT along Doppler) onto
%  the same OFDM modulator. Two prefix structures:
%    'sym'   - NR cyclic prefix on every symbol (multicarrier OTFS)
%    'frame' - one prefix per N-symbol frame, same total length as the N NR
%              CPs it replaces (equal airtime; this is the inverse-Zak /
%              DD-domain form when the FFT size equals M)
%  Embedded pilot (Raviteja et al.): one DD impulse at the frame centre in a
%  zero guard of (2*lmax+1) delay x (4*kmax+1) Doppler bins, lmax = CP in
%  delay bins, kmax = 1. Pilot energy is set by its share of the frame's
%  power, share = Ep / (Ep + data bins), so OTFS and AFDM pilots compare
%  directly (2026-12-08; the first runs used energy relative to
%  "energy-neutral" and are kept in proto_otfs_papr.csv).
%
%  Three sampling cases:
%    crit - FFT size = M, no guard band, no filter (the textbook case)
%    nom  - NR nominal FFT (2048), no filter
%    gen  - 4x NR FFT (8192) + papr_loop_filter to the 5G mask: what the
%           library measures. Burst PAPR = max/mean over the 8 ms burst.
%
%  Run:  matlab -batch "run('Code/OTFS/proto_otfs_papr.m')"

clear; rng(20261128);
here = fileparts(mfilename('fullpath'));
addpath(fullfile(here, '..', 'WiFi'));          % papr_loop_filter / _mask
outDir = fullfile(here, 'proto_results');
if ~exist(outDir, 'dir'), mkdir(outDir); end

nTrials  = str2double(getenv_def('OTFS_PROTO_TRIALS', '60'));
nrb = 106; M = 12*nrb; scs = 15e3; bw = 20e6;
nSym = 112;                                     % 8 ms at 15 kHz
passHz = (6*nrb + 0.5) * scs;  stopHz = bw/2;
Ns   = [4 8 16 32];
cpModes = {'frame'};       % 'sym' dropped 2026-11-30: <= 0.1 dB from 'frame'
mods = {'QPSK', 4; '16QAM', 16; '64QAM', 64};
pilotShare = [0 0.01 0.10];                     % 0 = no pilot
tag = 'share';                                  % output file suffix
cases = struct('name', {'crit', 'nom', 'gen'}, 'nfft', {M, 2048, 8192}, 'filt', {false, false, true});

% Configurations: {label, waveform, N, cpMode, modIdx, pilotDb}
cfgs = {};
for mi = 1:size(mods,1)
    cfgs(end+1,:) = {sprintf('CP-OFDM %s', mods{mi,1}), 'ofdm', 0, 'sym', mi, 0}; %#ok<SAGROW>
    cfgs(end+1,:) = {sprintf('DFT-s-OFDM %s', mods{mi,1}), 'dfts', 0, 'sym', mi, 0}; %#ok<SAGROW>
    for N = Ns
        for cp = cpModes
            for p = pilotShare
                if p == 0, ptag = 'off'; else, ptag = sprintf('%g%%', 100*p); end
                cfgs(end+1,:) = {sprintf('OTFS N=%d %s-CP %s pilot %s', N, cp{1}, mods{mi,1}, ptag), ...
                    'otfs', N, cp{1}, mi, p}; %#ok<SAGROW>
            end
        end
    end
end
nCfg = size(cfgs, 1);
papr = nan(nCfg, numel(cases), nTrials);
pilotRatioDb = nan(nCfg, 1);
ccdfEdges = 0:0.1:30;                            % 10% pilot peaks near 21 dB
ccdf = zeros(nCfg, numel(ccdfEdges));            % gen case, pooled

t0 = tic;
for c = 1:nCfg
    [~, wf, N, cpMode, mi, pShare] = cfgs{c,:};
    Q = mods{mi,2};
    for t = 1:nTrials
        seed = randi(2^31-1);
        for k = 1:numel(cases)
            rng(seed);                           % same symbols in every case
            [x, pr] = build(wf, N, cpMode, Q, pShare, M, nSym, cases(k).nfft);
            if cases(k).filt
                x = papr_loop_filter(x, cases(k).nfft*scs, passHz, stopHz);
            end
            pw = abs(x).^2; mp = mean(pw);
            papr(c,k,t) = 10*log10(max(pw)/mp);
            if k == 3
                ccdf(c,:) = ccdf(c,:) + sum(10*log10(pw/mp) > ccdfEdges, 1) / numel(pw);
            end
        end
        pilotRatioDb(c) = pr;
    end
    fprintf('[%3d/%d] %-42s gen %6.2f dB  nom %6.2f  crit %6.2f  (%.0f s)\n', c, nCfg, cfgs{c,1}, ...
        mean(papr(c,3,:)), mean(papr(c,2,:)), mean(papr(c,1,:)), toc(t0));
end
ccdf = ccdf / nTrials;

% ---- Table -----------------------------------------------------------------
T = table(string(cfgs(:,1)), string(cfgs(:,2)), cell2mat(cfgs(:,3)), string(cfgs(:,4)), ...
    string(mods(cell2mat(cfgs(:,5)),1)), cell2mat(cfgs(:,6)), pilotRatioDb, ...
    mean(papr(:,1,:),3), mean(papr(:,2,:),3), mean(papr(:,3,:),3), std(papr(:,3,:),0,3), ...
    'VariableNames', {'label','waveform','N','cp','modulation','pilot_share','pilot_over_data_db', ...
    'crit_mean_db','nom_mean_db','gen_mean_db','gen_std_db'});
writetable(T, fullfile(outDir, sprintf('proto_otfs_papr_%s.csv', tag)));
C = array2table(ccdf.', 'VariableNames', cfgs(:,1).');
C = [table(ccdfEdges.', 'VariableNames', {'level_db'}) C];
writetable(C, fullfile(outDir, sprintf('proto_otfs_ccdf_%s.csv', tag)));
save(fullfile(outDir, sprintf('proto_otfs_papr_%s.mat', tag)), 'T', 'papr', 'ccdf', 'ccdfEdges', 'cfgs', 'nTrials');

fprintf('Data saved in %.1f min.\n', toc(t0)/60);
if ~strcmp(getenv_def('OTFS_PROTO_PLOTS', '0'), '1')
    return;      % exportgraphics hung in -batch here; plot from the .mat
end

% ---- Figures ---------------------------------------------------------------
pick = @(s) find(strcmp(cfgs(:,1), s));
for mi = [1 3]
    m = mods{mi,1};
    f = figure('Visible', 'off', 'Position', [100 100 900 560]);
    labs = {sprintf('CP-OFDM %s', m), sprintf('DFT-s-OFDM %s', m), ...
        sprintf('OTFS N=8 frame-CP %s pilot off', m), sprintf('OTFS N=16 frame-CP %s pilot off', m), ...
        sprintf('OTFS N=32 frame-CP %s pilot off', m), sprintf('OTFS N=16 sym-CP %s pilot off', m), ...
        sprintf('OTFS N=16 frame-CP %s pilot +0 dB', m)};
    hold on;
    for i = 1:numel(labs)
        semilogy(ccdfEdges, ccdf(pick(labs{i}),:), 'LineWidth', 1.4);
    end
    set(gca, 'YScale', 'log'); ylim([1e-6 1]); xlim([4 16]); grid on;
    xlabel('Instantaneous power / mean (dB)'); ylabel('CCDF');
    title(sprintf('20 MHz / 15 kHz, %s, 4x gen rate, 5G TX mask (%d trials x 8 ms)', m, nTrials));
    legend(labs, 'Location', 'southwest', 'Interpreter', 'none');
    exportgraphics(f, fullfile(outDir, sprintf('proto_otfs_ccdf_%s.png', m)));
    close(f);
end
fprintf('Done in %.1f min. Results in %s\n', toc(t0)/60, outDir);

% ===========================================================================
function [x, pilotOverDataDb] = build(wf, N, cpMode, Q, pShare, M, nSym, nfft)
% One 8 ms burst. CP lengths follow NR normal CP at 15 kHz (160 on symbols 0
% and 7 of each subframe, 144 otherwise, at FFT 2048), scaled to NFFT.
cpLen = round(144 * nfft / 2048) * ones(nSym, 1);
cpLen(1:7:end) = round(160 * nfft / 2048);
pilotOverDataDb = NaN;
qam = @(n) qammod(randi([0 Q-1], n, 1), Q, 'UnitAveragePower', true);
switch wf
    case 'ofdm'
        Xtf = reshape(qam(M*nSym), M, nSym);
        x = ofdm_mod(Xtf, nfft, cpLen);
    case 'dfts'
        Xtf = fft(reshape(qam(M*nSym), M, nSym)) / sqrt(M);
        x = ofdm_mod(Xtf, nfft, cpLen);
    case 'otfs'
        nFrames = ceil(nSym / N);
        lmax = ceil(144 / 2048 * M);             % CP in delay bins (1/(M*scs))
        kmax = 1;
        x = [];
        for fr = 1:nFrames
            X = reshape(qam(M*N), M, N);         % delay x Doppler
            if pShare > 0
                dl = -lmax:lmax; dk = -min(2*kmax, floor((N-1)/2)):min(2*kmax, floor(N/2)-1);
                lp = M/2 + 1; kp = N/2 + 1;
                X(lp+dl, kp+dk) = 0;
                G = numel(dl)*numel(dk);
                Ep = pShare * (M*N - G) / (1 - pShare);   % Ep / (Ep + data) = share
                X(lp, kp) = sqrt(Ep);
                pilotOverDataDb = 10*log10(Ep);
            end
            Xtf = fft(ifft(X, [], 2) * sqrt(N), [], 1) / sqrt(M);   % ISFFT
            idx = (fr-1)*N + (1:N);
            idx = idx(idx <= nSym);
            Xtf = Xtf(:, 1:numel(idx));
            if strcmp(cpMode, 'sym')
                x = [x; ofdm_mod(Xtf, nfft, cpLen(idx))]; %#ok<AGROW>
            else
                body = ofdm_mod(Xtf, nfft, zeros(numel(idx), 1));
                L = sum(cpLen(idx));
                x = [x; body(end-L+1:end); body]; %#ok<AGROW>
            end
        end
end
end

function x = ofdm_mod(Xtf, nfft, cpLen)
% Subcarriers -M/2..M/2-1 about DC (NR has no DC null), IFFT, prepend CP.
[M, L] = size(Xtf);
bins = mod((-M/2:M/2-1).', nfft) + 1;
G = zeros(nfft, L);
G(bins, :) = Xtf;
s = ifft(G) * sqrt(nfft);
x = zeros(sum(cpLen) + L*nfft, 1);
p = 0;
for l = 1:L
    n = cpLen(l) + nfft;
    x(p+(1:n)) = [s(end-cpLen(l)+1:end, l); s(:, l)];
    p = p + n;
end
end

function v = getenv_def(name, def)
v = getenv(name);
if isempty(v), v = def; end
end
