function data = papr_wifi_export(prep, loop)
%PAPR_WIFI_EXPORT The file's contents from a shaped loop at the generation rate.
%   DATA = PAPR_WIFI_EXPORT(PREP, LOOP) resamples LOOP to the export rate
%   (exact: the loop is band-limited and periodic, so nothing is added at
%   the wrap), scales its peak to 1.0 so an import that takes +/-1 as full
%   scale cannot clip it, and interleaves it as the float32 I,Q column the
%   generators write with fwrite(..., 'single').
%
%   See also PAPR_WIFI_SETUP, PAPR_WIFI_CANDIDATE, PAPR_LOOP_RESAMPLE.

loop = papr_loop_resample(loop, prep.ex.samples);
loop = loop / max(abs(loop(:)));
data = zeros(2*size(loop, 1), 1, 'single');
data(1:2:end) = real(loop(:, 1));
data(2:2:end) = imag(loop(:, 1));
end
