function T = validate_5g(varargin)
%VALIDATE_5G Spot-check published 5G NR waveform files with VALIDATE_5G_FILE.
%   T = VALIDATE_5G() picks a stratified sample of the files under
%   Signals/Multi Carrier/5G NR -- for every link direction and waveform
%   (downlink, CP-OFDM uplink, DFT-s-OFDM uplink) and every bandwidth/SCS
%   combination, the lowest and the highest MCS, alternating 4 and 8 MB --
%   validates each one, prints a summary and writes Validation/5g_validation.csv.
%
%   T = VALIDATE_5G('All', true) validates every file instead.
%   T = VALIDATE_5G('Files', {...}) validates the named .bin files (names or
%   full paths).
%
%   Run from anywhere:
%     matlab -batch "addpath('Code/5G'); validate_5g"
%
%   See also VALIDATE_5G_FILE.

p = inputParser;
p.addParameter('All', false);
p.addParameter('Files', {});
p.addParameter('Out', '');
p.parse(varargin{:});
opt = p.Results;

scriptDir = fileparts(mfilename('fullpath'));
addpath(scriptDir, fullfile(fileparts(scriptDir), 'WiFi'));
repoRoot = fileparts(fileparts(scriptDir));
sigRoot = fullfile(repoRoot, 'Signals', 'Multi Carrier', '5G NR');

d = [dir(fullfile(sigRoot, 'Downlink', '*.bin')); dir(fullfile(sigRoot, 'Uplink', '*.bin'))];
paths = arrayfun(@(e) fullfile(e.folder, e.name), d, 'UniformOutput', false);
names = {d.name}.';

if ~isempty(opt.Files)
    want = cellfun(@(f) regexprep(f, '^.*[\\/]', ''), cellstr(opt.Files), 'UniformOutput', false);
    pick = find(ismember(names, want));
elseif opt.All
    pick = (1:numel(names)).';
else
    pick = stratified_sample(names);
end

fprintf('Validating %d of %d 5G NR files.\n', numel(pick), numel(names));
rows = cell(numel(pick), 1);
for i = 1:numel(pick)
    k = pick(i);
    t0 = tic;
    try
        r = validate_5g_file(paths{k});
    catch err
        r = struct('file', names{k}, 'pass', false, ...
            'failures', ['error: ' err.identifier ' ' err.message]);
    end
    rows{i} = r;
    if r.pass
        verdict = 'PASS';
    else
        verdict = ['FAIL ' r.failures];
    end
    if isfield(r, 'evmGridDb')
        fprintf('[%3d/%3d] %-62s %s  gridEVM %.1f dB, %d/%d TB, %.0f s\n', i, numel(pick), ...
            names{k}, verdict, r.evmGridDb, r.crcPass, r.numTB, toc(t0));
    else
        fprintf('[%3d/%3d] %-62s %s\n', i, numel(pick), names{k}, verdict);
    end
end

T = rows_to_table(rows);
outPath = opt.Out;
if isempty(outPath)
    outDir = fullfile(repoRoot, 'Validation');
    if ~exist(outDir, 'dir')
        mkdir(outDir);
    end
    outPath = fullfile(outDir, '5g_validation.csv');
end
writetable(T, outPath);

nPass = sum(T.pass);
fprintf('\n%d of %d passed. Report: %s\n', nPass, height(T), outPath);
if nPass < height(T)
    disp(T(~T.pass, {'file', 'failures'}));
end
end

function pick = stratified_sample(names)
% One group per direction/waveform and bandwidth/SCS; lowest and highest MCS
% in each; 4 MB for one and 8 MB for the other, swapping between groups so
% both sizes are covered at both MCS extremes.
tok = regexp(names, '^5g_(dl|ul_cpofdm|ul_dftsofdm)_mcs=(\d+)_bw=(\d+)_scs=(\d+)_.*_(\d+)MB\.bin$', ...
    'tokens', 'once');
ok = ~cellfun(@isempty, tok);
tok = vertcat(tok{ok});
idx = find(ok);
group = strcat(tok(:,1), '_', tok(:,3), '_', tok(:,4));
mcs = str2double(tok(:,2));
mb = str2double(tok(:,5));
[groups, ~, g] = unique(group, 'stable');
pick = [];
for ig = 1:numel(groups)
    in = find(g == ig);
    sizes = circshift([4 8], ig);
    ends = [min(mcs(in)), max(mcs(in))];
    for e = 1:2
        c = in(mcs(in) == ends(e));
        hit = c(mb(c) == sizes(e));
        if isempty(hit)
            hit = c(1);      % that size was not produced; take the other
        end
        pick(end+1, 1) = idx(hit(1)); %#ok<AGROW>
    end
end
pick = unique(pick, 'stable');
end

function T = rows_to_table(rows)
% Error rows carry fewer fields; pad them so every row has the same columns.
allFields = {};
for i = 1:numel(rows)
    allFields = union(allFields, fieldnames(rows{i}), 'stable');
end
for i = 1:numel(rows)
    for f = setdiff(allFields, fieldnames(rows{i})).'
        rows{i}.(f{1}) = NaN;
    end
    rows{i} = orderfields(rows{i}, allFields);
end
T = struct2table([rows{:}].', 'AsArray', true);
end
