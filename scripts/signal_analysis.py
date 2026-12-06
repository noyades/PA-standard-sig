# scripts/signal_analysis.py
"""Waveform reading and PAPR measurement for the PA Standard Signal Library.

This is the library's definition of PAPR, in one place, so that the manifest
builder, the contribution ingest and the browser-side preview in
docs/contribute.js all report the same number for the same file. Two estimators
disagreeing by a few tenths of a dB would quietly make user signals
non-comparable with catalog ones, which is the one thing the library exists to
prevent.

The definitions:

    PAPR              10*log10(peak power / mean power), over the samples that
                      actually carry signal
    mean packet PAPR  the mean of that same ratio computed within each packet
                      separately, for a waveform that has packet structure

Both skip the inter-packet idle time and any trailing pad. This matters more
than it sounds: a multi-carrier file written by the generators in Code/WiFi is
a run of packets separated by a 16 us idle gap and then zero-padded out to an
exact power-of-two memory size, so roughly 6% of a 4 MB WiFi 4 file is exact
zeros. Averaging those zeros into the mean power drags the denominator down and
inflates PAPR -- for wifi4_mcs=1_bw=20 it reported 11.45 dB against the
11.17-11.20 dB that Code/WiFi/papr_targets.csv publishes for the same
configuration from MATLAB. Excluding them reproduces the MATLAB figure to
within 0.02 dB. Code/WiFi/papr_burst_db.m has always excluded them; this is the
Python side catching up.

Idle is found rather than assumed, since the packet layout is not derivable
from a bare I/Q file: a run of at least IDLE_RUN_SAMPLES consecutive quiet
samples is idle, and everything else is signal. A sample is quiet when its
power is at least QUIET_DB below the file's peak power. A run threshold rather
than a per-sample test means one incidental near-null inside a packet cannot
split it.

Quiet, rather than exactly zero, because the library's transmit shaping
band-limits each file as one period of a periodic signal, idle and pad
included. The gaps and pad then hold residue 80-139 dB below the burst instead
of exact zeros, and a zero test found no idle at all in any shaped file: it
averaged the pad into the mean and read 0.2-0.3 dB high. QUIET_DB was chosen by
sweeping every multi-carrier file in the library (December 2026). At 60 dB a
5G NR downlink burst holds a 34-sample quiet stretch that would be cut out as
idle; at 70 dB the longest quiet run inside any 5G burst is 18 samples, every
WiFi gap is found whole, and every 5G pad is found to within its raised-cosine
fade-out; at 80-90 dB the pad residue starts to break the pads into fragments.
PAPR moves by at most 0.007 dB anywhere between 60 and 80 dB. Exact zeros are
quiet too, so unshaped files and zero-padded contributions are measured as
before.

One caveat is worth stating plainly. These figures cover the whole packet,
preamble included, because field boundaries are not recoverable from a bare I/Q
file without the standard's numerology. The MATLAB study measures the data
field alone by default, so the two answer slightly different questions. In
practice they agree to within about 0.05 dB, because the data field almost
always carries the peak -- but not always: in
wifi7_mcs=3_bw=80_osf=4_4MB.bin the largest sample sits 36.8 us in, inside the
EHT preamble, giving 14.90 dB here against the 11.90 dB the data-field study
publishes. Dropping that preamble brings this estimator to 11.86 dB. The
full-packet number is the honest one to publish next to a downloadable file --
a PA sees the preamble too -- but it is not interchangeable with a data-field
figure from Code/WiFi/papr_targets.csv.

docs/contribute.js implements the same rules in JavaScript so the browser
preview matches what lands here.

The signal browser leads with interpolated_papr, the same ratio on the
waveform a generator reconstructs (December 2026): the PAPR the PA sees.
papr_statistics on the stored samples is kept as the catalog's paprSampled,
the figure contribute.js reproduces. The data-field PAPR each WiFi and 5G NR
file was matched on comes from its .json sidecar, not from here.
"""

import os

import numpy as np

# A sample whose power is at least this far below the file's peak power is
# quiet. See the module docstring for how 70 dB was chosen.
QUIET_DB = 70.0

# A run of at least this many consecutive quiet samples is inter-packet
# idle or trailing pad rather than signal. The generators write a 16 us gap,
# which is 1273 samples even at the lowest rate the library ships, so this sits
# far below any real gap and far above any plausible run inside a packet.
IDLE_RUN_SAMPLES = 32

# An isolated run of signal shorter than this is a fragment, not a packet. The
# generators leave a few samples of one at the end of some bursts; counting it
# as a packet would drag the per-packet mean down by a whole dB.
MIN_PACKET_SAMPLES = 256

