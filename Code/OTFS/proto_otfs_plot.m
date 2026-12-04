%% proto_otfs_plot - figures and CCDF CSV from proto_otfs_papr.mat
%  Kept apart from proto_otfs_papr because exportgraphics hung in -batch on
%  this machine after the data were written. Uses print instead, and writes
%  the CCDFs to CSV first so they survive a graphics failure.
%  Run:  matlab -batch "run('Code/OTFS/proto_otfs_plot.m')"

here = fileparts(mfilename('fullpath'));
outDir = fullfile(here, 'proto_results');
S = load(fullfile(outDir, 'proto_otfs_papr.mat'));

C = array2table(S.ccdf.', 'VariableNames', S.cfgs(:,1).');      % labels as-is; makeValidName merges +/-6 dB
C = [table(S.ccdfEdges.', 'VariableNames', {'level_db'}) C];
writetable(C, fullfile(outDir, 'proto_otfs_ccdf.csv'));
fprintf('CCDF CSV written.\n');
if strcmp(getenv('OTFS_PROTO_CSV_ONLY'), '1')
    return;      % MATLAB figures hang in -batch here; proto_otfs_ccdf_html.py plots the CSV
end

pick = @(s) find(strcmp(S.cfgs(:,1), s));
for m = {'QPSK', '64QAM'}
    m = m{1}; %#ok<FXSET>
    labs = {sprintf('CP-OFDM %s', m), sprintf('DFT-s-OFDM %s', m), ...
        sprintf('OTFS N=4 frame-CP %s pilot off', m), sprintf('OTFS N=8 frame-CP %s pilot off', m), ...
        sprintf('OTFS N=16 frame-CP %s pilot off', m), sprintf('OTFS N=32 frame-CP %s pilot off', m), ...
        sprintf('OTFS N=16 frame-CP %s pilot -6 dB', m), sprintf('OTFS N=16 frame-CP %s pilot +0 dB', m)};
    f = figure('Visible', 'off', 'Position', [100 100 900 560]);
    hold on;
    for i = 1:numel(labs)
        plot(S.ccdfEdges, S.ccdf(pick(labs{i}),:), 'LineWidth', 1.4);
    end
    set(gca, 'YScale', 'log'); ylim([1e-6 1]); xlim([4 20]); grid on;
    xlabel('Instantaneous power / mean (dB)'); ylabel('CCDF');
    title(sprintf('20 MHz / 15 kHz, %s, 4x gen rate, 5G TX mask (%d x 8 ms)', m, S.nTrials));
    legend(labs, 'Location', 'southwest', 'Interpreter', 'none');
    print(f, fullfile(outDir, sprintf('proto_otfs_ccdf_%s.png', m)), '-dpng', '-r150');
    close(f);
    fprintf('%s figure written.\n', m);
end
