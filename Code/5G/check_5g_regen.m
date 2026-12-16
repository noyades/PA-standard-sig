function T = check_5g_regen(binPaths, outCsv)
%CHECK_5G_REGEN Regenerate published 5G NR files from their sidecar seeds.
%   T = CHECK_5G_REGEN(BINPATHS, OUTCSV) runs PAPR_5G_REGENERATE on the
%   sidecar beside each .bin in the cell array BINPATHS and compares the
%   result with the file: byte-identical or not, SHA-256 of both, how many
%   float32 values differ and by how much (in units of 2^-24, one ulp at
%   full scale), the PAPR difference from the sidecar, and the time taken.
%   Writes T to OUTCSV when given.
%
%   See also PAPR_5G_REGENERATE.

scriptDir = fileparts(mfilename('fullpath'));
addpath(scriptDir, fullfile(fileparts(scriptDir), 'WiFi'));

rows = cell(numel(binPaths), 1);
for k = 1:numel(binPaths)
    p = binPaths{k};
    [folder, base] = fileparts(p);
    r = struct('file', [base '.bin'], 'identical', false, 'nDiff', NaN, ...
        'maxDiffUlp', NaN, 'paprDiffDb', NaN, 'configOK', false, ...
        'shaFile', '', 'shaRegen', '', 'seconds', NaN, 'error', '');
    fid = fopen(p, 'r', 'ieee-le');
    fileData = fread(fid, inf, 'single=>single');
    fclose(fid);
    r.shaFile = sha256(typecast(fileData, 'uint8'));
    t0 = tic;
    try
        [data, info] = papr_5g_regenerate(fullfile(folder, [base '.json']));
        r.seconds = toc(t0);
        r.shaRegen = sha256(typecast(data, 'uint8'));
        r.identical = strcmp(r.shaFile, r.shaRegen);
        r.configOK = info.configOK;
        r.paprDiffDb = info.paprDiffDb;
        if numel(data) == numel(fileData)
            d = abs(double(data) - double(fileData));
            r.nDiff = nnz(d);
            r.maxDiffUlp = max(d) * 2^24;
        end
    catch err
        r.seconds = toc(t0);
        r.error = err.message;
    end
    fprintf('%-70s identical=%d nDiff=%g maxUlp=%g dPAPR=%.2g dB %.0f s %s\n', r.file, ...
        r.identical, r.nDiff, r.maxDiffUlp, r.paprDiffDb, r.seconds, r.error);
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
