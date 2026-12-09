"""PAPR figures for the OTFS files, against the 5G NR uplink files.

One PNG per channel and modulation in Figures/Speculative/OTFS/, two columns:
  left:  OTFS without a pilot at N = 4, 8, 16, 32
  right: OTFS at N = 8 with the pilot off, 1 % and 10 %
each against the 5G NR uplink CP-OFDM and DFT-s-OFDM of the same channel and
modulation, and two rows:

  top:    power CCDF of the published files. Each file is DFT-interpolated
          (exact for a band-limited loop) to at least 8x oversampling (2x
          files by 4, the 1.22x 400 MHz files by 7), the idle pad is removed
          with the signal browser's own find_packets(), and the CCDF is of
          instantaneous power over mean power. Each curve ends at its file's
          peak, i.e. at the PAPR the browser reports.
  bottom: probability density of burst PAPR across random bursts of about
          8 ms at 4x, as in the 5G figures: the statistic each file is
          matched to. Samples from gen_papr_otfs_burst_samples.m
          (Code/OTFS/burst_samples/). Gaussian kernel, width by Silverman's
          rule for each curve (the 5G figures pool the curves; pooling here
          would smear the 10 % pilot, whose spread is 0.001-0.3 dB, over
          several dB). A curve far taller than the rest is clipped and its
          peak density written beside it.

The 5G file for a modulation is the uplink 4 MB file at the median MCS of
those carrying that modulation (from its sidecar); the burst samples use the
same MCS. A per-file summary is written to otfs_ccdf_summary.csv beside the
figures.

Run:  python Code/OTFS/otfs_ccdf_figures.py            (all channels)
      python Code/OTFS/otfs_ccdf_figures.py 15/20      (SCS/BW filter;
      the summary CSV then holds only those channels)
"""
import csv
import glob
import json
import math
import os
import re
import sys

import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(REPO, "scripts"))
from signal_analysis import read_iq, power_of, find_packets, quiet_mask  # noqa: E402

OTFS_DIR = os.path.join(REPO, "Signals", "Speculative", "OTFS")
UL_DIR = os.path.join(REPO, "Signals", "Multi Carrier", "5G NR", "Uplink")
SAMPLES_DIR = os.path.join(HERE, "burst_samples")
OUT_DIR = os.path.join(REPO, "Figures", "Speculative", "OTFS")

CHANNELS = [(15, 5), (15, 10), (15, 20), (30, 20), (30, 50), (30, 100),
            (120, 100), (120, 200), (120, 400)]
MODS = ["QPSK", "16QAM", "64QAM"]

# Reference palette (dataviz skill, light mode). N is ordinal: one blue ramp,
# light to dark. Pilot shares are identities: categorical slots 1-3, which
# validate all-pairs; two sit below 3:1 on white, so every curve is named
# in the legend.
N_COLORS = {4: "#6aabf1", 8: "#257de0", 16: "#1b64be", 32: "#0e3d7e"}
SHARE_COLORS = {0: "#257de0", 1: "#f47230", 10: "#00b894"}
REF = "#4a4a4a"
TEXT, TEXT2, GRID, AXIS = "#191919", "#666666", "#e6e6e6", "#9c9c9c"
MIN_RATE = 8.0      # interpolate to at least 8x oversampling
DASH = (0, (4, 2.5))


def osf_of(name):
    return float(re.search(r"_osf=([\d.]+)_", name).group(1))


def active_power_db(path):
    """Instantaneous power over mean, in dB, on the interpolated active samples."""
    iq = read_iq(path)
    n = len(iq) // 2
    x = np.asarray(iq[0:2 * n:2], dtype=np.float64) + 1j * np.asarray(iq[1:2 * n:2], dtype=np.float64)
    power = power_of(iq)[:n]
    packets = find_packets(power)
    mask = np.zeros(n, dtype=bool)
    if packets:
        for a, b in packets:
            mask[a:b] = True
    else:
        mask = ~quiet_mask(power)
    L = max(1, math.ceil(MIN_RATE / osf_of(os.path.basename(path))))
    X = np.fft.fft(x)
    h = n // 2
    Y = np.zeros(n * L, dtype=complex)
    Y[:h] = X[:h]
    Y[-(n - h):] = X[h:]
    p = np.abs(np.fft.ifft(Y) * L) ** 2
    p = p[np.repeat(mask, L)]
    return 10 * np.log10(p / p.mean()), L


def ccdf_curve(db, grid):
    s = np.sort(db)
    y = 1.0 - np.searchsorted(s, grid, side="right") / len(s)
    keep = y > 0
    return np.append(grid[keep], s[-1]), np.append(y[keep], 1.0 / len(s)), s[-1]


