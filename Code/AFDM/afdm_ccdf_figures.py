"""PAPR figures for the AFDM files, against the 5G NR uplink and OTFS files.

One PNG per channel and modulation in Figures/Speculative/AFDM/, two panels,
each with AFDM at pilot shares off, 1 % and 10 % against the 5G NR uplink
CP-OFDM and DFT-s-OFDM files of the same channel and modulation, and the OTFS
N = 8 file without a pilot:

  left:  power CCDF of the published files. Each file is DFT-interpolated
         (exact for a band-limited loop) to at least 8x oversampling, the
         idle pad is removed with the signal browser's own find_packets(),
         and the CCDF is of instantaneous power over mean power. Each curve
         ends at its file's peak, i.e. at the PAPR the browser reports.
  right: probability density of burst PAPR across random bursts of about
         8 ms at 4x, the statistic each file is matched to. AFDM samples
         from gen_papr_afdm_burst_samples.m (Code/AFDM/burst_samples/); the
         5G and OTFS samples from gen_papr_otfs_burst_samples.m
         (Code/OTFS/burst_samples/), measured the same way. Gaussian kernel,
         width by Silverman's rule for each curve.

The 5G file for a modulation is the uplink 4 MB file at the median MCS of
those carrying that modulation (the rule of otfs_ccdf_figures.py, whose burst
samples use the same MCS). A per-file summary is written to
afdm_ccdf_summary.csv beside the figures.

Run:  python Code/AFDM/afdm_ccdf_figures.py            (all channels)
      python Code/AFDM/afdm_ccdf_figures.py 15/20      (SCS/BW filter;
      the summary CSV then holds only those channels)
"""
import csv
import glob
import math
import os
import sys

import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, os.path.join(REPO, "Code", "OTFS"))
import otfs_ccdf_figures as of  # noqa: E402  (measurement, CCDF, KDE, file lookup)

AFDM_DIR = os.path.join(REPO, "Signals", "Speculative", "AFDM")
SAMPLES_DIR = os.path.join(HERE, "burst_samples")
OUT_DIR = os.path.join(REPO, "Figures", "Speculative", "AFDM")

# Pilot shares are identities: categorical slots 1-3 (validated all-pairs,
# light mode), the same colours as the OTFS pilot-share column. Two sit below
# 3:1 on white, so every curve is named in the legend. References are grey,
# told apart by dash and named in the legend.
SHARE_COLORS = {0: "#257de0", 1: "#f47230", 10: "#00b894"}
REF = "#4a4a4a"
TEXT, TEXT2 = of.TEXT, of.TEXT2
DOT = (0, (1, 1.6))


def afdm_file(mod, pilot, bw, scs):
    pat = f"afdm_mod={mod.lower()}_pilot={pilot}_bw={bw}_scs={scs}_*_4MB.bin"
    hits = glob.glob(os.path.join(AFDM_DIR, pat))
    if len(hits) != 1:
        raise FileNotFoundError(f"{len(hits)} AFDM files match {pat}")
    return hits[0]


def afdm_samples(mod, bw, scs):
    path = os.path.join(SAMPLES_DIR, f"burst_papr_mod={mod.lower()}_bw={bw}_scs={scs}.csv")
    out = {}
    with open(path, newline="") as f:
        for r in csv.DictReader(f):
            out.setdefault(r["series"], []).append(float(r["papr_db"]))
    return {k: np.array(v) for k, v in out.items()}


