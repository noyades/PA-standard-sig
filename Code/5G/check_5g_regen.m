function T = check_5g_regen(binPaths, outCsv)
%CHECK_5G_REGEN Regenerate published 5G NR and WiFi files from their sidecar seeds.
%   T = CHECK_5G_REGEN(BINPATHS, OUTCSV) runs PAPR_5G_REGENERATE (or
%   PAPR_WIFI_REGENERATE, for a WiFi sidecar: one with a "phy" field) on the
%   sidecar beside each .bin in the cell array BINPATHS and compares the
%   result with the file: byte-identical or not, SHA-256 of both, how many
%   float32 values differ and by how much (in units of 2^-24, one ulp at
%   full scale), the PAPR difference from the sidecar, and the time taken.
%   Writes T to OUTCSV when given.
%
%   WITHINTOL is the pass criterion across machines: every value within
%   2^-24 of full scale and the PAPR within 1e-6 dB. The same MATLAB release
%   on another operating system or CPU can round differently in the last
%   bit of the double-precision FFTs, which flips some float32 values by
%   one step (2026-12-16: Windows vs Ubuntu 24.04 runners, R2026a, at most
%   2^-28 of full scale). IDENTICAL is the criterion on one reference machine.
%
%   See also PAPR_5G_REGENERATE, PAPR_WIFI_REGENERATE.

scriptDir = fileparts(mfilename('fullpath'));
addpath(scriptDir, fullfile(fileparts(scriptDir), 'WiFi'));

rows = cell(numel(binPaths), 1);
for k = 1:numel(binPaths)
    p = binPaths{k};
    [folder, base] = fileparts(p);
    r = struct('file', [base '.bin'], 'identical', false, 'nDiff', NaN, ...
        'maxDiffUlp', NaN, 'paprDiffDb', NaN, 'withinTol', false, 'configOK', false, ...
        'shaFile', '', 'shaRegen', '', 'seconds', NaN, 'error', '');
    fid = fopen(p, 'r', 'ieee-le');
    fileData = fread(fid, inf, 'single=>single');
    fclose(fid);
    r.shaFile = sha256(typecast(fileData, 'uint8'));
    t0 = tic;
    try
        sidePath = fullfile(folder, [base '.json']);
        if isfield(jsondecode(fileread(sidePath)), 'phy')
            [data, info] = papr_wifi_regenerate(sidePath);
        else
            [data, info] = papr_5g_regenerate(sidePath);
        end
        r.seconds = toc(t0);
        r.shaRegen = sha256(typecast(data, 'uint8'));
        r.identical = strcmp(r.shaFile, r.shaRegen);
        r.configOK = info.configOK;
        r.paprDiffDb = info.paprDiffDb;
        if numel(data) == numel(fileData)
            d = abs(double(data) - double(fileData));
            r.nDiff = nnz(d);
            r.maxDiffUlp = max(d) * 2^24;
            r.withinTol = r.maxDiffUlp <= 1 && abs(r.paprDiffDb) <= 1e-6;
        end
    catch err
        r.seconds = toc(t0);
        r.error = err.message;
    end
    fprintf('%-70s identical=%d withinTol=%d nDiff=%g maxUlp=%g dPAPR=%.2g dB %.0f s %s\n', r.file, ...
        r.identical, r.withinTol, r.nDiff, r.maxDiffUlp, r.paprDiffDb, r.seconds, r.error);
    rows{k} = r;
end
T = struct2table([rows{:}].', 'AsArray', true);
if nargin > 1 && ~isempty(outCsv)
    writetable(T, outCsv);
end
end

function h = sha256(bytes)
md = java.security.MessageDigest.getInstance('SHA-256');
md.update(typecast(bytes(:), 'int8'));
h = lower(reshape(dec2hex(typecast(md.digest(), 'uint8'), 2).', 1, []));
end
