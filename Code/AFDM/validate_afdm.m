function T = validate_afdm(sigPath)
%VALIDATE_AFDM Run VALIDATE_AFDM_FILE on every AFDM file in a folder.
%   T = VALIDATE_AFDM() validates every .bin in Signals/Speculative/AFDM;
%   VALIDATE_AFDM(SIGPATH) another folder. One row per file is written to
%   validate_afdm.csv in that folder and returned as a table. A file whose
%   validation errors is recorded as a failure, not skipped.
%
%   See also VALIDATE_AFDM_FILE, RUN_AFDM_ALL.

scriptDir = fileparts(mfilename('fullpath'));
addpath(scriptDir);
if nargin < 1 || isempty(sigPath)
    sigPath = fullfile(fileparts(fileparts(scriptDir)), 'Signals', 'Speculative', 'AFDM');
end
d = dir(fullfile(sigPath, 'afdm_*.bin'));
rows = cell(numel(d), 1);
for k = 1:numel(d)
    try
        r = validate_afdm_file(fullfile(d(k).folder, d(k).name));
    catch err
        r = struct('file', d(k).name, 'pass', false, 'failures', ['error: ' err.message]);
    end
    rows{k} = r;
    fprintf('[%d/%d] %s  %s %s\n', k, numel(d), ternary(r.pass, 'PASS', 'FAIL'), d(k).name, r.failures);
end
% Union of fields, so an errored row still fits the table.
names = {};
for k = 1:numel(rows)
    names = union(names, fieldnames(rows{k}), 'stable');
end
for k = 1:numel(rows)
    for f = setdiff(names, fieldnames(rows{k}))'
        rows{k}.(f{1}) = NaN;
    end
    rows{k} = orderfields(rows{k}, names);
end
T = struct2table([rows{:}]', 'AsArray', true);
writetable(T, fullfile(sigPath, 'validate_afdm.csv'));
fprintf('%d of %d files pass; results in %s\n', sum(T.pass), height(T), fullfile(sigPath, 'validate_afdm.csv'));
end

function s = ternary(c, a, b)
if c, s = a; else, s = b; end
end