def main():
    os.makedirs(OUT_DIR, exist_ok=True)
    plt.rcParams.update({"font.family": "Segoe UI", "font.size": 9})
    grid = np.linspace(-20, 30, 10001)
    rows = []
    want = {tuple(int(v) for v in a.split("/")) for a in sys.argv[1:]}

    for scs, bw in of.CHANNELS:
        if want and (scs, bw) not in want:
            continue
        cache = {}

        def measure(path):
            if path not in cache:
                cache[path] = of.active_power_db(path)
            return cache[path]

        for mod in of.MODS:
            ref_samples = of.burst_samples(mod, bw, scs)      # 5G and OTFS series
            own = afdm_samples(mod, bw, scs)
            curves = []
            for p in (0, 1, 10):
                path = afdm_file(mod, p, bw, scs)
                db, L = measure(path)
                curves.append(dict(label="AFDM, " + ("no pilot" if p == 0 else f"{p} % pilot"),
                                   color=SHARE_COLORS[p], lw=2.0, ls="-", db=db, burst=own[f"afdm_pilot={p}"]))
                rows.append([scs, bw, mod, "afdm", p, "", os.path.basename(path), L, len(db), f"{db.max():.3f}"])
            for wf, label, ls in (("cpofdm", "5G UL CP-OFDM", "-"), ("dftsofdm", "5G UL DFT-s-OFDM", of.DASH)):
                mcs, path = of.ul_file(wf, mod, bw, scs)
                db, L = measure(path)
                key = f"5g_ul_{wf}_mcs={mcs}"
                if key not in ref_samples:
                    raise KeyError(f"{key} missing from the OTFS burst samples for {mod} {bw}/{scs}")
                curves.append(dict(label=f"{label}, MCS {mcs}", color=REF, lw=1.6, ls=ls, db=db, burst=ref_samples[key]))
                rows.append([scs, bw, mod, f"5g_ul_{wf}", "", mcs, os.path.basename(path), L, len(db), f"{db.max():.3f}"])
            path = of.otfs_file(8, mod, 0, bw, scs)
            db, L = measure(path)
            curves.append(dict(label="OTFS N = 8, no pilot", color=REF, lw=1.8, ls=DOT, db=db,
                               burst=ref_samples["otfs_N=8_pilot=0"]))
            rows.append([scs, bw, mod, "otfs_N=8", 0, "", os.path.basename(path), L, len(db), f"{db.max():.3f}"])

            fig, (ax, axp) = plt.subplots(1, 2, figsize=(10.5, 5.6), dpi=200)
            fig.subplots_adjust(left=0.075, right=0.985, top=0.80, bottom=0.30, wspace=0.16)

            # Left: power CCDF of the published files.
            xmax = 0
            for c in curves:
                xs, ys, peak = of.ccdf_curve(c["db"], grid)
                ax.semilogy(xs, ys, color=c["color"], lw=c["lw"], ls=c["ls"],
                            label=f"{c['label']}  ({peak:.1f} dB)")
                ax.plot(peak, ys[-1], "o", color=c["color"], ms=5.5, mec="white", mew=1.0, zorder=6)
                xmax = max(xmax, peak)
            of.style(ax, True)
            ax.set_ylim(1e-7, 1.5)
            ax.set_xlim(-5, math.ceil(xmax + 1))
            ax.set_title("Power CCDF, published file", loc="left", fontsize=10.5, color=TEXT, weight="semibold")
            ax.set_xlabel("Instantaneous power above average (dB)", color=TEXT, fontsize=9)
            ax.set_ylabel("Probability of exceeding", color=TEXT, fontsize=9.5)

            # Right: density of burst PAPR across random bursts.
            lo = min(c["burst"].min() for c in curves) - 0.6
            hi = max(c["burst"].max() for c in curves) + 0.6
            x = np.linspace(lo, hi, 1500)
            dens = [of.kde(c["burst"], x)[0] for c in curves]
            top = 1.12 * max(d.max() for d in dens)
            for c, d in zip(curves, dens):
                axp.plot(x, d, color=c["color"], lw=c["lw"], ls=c["ls"])
            of.style(axp, False)
            axp.set_ylim(0, top)
            axp.set_xlim(lo, hi)
            axp.set_title("Burst PAPR across random bursts", loc="left", fontsize=10.5, color=TEXT, weight="semibold")
            axp.set_xlabel("Burst PAPR (dB), random 8 ms bursts at 4x", color=TEXT, fontsize=9)
            axp.set_ylabel("Probability density (1/dB)", color=TEXT, fontsize=9.5)

            leg = fig.legend(*ax.get_legend_handles_labels(), loc="upper left", bbox_to_anchor=(0.065, 0.185),
                             fontsize=8.2, frameon=False, ncol=2, handlelength=2.6, columnspacing=2.5)
            for t in leg.get_texts():
                t.set_color(TEXT)

            n = len(own["afdm_pilot=0"])
            fig.text(0.075, 0.955, f"AFDM (non-standard) PAPR: {bw} MHz / {scs} kHz, {mod}",
                     fontsize=13, weight="semibold", color=TEXT)
            fig.text(0.075, 0.905, "Left: power CCDF of the published 4 MB files, interpolated to at least 8x; "
                     "each curve ends (dot) at its file's PAPR, given in the legend.", fontsize=9.3, color=TEXT2)
            fig.text(0.075, 0.87, f"Right: density of burst PAPR over {n} random bursts per curve, "
                     "the statistic each file is matched to.", fontsize=9.3, color=TEXT2)
            fig.text(0.075, 0.012, "PA Standard Signal Library · AFDM and OTFS are not standards: "
                     "see Signals/Speculative/AFDM/README.md", fontsize=8, color="#7a7a7a")
            out = os.path.join(OUT_DIR, f"afdm_PAPR_mod={mod.lower()}_bw={bw}_scs={scs}.png")
            fig.savefig(out)
            plt.close(fig)
            print("wrote", os.path.relpath(out, REPO))

    with open(os.path.join(OUT_DIR, "afdm_ccdf_summary.csv"), "w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["scs_khz", "bw_mhz", "modulation", "waveform", "pilot_percent", "mcs",
                    "file", "interp_factor", "active_samples_interp", "papr_db"])
        w.writerows(rows)


if __name__ == "__main__":
    main()
