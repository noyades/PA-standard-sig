function data = papr_5g_export(prep, loop)
%PAPR_5G_EXPORT A shaped loop at the export rate, as the bytes the file holds.
%   DATA = PAPR_5G_EXPORT(PREP, LOOP) resamples LOOP (from
%   PAPR_5G_CANDIDATE) to the export rate, normalises its peak to 1.0 and
%   returns the interleaved float32 I,Q column that pa_5G_dl.m /
%   pa_5G_ul.m write with fwrite(..., 'single').
%
%   See also PAPR_5G_SETUP, PAPR_5G_CANDIDATE.

loop = papr_loop_resample(loop, prep.ex.samples);
loop = loop / max(abs(loop(:)));
data = zeros(2*size(loop, 1), 1, 'single');
data(1:2:end) = real(loop(:, 1));
data(2:2:end) = imag(loop(:, 1));
end
