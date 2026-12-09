function T = validate_otfs(sigPath)
%VALIDATE_OTFS Run VALIDATE_OTFS_FILE on every OTFS file in a folder.
%   T = VALIDATE_OTFS() validates every .bin in Signals/Speculative/OTFS;
%   VALIDATE_OTFS(SIGPATH) another folder. One row per file is written to
%   validate_otfs.csv in that folder and returned as a table. A file whose
%   validation errors is recorded as a failure, not skipped.
%
%   See also VALIDATE_OTFS_FILE, RUN_OTFS_ALL.

scriptDir = fileparts(mfilename('fullpath'));
addpath(scriptDir);
if nargin < 1 || isempty(sigPath)
    sigPath = fullfile(fileparts(fileparts(scriptDir)), 'Signals', 'Speculative', 'OTFS');
end
d = dir(fullfile(sigPath, 'otfs_*.bin'));
rows = cell(numel(d), 1);
for k = 1:numel(d)
    try
        r = validate_otfs_file(fullfile(d(k).folder, d(k).name));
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
writetable(T, fullfile(sigPath, 'validate_otfs.csv'));
fprintf('%d of %d files pass; results in %s\n', sum(T.pass), height(T), fullfile(sigPath, 'validate_otfs.csv'));
end

function s = ternary(c, a, b)
if c, s = a; else, s = b; end
end