# A stretch of signal whose mean power is more than this far below the
# strongest packet's is residue, not a packet, and is treated as idle. The
# 5G NR uplink files made before the transmit shaping carry filter ringing in
# their pad, 30-55 dB below the burst, and 300-370 samples of it rise above the
# quiet level in one piece. Across the library every real packet sits within
# 0.1 dB of its file's strongest packet and every such fragment 27-40 dB below
# it (December 2026); 20 dB leaves room for a contributed file that steps its
# power between packets.
WEAK_PACKET_DB = 20.0

# Bytes per complex sample, by format id. The ids are the ones
# docs/contribution-schema.json offers for the sampleFormat field.
SAMPLE_FORMATS = {
    "float32-iq": (np.float32, 8),
    "float64-iq": (np.float64, 16),
    "int16-iq": (np.int16, 4),
}

TEXT_SUFFIXES = (".csv", ".txt")

# Stored samples at each end of a file treated as the loop wrap by
# interpolated_papr. 64 samples is 16 symbols of a 4x single-carrier file,
# longer than its RRC filter's ringing.
WRAP_GUARD = 64

# Fraction of a file's spectral power above 0.45 of its sample rate below
# which interpolated_papr treats it as a seamless band-limited loop. Library
# files sit about 160 dB down there; the single-carrier files cut from a
# filtered stream before December 2026 sat 36-59 dB down.
SEAMLESS_NYQUIST_FRACTION = 1e-9


class SignalReadError(Exception):
    """Raised when a file cannot be read as an I/Q waveform."""


def read_iq(file_path, sample_format=None, byte_order="little"):
    """Return interleaved I/Q samples as a 1-D float array.

    SAMPLE_FORMAT is one of the ids in SAMPLE_FORMATS, or None to detect it.
    Detection follows the historical rule: float32 unless the bytes do not
    decode to finite numbers, then float64.
    """
    if file_path.lower().endswith(TEXT_SUFFIXES) or sample_format == "csv-iq":
        raw = np.loadtxt(file_path, delimiter=",")
        if raw.ndim != 2 or raw.shape[1] < 2:
            raise SignalReadError(
                f"{file_path}: expected two columns of I,Q, found shape {raw.shape}"
            )
        return np.column_stack((raw[:, 0], raw[:, 1])).ravel()

    if sample_format is None:
        data = np.fromfile(file_path, dtype=np.float32)
        if len(data) < 2 or np.isnan(data).any():
            data = np.fromfile(file_path, dtype=np.float64)
        if len(data) < 2:
            raise SignalReadError(f"{file_path}: fewer than two samples")
        return data

    if sample_format not in SAMPLE_FORMATS:
        raise SignalReadError(f"unknown sample format {sample_format!r}")

    dtype, bytes_per_sample = SAMPLE_FORMATS[sample_format]
    dtype = np.dtype(dtype).newbyteorder("<" if byte_order == "little" else ">")
    size = os.path.getsize(file_path)
    if size % bytes_per_sample:
        raise SignalReadError(
            f"{file_path}: {size} bytes is not a whole number of "
            f"{bytes_per_sample}-byte {sample_format} samples"
        )
    data = np.fromfile(file_path, dtype=dtype).astype(np.float64)
    if sample_format == "int16-iq":
        # Scale to full-scale 1.0 so amplitudes are comparable across formats.
        # PAPR is a ratio, so it is unaffected either way.
        data = data / 32768.0
    if len(data) < 2:
        raise SignalReadError(f"{file_path}: fewer than two samples")
    return data


def power_of(iq):
    """Instantaneous power per complex sample, from an interleaved I/Q array."""
    i_samples = iq[0::2]
    q_samples = iq[1::2]
    n = min(len(i_samples), len(q_samples))
    power = i_samples[:n] ** 2 + q_samples[:n] ** 2
    # A non-finite sample cannot contribute to a peak or a mean. Zeroing it
    # lets it fall into the idle mask instead of poisoning both.
    power[~np.isfinite(power)] = 0.0
    return power


def quiet_mask(power):
    """True where a sample's power is at least QUIET_DB below the file's peak.

    An all-zero array is quiet everywhere.
    """
    if len(power) == 0:
        return np.zeros(0, dtype=bool)
    return power <= float(np.max(power)) * 10.0 ** (-QUIET_DB / 10.0)


