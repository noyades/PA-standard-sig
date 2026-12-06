function T = validate_wifi(varargin)
%VALIDATE_WIFI Spot-check published 802.11 waveform files with VALIDATE_WIFI_FILE.
%   T = VALIDATE_WIFI() picks a stratified sample of the files under
%   Signals/Multi Carrier/WiFi -- for every standard (WiFi 4 to 7) and
%   bandwidth, the lowest and the highest MCS, alternating 4 and 8 MB --
%   validates each one, prints a summary and writes Validation/wifi_validation.csv.
%
%   T = VALIDATE_WIFI('All', true) validates every file instead.
%   T = VALIDATE_WIFI('Files', {...}) validates the named .bin files.
%   T = VALIDATE_WIFI(..., 'Sidecars', true) also writes a .json next to each
%   file that passes, with its packet layout and data-field PAPR, in the
%   form the 5G NR generators write theirs (see WRITE_SIDECAR below).
%
%   Run from anywhere:
%     matlab -batch "addpath('Code/WiFi'); validate_wifi"
%
%   See also VALIDATE_WIFI_FILE, VALIDATE_5G.

p = inputParser;
p.addParameter('All', false);
p.addParameter('Files', {});
p.addParameter('Out', '');
p.addParameter('Sidecars', false);
p.parse(varargin{:});
opt = p.Results;

scriptDir = fileparts(mfilename('fullpath'));
addpath(scriptDir);
repoRoot = fileparts(fileparts(scriptDir));
sigRoot = fullfile(repoRoot, 'Signals', 'Multi Carrier', 'WiFi');

d = dir(fullfile(sigRoot, '**', 'wifi*.bin'));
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

fprintf('Validating %d of %d WiFi files.\n', numel(pick), numel(names));
rows = cell(numel(pick), 1);
for i = 1:numel(pick)
    k = pick(i);
    t0 = tic;
    try
        r = validate_wifi_file(paths{k});
    catch err
        r = struct('file', names{k}, 'pass', false, ...
            'failures', ['error: ' err.identifier ' ' err.message]);
    end
    rows{i} = r;
    if r.pass && opt.Sidecars
        write_sidecar(paths{k}, r);
    end
    if r.pass
        verdict = 'PASS';
    else
        verdict = ['FAIL ' r.failures];
    end
    if isfield(r, 'preambleEvmDb')
        fprintf('[%2d/%2d] %-40s %s  preamble %.1f dB, data %.1f dB (floor %.1f), %.0f s\n', ...
            i, numel(pick), names{k}, verdict, r.preambleEvmDb, r.dataEvmDb, ...
            r.selfTestDataEvmDb, toc(t0));
    else
        fprintf('[%2d/%2d] %-40s %s\n', i, numel(pick), names{k}, verdict);
    end
end

T = rows_to_table(rows);
outPath = opt.Out;
if isempty(outPath)
    outDir = fullfile(repoRoot, 'Validation');
    if ~exist(outDir, 'dir')
        mkdir(outDir);
    end
    outPath = fullfile(outDir, 'wifi_validation.csv');
end
writetable(T, outPath);

nPass = sum(T.pass);
fprintf('\n%d of %d passed. Report: %s\n', nPass, height(T), outPath);
if nPass < height(T)
    disp(T(~T.pass, {'file', 'failures'}));
end
end

function write_sidecar(binPath, r)
%WRITE_SIDECAR Metadata .json next to a validated WiFi .bin.
%   Everything in it was measured from the file or recovered from its signal
%   fields by VALIDATE_WIFI_FILE. paprDb is the data-field PAPR at the 4x
%   generation rate, the quantity matched to targetMeanDb, under the same
%   key and definition as the 5G NR sidecars. The full-file PAPR a PA sees
%   is higher where the preamble sets the peak (EHT) and is reported by the
%   signal browser (build_manifest.py), not here.
tok = regexp(binPath, 'wifi\d_mcs=\d+_bw=\d+_osf=([\d.]+)_\d+MB\.bin$', 'tokens', 'once');
osf = str2double(tok{1});
names = struct('wifi4', 'WiFi 4 (802.11n)', 'wifi5', 'WiFi 5 (802.11ac)', ...
    'wifi6', 'WiFi 6 (802.11ax)', 'wifi7', 'WiFi 7 (802.11be)');
s = struct( ...
    'standard', names.(r.standard), ...
    'format', r.detectedFormat, ...
    'mcs', r.mcs, ...
    'bandwidthMHz', r.bw, ...
    'oversampling', osf, ...
    'sampleRateHz', r.bw * 1e6 * osf, ...
    'generationOversampling', 4, ...
    'numPackets', r.numPackets, ...
    'dataSymbols', r.dataSymbols, ...
    'packetUs', r.packetUs, ...
    'idleUs', 16, ...
    'measureMode', 'data', ...
    'paprDb', r.dataPaprDb, ...
    'targetMeanDb', r.targetMeanDb, ...
    'targetStdDb', r.targetStdDb, ...
    'sampleFormat', 'float32 interleaved I,Q, peak 1.0', ...
    'source', 'validate_wifi_file');
fid = fopen(regexprep(binPath, '\.bin$', '.json'), 'w');
fwrite(fid, jsonencode(s, 'PrettyPrint', true));
fclose(fid);
end

function pick = stratified_sample(names)
tok = regexp(names, '^(wifi\d)_mcs=(\d+)_bw=(\d+)_osf=[\d.]+_(\d+)MB\.bin$', 'tokens', 'once');
ok = ~cellfun(@isempty, tok);
tok = vertcat(tok{ok});
idx = find(ok);
group = strcat(tok(:,1), '_', tok(:,3));
mcs = str2double(tok(:,2));
mb = str2double(tok(:,4));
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
            hit = c(1);
        end
        pick(end+1, 1) = idx(hit(1)); %#ok<AGROW>
    end
end
pick = unique(pick, 'stable');
end

function T = rows_to_table(rows)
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