def kde(v, x):
    """Gaussian kernel density, Silverman's rule for this sample alone."""
    v = np.asarray(v, dtype=float)
    sigma = v.std(ddof=1) if len(v) > 1 else 0.0
    h = 1.06 * sigma * len(v) ** (-0.2) if sigma > 0 else 0.01
    z = (x[:, None] - v[None, :]) / h
    return np.exp(-0.5 * z * z).sum(axis=1) / (len(v) * h * math.sqrt(2 * math.pi)), h


def otfs_file(N, mod, pilot, bw, scs):
    pat = f"otfs_N={N}_mod={mod.lower()}_pilot={pilot}_bw={bw}_scs={scs}_*_4MB.bin"
    hits = glob.glob(os.path.join(OTFS_DIR, pat))
    if len(hits) != 1:
        raise FileNotFoundError(f"{len(hits)} OTFS files match {pat}")
    return hits[0]


def ul_file(wf, mod, bw, scs):
    """The 4 MB uplink file at the median MCS of those carrying MOD."""
    cands = []
    for b in glob.glob(os.path.join(UL_DIR, f"5g_ul_{wf}_mcs=*_bw={bw}_scs={scs}_*_4MB.bin")):
        side = json.load(open(b[:-4] + ".json"))
        if str(side.get("modulation", "")).upper() == mod:
            cands.append((int(re.search(r"_mcs=(\d+)_", b).group(1)), b))
    if not cands:
        raise FileNotFoundError(f"no 5G UL {wf} {mod} file at {bw} MHz / {scs} kHz")
    cands.sort()
    return cands[(len(cands) - 1) // 2]


def burst_samples(mod, bw, scs):
    path = os.path.join(SAMPLES_DIR, f"burst_papr_mod={mod.lower()}_bw={bw}_scs={scs}.csv")
    out = {}
    with open(path, newline="") as f:
        for r in csv.DictReader(f):
            out.setdefault(r["series"], []).append(float(r["papr_db"]))
    return {k: np.array(v) for k, v in out.items()}


def style(ax, logy):
    ax.grid(True, which="major", color=GRID, lw=0.8)
    if logy:
        ax.grid(True, which="minor", axis="y", color="#f2f2f2", lw=0.6)
    for s in ("top", "right"):
        ax.spines[s].set_visible(False)
    for s in ("left", "bottom"):
        ax.spines[s].set_color(AXIS)
    ax.tick_params(colors="#4a4a4a", labelsize=9)


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    plt.rcParams.update({"font.family": "Segoe UI", "font.size": 9})
    grid = np.linspace(-20, 30, 10001)
    rows = []
    want = {tuple(int(v) for v in a.split("/")) for a in sys.argv[1:]}

    for scs, bw in CHANNELS:
        if want and (scs, bw) not in want:
            continue
        cache = {}

        def measure(path):
            if path not in cache:
                cache[path] = active_power_db(path)
            return cache[path]

        for mod in MODS:
            samples = burst_samples(mod, bw, scs)
            refs = []
            for wf, label, ls in (("cpofdm", "5G UL CP-OFDM", "-"), ("dftsofdm", "5G UL DFT-s-OFDM", DASH)):
                mcs, path = ul_file(wf, mod, bw, scs)
                db, L = measure(path)
                key = f"5g_ul_{wf}_mcs={mcs}"
                if key not in samples:
                    raise KeyError(f"{key} missing from the burst samples for {mod} {bw}/{scs}")
                refs.append(dict(label=f"{label}, MCS {mcs}", color=REF, lw=1.6, ls=ls, db=db, burst=samples[key]))
                rows.append([scs, bw, mod, f"5g_ul_{wf}", "", "", mcs, os.path.basename(path), L, len(db), f"{db.max():.3f}"])

            columns = []
            for title, series in (
                    ("No pilot", [(N, 0, N_COLORS[N], f"OTFS N = {N}") for N in (4, 8, 16, 32)]),
                    ("N = 8, by pilot share", [(8, p, SHARE_COLORS[p], "OTFS N = 8, " + ("no pilot" if p == 0 else f"{p} % pilot"))
                                               for p in (0, 1, 10)])):
                curves = list(refs)
                for N, p, color, label in series:
                    path = otfs_file(N, mod, p, bw, scs)
                    db, L = measure(path)
                    curves.append(dict(label=label, color=color, lw=2.0, ls="-", db=db,
                                       burst=samples[f"otfs_N={N}_pilot={p}"]))
                    if not any(r[:6] == [scs, bw, mod, "otfs", N, p] for r in rows):
                        rows.append([scs, bw, mod, "otfs", N, p, "", os.path.basename(path), L, len(db), f"{db.max():.3f}"])
                columns.append((title, curves))

            fig, axes = plt.subplots(2, 2, figsize=(10.5, 9.6), dpi=200)
            fig.subplots_adjust(left=0.075, right=0.985, top=0.87, bottom=0.2, wspace=0.12, hspace=0.38)
            for col, (title, curves) in enumerate(columns):
                ax, axp = axes[0, col], axes[1, col]
                # Top: power CCDF of the published files.
                xmax = 0
                for c in curves:
                    xs, ys, peak = ccdf_curve(c["db"], grid)
                    ax.semilogy(xs, ys, color=c["color"], lw=c["lw"], ls=c["ls"],
                                label=f"{c['label']}  ({peak:.1f} dB)")
                    ax.plot(peak, ys[-1], "o", color=c["color"], ms=5.5, mec="white", mew=1.0, zorder=6)
                    xmax = max(xmax, peak)
                style(ax, True)
                ax.set_ylim(1e-7, 1.5)
                ax.set_xlim(-5, math.ceil(xmax + 1))
                ax.set_title(title, loc="left", fontsize=10.5, color=TEXT, weight="semibold")
                ax.set_xlabel("Instantaneous power above average (dB), published file", color=TEXT, fontsize=9)
                if col == 0:
                    ax.set_ylabel("Probability of exceeding", color=TEXT, fontsize=9.5)

                # Bottom: density of burst PAPR across random bursts.
                lo = min(c["burst"].min() for c in curves) - 0.6
                hi = max(c["burst"].max() for c in curves) + 0.6
                x = np.linspace(lo, hi, 1500)
                dens = [kde(c["burst"], x)[0] for c in curves]
                peaks = np.array([d.max() for d in dens])
                ordinary = peaks[peaks <= 3 * np.median(peaks)]
                top = 1.25 * ordinary.max()
                for c, d, pk in zip(curves, dens, peaks):
                    axp.plot(x, np.minimum(d, top * 1.02), color=c["color"], lw=c["lw"], ls=c["ls"])
                    if pk > top:
                        xi = x[int(np.argmax(d))]
                        axp.annotate(f"peaks at {pk:.0f} /dB", xy=(xi, top), xytext=(-6, -2), textcoords="offset points",
                                     ha="right", va="top", fontsize=8, color=TEXT2)
                style(axp, False)
                axp.set_ylim(0, top)
                axp.set_xlim(lo, hi)
                axp.set_xlabel("Burst PAPR (dB), random 8 ms bursts at 4x", color=TEXT, fontsize=9)
                if col == 0:
                    axp.set_ylabel("Probability density (1/dB)", color=TEXT, fontsize=9.5)

                leg = axp.legend(*ax.get_legend_handles_labels(), loc="upper left", bbox_to_anchor=(-0.02, -0.17),
                                 fontsize=8.2, frameon=False, ncol=1, handlelength=2.6)
                for t in leg.get_texts():
                    t.set_color(TEXT)

            n = len(next(iter(samples.values())))
            fig.text(0.075, 0.965, f"OTFS (non-standard) PAPR: {bw} MHz / {scs} kHz, {mod}",
                     fontsize=13, weight="semibold", color=TEXT)
            fig.text(0.075, 0.938, "Top: power CCDF of the published 4 MB files, interpolated to at least 8x; "
                     "each curve ends (dot) at its file's PAPR, given in the legend.", fontsize=9.3, color=TEXT2)
            fig.text(0.075, 0.918, f"Bottom: density of burst PAPR over {n} random bursts per curve, "
                     "the statistic each file is matched to.", fontsize=9.3, color=TEXT2)
            fig.text(0.075, 0.008, "PA Standard Signal Library · OTFS is not a standard: "
                     "see Signals/Speculative/OTFS/README.md", fontsize=8, color="#7a7a7a")
            out = os.path.join(OUT_DIR, f"otfs_PAPR_mod={mod.lower()}_bw={bw}_scs={scs}.png")
            fig.savefig(out)
            plt.close(fig)
            print("wrote", os.path.relpath(out, REPO))

    with open(os.path.join(OUT_DIR, "otfs_ccdf_summary.csv"), "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["scs_khz", "bw_mhz", "modulation", "waveform", "otfs_N", "pilot_percent", "mcs",
                    "file", "interp_factor", "active_samples_interp", "papr_db"])
        w.writerows(rows)


if __name__ == "__main__":
    main()