def find_packets(power):
    """Ranges of POWER that carry signal, as a list of (start, stop) pairs.

    Idle is a run of at least IDLE_RUN_SAMPLES quiet samples (see quiet_mask);
    a signal run shorter than MIN_PACKET_SAMPLES is discarded as a fragment,
    and so is one whose mean power is more than WEAK_PACKET_DB below the
    strongest packet's. Everything else is a packet, in file order. Quiet runs
    shorter than IDLE_RUN_SAMPLES stay inside the packet around them.
    """
    if len(power) == 0:
        return []

    quiet = quiet_mask(power)
    # Boundaries between quiet and signal stretches.
    changes = np.flatnonzero(np.diff(quiet.view(np.int8)))
    bounds = np.concatenate(([0], changes + 1, [len(quiet)]))

    # Short quiet runs stay inside whatever packet they fell in, so the mask is
    # built from long quiet runs alone.
    idle = np.zeros(len(power), dtype=bool)
    for start, stop in zip(bounds[:-1], bounds[1:]):
        if quiet[start] and (stop - start) >= IDLE_RUN_SAMPLES:
            idle[start:stop] = True

    packets = []
    active_changes = np.flatnonzero(np.diff(idle.view(np.int8)))
    active_bounds = np.concatenate(([0], active_changes + 1, [len(idle)]))
    for start, stop in zip(active_bounds[:-1], active_bounds[1:]):
        if not idle[start] and (stop - start) >= MIN_PACKET_SAMPLES:
            packets.append((int(start), int(stop)))

    if packets:
        means = [float(np.mean(power[a:b])) for a, b in packets]
        floor = max(means) * 10.0 ** (-WEAK_PACKET_DB / 10.0)
        packets = [pk for pk, m in zip(packets, means) if m >= floor]
    return packets


def papr_statistics(iq):
    """PAPR of a waveform and, where it has packet structure, per packet.

    Returns a dict with paprDb, meanPacketPaprDb (None when fewer than two
    packets are present), and the packet and sample counts behind them.
    """
    power = power_of(iq)
    if len(power) < 2:
        raise SignalReadError("fewer than two usable samples")

    packets = find_packets(power)
    if packets:
        active = np.concatenate([power[a:b] for a, b in packets])
    else:
        # No packet long enough to keep: a file too short to segment. Measure
        # every sample above the quiet level.
        active = power[~quiet_mask(power)]

    if len(active) < 2:
        raise SignalReadError("no signal samples: the file appears to be all zeros")

    mean_power = float(np.mean(active))
    if mean_power <= 0 or not np.isfinite(mean_power):
        raise SignalReadError("mean power is zero or not finite")

    papr_db = 10 * np.log10(float(np.max(active)) / mean_power)

    mean_packet_papr_db = None
    if len(packets) >= 2:
        per_packet = []
        for a, b in packets:
            segment = power[a:b]
            segment_mean = float(np.mean(segment))
            if segment_mean > 0:
                per_packet.append(10 * np.log10(float(np.max(segment)) / segment_mean))
        if per_packet:
            mean_packet_papr_db = round(float(np.mean(per_packet)), 2)

    return {
        "paprDb": round(float(papr_db), 2),
        "meanPacketPaprDb": mean_packet_papr_db,
        "packets": len(packets),
        "activeSamples": int(len(active)),
        "idleSamples": int(len(power) - len(active)),
        "sampleCount": int(len(power)),
    }


