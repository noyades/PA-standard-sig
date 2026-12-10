function s = papr_otfs_pilot_pin(burst, info, map, seed)
%PAPR_OTFS_PILOT_PIN Is a burst's PAPR set by the embedded pilot?
%   S = PAPR_OTFS_PILOT_PIN(BURST, INFO, MAP, SEED) takes a burst at the
%   generation rate (INFO.fs; frames as in MAP from sample 1, no padding),
%   made from SEED with PAPR_OTFS_FRAMES, and returns:
%     S.pilotPinned      true when the burst's peak sample lies in a pilot
%                        pulse: where the pilot-only waveform is within 3 dB
%                        of its own maximum.
%     S.pilotOnlyPeakDb  peak power of the pilot-only waveform over the mean
%                        power of the unfiltered burst rebuilt from SEED: the
%                        PAPR the pilot alone sets. BURST's scale does not
%                        enter, so a file normalized to peak 1 gives the same
%                        value as the generator's loop.
%   With no pilot, false and NaN.
%
%   It is the OTFS counterpart of the WiFi preamble test (the fraction of
%   bursts whose maximum lands in the preamble; WARN_IF_PREAMBLE_PINNED).
%   The pilot adds linearly to the data, so its waveform is the burst with
%   the pilot minus the same burst with the pilot energy set to zero; the
%   guard stays zeroed in both. It is the same in every frame and does not
%   depend on SEED; SEED only cancels the data. The pilot-only waveform is
%   taken before the transmit filter and shaping, which change the frame
%   bodies by far less than 3 dB, so the pulse mask is unaffected.
%
%   See also PAPR_OTFS_FRAMES, PAPR_OTFS_GRID, WARN_IF_PREAMBLE_PINNED.

s = struct('pilotPinned', false, 'pilotOnlyPeakDb', NaN);
if info.pilotShare <= 0
    return;
end
nFrames = numel(map.start);
info0 = info;
info0.pilotEnergy = 0;
tx = papr_otfs_frames(info, nFrames, 0, seed);
p2 = abs(tx - papr_otfs_frames(info0, nFrames, 0, seed)).^2;
[~, ipk] = max(abs(burst(1:map.total)));
s.pilotPinned = p2(ipk) >= 0.5 * max(p2);
% Against the unfiltered burst rebuilt here, not BURST: the file is scaled
% to peak 1, so only a ratio within one waveform is scale-free.
s.pilotOnlyPeakDb = 10*log10(max(p2) / mean(abs(tx).^2));
end
