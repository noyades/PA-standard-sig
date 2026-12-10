function [targetDb, stdDb, n, meanDb] = papr_otfs_target(N, modulation, pilotShare, bw, scs)
%PAPR_OTFS_TARGET Look up the measured PAPR target for one OTFS combination.
%   [TARGETDB, STDDB, NTRIALS, MEANDB] = PAPR_OTFS_TARGET(N, MODULATION,
%   PILOTSHARE, BW, SCS) reads papr_otfs_targets.csv, written by GEN_PAPR_OTFS_TARGETS
%   with the definition the generator matches against ('full' mode: OTFS has
%   no preamble or control field, so the whole burst is data). TARGETDB is
%   the median of the measured bursts, which the generator matches; see
%   GEN_PAPR_OTFS_TARGETS for why it is not the mean.
%
%   See also GEN_PAPR_OTFS_TARGETS, PAPR_5G_TARGET.

csvPath = fullfile(fileparts(mfilename('fullpath')), 'papr_otfs_targets.csv');
if ~isfile(csvPath)
    error('papr_otfs_target:MissingTable', ...
        ['%s not found. Generate it with:\n' ...
         '    matlab -batch "run(''gen_papr_otfs_targets.m'')"'], csvPath);
end
T = readtable(csvPath, 'TextType', 'char');
hit = T.n == N & strcmpi(T.modulation, modulation) & abs(T.pilot_share - pilotShare) < 1e-9 & ...
      T.bw == bw & T.scs == scs;
if ~any(hit)
    error('papr_otfs_target:NoEntry', ...
        'No OTFS entry for N=%d %s pilot %g%% at %d MHz / %d kHz. Add it to the sweep in gen_papr_otfs_targets.', ...
        N, modulation, 100*pilotShare, bw, scs);
end
hit = find(hit, 1);
targetDb = T.median_db(hit);
meanDb = T.mean_db(hit);
stdDb  = T.std_db(hit);
n      = T.trials(hit);
end