def interpolated_papr(iq, factor=4):
    """Whole-file PAPR of the continuous waveform a signal generator plays.

    A generator's DAC and reconstruction filter play the band-limited waveform
    the samples describe, including peaks that fall between samples. At the
    library's 2x export rate the stored samples miss some of them and read
    0.0-0.3 dB low. This interpolates the file by FACTOR (exact DFT
    interpolation, so 2x files are measured at 8x) and takes peak over mean
    across the same packet samples papr_statistics uses: the PAPR the PA sees.

    The DFT treats the file as one period of a periodic signal, which is how a
    generator plays it: looped. The WiFi and 5G NR generators build every file
    as a seamless loop. A file whose end does not join its start (the
    single-carrier files, December 2026) rings at the wrap on the generator
    too, so the transient is part of what the PA sees and is included here.
    wrapExcessDb in the result is how far that ringing lifts the PAPR above
    both the stored samples and the interpolated waveform away from the wrap
    (the first and last WRAP_GUARD stored samples).

    Returns a dict with paprDb and wrapExcessDb.
    """
    i_samples = np.asarray(iq[0::2], dtype=np.float64)
    q_samples = np.asarray(iq[1::2], dtype=np.float64)
    n = min(len(i_samples), len(q_samples))
    x = i_samples[:n] + 1j * q_samples[:n]
    power = power_of(iq)[:n]

    packets = find_packets(power)
    mask = np.zeros(n, dtype=bool)
    if packets:
        for a, b in packets:
            mask[a:b] = True
    else:
        mask = ~quiet_mask(power)
    if mask.sum() < 2:
        raise SignalReadError("no signal samples: the file appears to be all zeros")

    spectrum = np.fft.fft(x)
    # A seamless band-limited loop has essentially nothing near Nyquist: every
    # library file occupies at most two thirds of its sample rate. A jump at
    # the wrap spreads energy across the whole band. Without such energy a
    # peak near the file's ends is genuine, not wrap ringing.
    spectral_power = np.abs(spectrum) ** 2
    near_nyquist = np.abs(np.fft.fftfreq(n)) > 0.45
    seamless = (spectral_power[near_nyquist].sum()
                <= SEAMLESS_NYQUIST_FRACTION * spectral_power.sum())
    del spectral_power
    half = n // 2
    padded = np.zeros(n * factor, dtype=complex)
    padded[:half] = spectrum[:half]
    padded[-(n - half):] = spectrum[half:]
    del spectrum
    y_power = np.abs(np.fft.ifft(padded)) ** 2
    del padded
    full_mask = np.repeat(mask, factor)
    active = y_power[full_mask]
    mean_power = float(np.mean(active))
    papr_db = 10 * np.log10(float(np.max(active)) / mean_power)

    inner_mask = full_mask.copy()
    guard = min(WRAP_GUARD * factor, len(inner_mask) // 4)
    inner_mask[:guard] = False
    inner_mask[len(inner_mask) - guard:] = False
    inner_db = (10 * np.log10(float(np.max(y_power[inner_mask])) / mean_power)
                if inner_mask.any() else papr_db)
    # A peak near an end of the file is not a wrap effect if a stored sample
    # already reaches it: only what the loop's ringing adds above the stored
    # samples is.
    stored_db = 10 * np.log10(float(np.max(power[mask])) / float(np.mean(power[mask])))
    inner_db = max(inner_db, stored_db)
    if seamless:
        inner_db = papr_db
    return {
        "paprDb": round(float(papr_db), 2),
        "wrapExcessDb": round(float(max(0.0, papr_db - inner_db)), 2),
    }


def catalog_papr(file_path):
    """PAPR figures the signal browser reports for a library file.

    Returns a dict: paprDb and wrapExcessDb (interpolated_papr, what the PA
    sees), sampledPaprDb and meanPacketPaprDb (papr_statistics, on the stored
    samples). Values are None when the file cannot be read, so a manifest
    build never stops on one bad file.
    """
    try:
        iq = read_iq(file_path)
        stats = papr_statistics(iq)
        result = interpolated_papr(iq)
        result.update({
            "sampledPaprDb": stats["paprDb"],
            "meanPacketPaprDb": stats["meanPacketPaprDb"],
        })
        return result
    except Exception as exc:  # noqa: BLE001 - one bad file must not stop a build
        print(f"Error calculating PAPR for {file_path}: {exc}")
        return {"paprDb": None, "wrapExcessDb": None, "sampledPaprDb": None,
                "meanPacketPaprDb": None}


def describe(file_path, sample_format=None, byte_order="little"):
    """Full statistics for one file, in the shape docs/contribute.js reports.

    Returned so an ingest can be compared field by field against what the
    contributor's browser measured.
    """
    iq = read_iq(file_path, sample_format, byte_order)
    stats = papr_statistics(iq)
    power = power_of(iq)

    i_samples = iq[0::2]
    q_samples = iq[1::2]
    n = min(len(i_samples), len(q_samples))
    i_samples, q_samples = i_samples[:n], q_samples[:n]

    packets = find_packets(power)
    if packets:
        mask = np.zeros(n, dtype=bool)
        for a, b in packets:
            mask[a:b] = True
    else:
        mask = ~quiet_mask(power)

    active_power = power[mask]
    stats.update({
        "rms": round(float(np.sqrt(np.mean(active_power))), 4),
        "peakAmplitude": round(float(np.sqrt(np.max(active_power))), 4),
        "dcOffsetI": round(float(np.mean(i_samples[mask])), 4),
        "dcOffsetQ": round(float(np.mean(q_samples[mask])), 4),
        "estimator": "peak/mean over signal samples; idle and pad excluded",
    })
    return stats


def calculate_papr(file_path):
    """PAPR and mean packet PAPR in dB, or (None, None) if unreadable.

    The tolerant entry point build_manifest.py uses: it walks the whole
    repository and must not stop on one unreadable file.
    """
    try:
        stats = papr_statistics(read_iq(file_path))
        return stats["paprDb"], stats["meanPacketPaprDb"]
    except Exception as exc:  # noqa: BLE001 - one bad file must not stop a build
        print(f"Error calculating PAPR for {file_path}: {exc}")
        return None, None
