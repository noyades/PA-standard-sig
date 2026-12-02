function y = papr_loop_filter(x, fs, passHz, stopHz)
%PAPR_LOOP_FILTER Band-limit a waveform that is played back as a loop.
%   Y = PAPR_LOOP_FILTER(X, FS, PASSHZ, STOPHZ) low-pass filters every
%   column of X (sampled at FS) with a raised-cosine frequency mask that is
%   flat out to PASSHZ and zero from STOPHZ on, both measured from the
%   carrier.
%
%   The OFDM generators only window the symbol edges, so their sidelobes
%   run straight into the adjacent channel: a 20 MHz VHT file measured
%   about -35 dBc ACLR before this step, which hides the PA's own
%   regrowth. Sharp spectral masks give long impulse responses, and a
%   linear-convolution filter would then leave a transient at the end of
%   the file and a step where the instrument jumps from the last sample
%   back to the first. Applying the mask in the DFT domain instead filters
%   X as one period of a periodic signal: the output is band-limited
%   across the wrap as well, so the file plays end to end without a glitch.
%   Pass the complete loop, padding included, for that to hold.
%
%   See also PAPR_LOOP_MASK, PAPR_CP_SHAPE, PAPR_WLAN_EDGE_HZ.

% PAPR_LOOP_MASK checks the edges.
y = ifft(fft(x) .* papr_loop_mask(size(x, 1), fs, passHz, stopHz));
end
