function [targetDb, stdDb, n, meanDb] = papr_afdm_target(modulation, pilotShare, bw, scs)
%PAPR_AFDM_TARGET Look up the measured PAPR target for one AFDM combination.
%   [TARGETDB, STDDB, NTRIALS, MEANDB] = PAPR_AFDM_TARGET(MODULATION,
%   PILOTSHARE, BW, SCS) reads papr_afdm_targets.csv, written by
%   GEN_PAPR_AFDM_TARGETS with the definition the generator matches against
%   ('full' mode: AFDM has no preamble or control field). TARGETDB is the
%   median of the measured bursts, which the generator matches, as for OTFS.
%
%   See also GEN_PAPR_AFDM_TARGETS, PAPR_OTFS_TARGET.

csvPath = fullfile(fileparts(mfilename('fullpath')), 'papr_afdm_targets.csv');
if ~isfile(csvPath)
    error('papr_afdm_target:MissingTable', ...
        ['%s not found. Generate it with:\n' ...
         '    matlab -batch "run(''gen_papr_afdm_targets.m'')"'], csvPath);
end
T = readtable(csvPath, 'TextType', 'char');
hit = strcmpi(T.modulation, modulation) & abs(T.pilot_share - pilotShare) < 1e-9 & ...
      T.bw == bw & T.scs == scs;
if ~any(hit)
    error('papr_afdm_target:NoEntry', ...
        'No AFDM entry for %s pilot %g%% at %d MHz / %d kHz. Add it to the sweep in gen_papr_afdm_targets.', ...
        modulation, 100*pilotShare, bw, scs);
end
hit = find(hit, 1);
targetDb = T.median_db(hit);
meanDb = T.mean_db(hit);
stdDb  = T.std_db(hit);
n      = T.trials(hit);
end
