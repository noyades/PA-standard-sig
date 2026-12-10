function s = papr_afdm_pilot_pin(burst, info, map, seed)
%PAPR_AFDM_PILOT_PIN Is a burst's PAPR set by the embedded pilot?
%   S = PAPR_AFDM_PILOT_PIN(BURST, INFO, MAP, SEED) takes a burst at the
%   generation rate (INFO.fs; symbols as in MAP from sample 1, no padding),
%   made from SEED with PAPR_AFDM_SYMBOLS, and returns:
%     S.pilotPinned      true when, at the burst's peak sample, the
%                        pilot-only waveform carries at least half the
%                        burst's power there.
%     S.pilotOnlyPeakDb  peak power of the pilot-only waveform over the mean
%                        power of the unfiltered burst rebuilt from SEED.
%                        BURST's scale does not enter.
%   With no pilot, false and NaN.
%
%   The pilot adds linearly to the data, so its waveform is the burst with
%   the pilot minus the same burst with the pilot energy set to zero.
%
%   The test differs from PAPR_OTFS_PILOT_PIN, which asks whether the peak
%   lies where the pilot-only waveform is within 3 dB of its own maximum. An
%   OTFS pilot is a pulse, so that locates it. An AFDM pilot is a chirp of
%   nearly constant envelope in time: it is within 3 dB of its maximum
%   almost everywhere, and that test would call every pilot file pinned.
%   Asking whether the pilot carries the peak's power answers the question
%   both tests are for: whether the pilot, rather than the data, sets the
%   PAPR.
%
%   See also PAPR_AFDM_SYMBOLS, PAPR_OTFS_PILOT_PIN.

s = struct('pilotPinned', false, 'pilotOnlyPeakDb', NaN);
if info.pilotShare <= 0
    return;
end
nSym = numel(map.start);
info0 = info;
info0.pilotEnergy = 0;
tx = papr_afdm_symbols(info, nSym, 0, seed);
p2 = abs(tx - papr_afdm_symbols(info0, nSym, 0, seed)).^2;
[~, ipk] = max(abs(burst(1:map.total)));
s.pilotPinned = p2(ipk) >= 0.5 * abs(tx(ipk))^2;
s.pilotOnlyPeakDb = 10*log10(max(p2) / mean(abs(tx).^2));
end
