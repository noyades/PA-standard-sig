"""Power CCDF of representative published library files, for the LinkedIn post.

Each file is read as shipped, DFT-interpolated (exact for a band-limited
periodic file) so inter-sample peaks are not missed, and idle/pad samples are
excluded with the library's own find_packets(), matching the browser's PAPR.
"""
import os
import sys

import numpy as np
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

REPO = r"c:\Users\jeffr\OneDrive\Documents\Github\PA-standard-sig"
sys.path.insert(0, os.path.join(REPO, "scripts"))
from signal_analysis import read_iq, power_of, find_packets  # noqa: E402

OUT = sys.argv[1] if len(sys.argv) > 1 else "ccdf_post.png"
MC = os.path.join(REPO, "Signals", "Multi Carrier")
SC = os.path.join(REPO, "Signals", "Single Carrier", "1M symbols")

# (label, path, interpolation factor) -- factor brings each file to ~8x its
# native rate (SC files ship at 4x, MC at 2x; WiFi 7 320 MHz at 1.875x).
SIGNALS = [
    ("Single-carrier 64-QAM, RRC \u03b1 = 0.35",
     os.path.join(SC, "64QAM", "alpha035", "sc_64qam_rrc_alpha=0.35_sym=1M_osf=4_papr=avg.bin"), 2),
    ("WiFi 4 (802.11n), 20 MHz, 64-QAM",
     os.path.join(MC, "WiFi", "802.11N (WiFi4)", "wifi4_mcs=7_bw=20_osf=2_8MB.bin"), 4),
    ("5G NR downlink, 100 MHz, 64-QAM",
     os.path.join(MC, "5G NR", "Downlink", "5g_dl_mcs=27_bw=100_scs=30_osf=2_fs=245.76MSps_8MB.bin"), 4),
    # The only WiFi 7 file whose peak lies in the data field: in the others the
    # EHT preamble (U-SIG, ~25 us in) sets the file's peak, by up to 6.8 dB at
    # 320 MHz, so the curve's end would not be the matched data-field PAPR.
    ("WiFi 7 (802.11be), 160 MHz, QPSK",
     os.path.join(MC, "WiFi", "802.11BE (WiFi7)", "wifi7_mcs=2_bw=160_osf=2_8MB.bin"), 4),
]
COLORS = ["#257de0", "#f47230", "#00b894", "#f2a600"]  # palette slots 1-4, light mode


def dft_interp(x, L):
    n = len(x)
    X = np.fft.fft(x)
    h = n // 2
    Y = np.zeros(n * L, dtype=complex)
    Y[:h] = X[:h]
    Y[-(n - h):] = X[h:]
    return np.fft.ifft(Y) * L


def active_power_db(path, L):
    iq = read_iq(path)
    x = iq[0::2] + 1j * iq[1::2]
    p = power_of(iq)
    # Shaped files carry no exact zeros (the pad sits 80-139 dB down), so
    # find_packets() sees one packet. Idle = 64-sample average 50 dB below mean.
    smooth = np.convolve(p, np.ones(64) / 64, "same")
    mask = smooth >= 1e-5 * p.mean()
    y = dft_interp(x, L)
    py = np.abs(y) ** 2
    py = py[np.repeat(mask, L)]
    return 10 * np.log10(py / py.mean())


def ccdf(db, grid):
    s = np.sort(db)
    return 1.0 - np.searchsorted(s, grid, side="right") / len(s)


grid = np.linspace(-15, 16, 6201)
plt.rcParams.update({"font.family": "Segoe UI", "font.size": 13})
fig, ax = plt.subplots(figsize=(6.0, 6.6), dpi=200)
fig.subplots_adjust(left=0.13, right=0.96, top=0.85, bottom=0.36)

rows = []
for (label, path, L), c in zip(SIGNALS, COLORS):
    db = active_power_db(path, L)
    y = ccdf(db, grid)
    n = len(db)
    peak = db.max()
    # Run each curve down to its last sample: the curve ends at the file's
    # peak, i.e. at its PAPR, where only 1 sample in n remains above.
    keep = y > 0
    xs = np.append(grid[keep], peak)
    ys = np.append(y[keep], 1.0 / n)
    rows.append((label, peak, n))
    ax.semilogy(xs, ys, color=c, lw=2.2, label=f"{label}  (PAPR {peak:.1f} dB)")
    ax.plot(peak, 1.0 / n, "o", color=c, ms=6, mec="white", mew=1.0, zorder=5)
    print(f"{label}: PAPR {peak:.2f} dB, {n} samples, "
          f"median {np.median(db):.2f} dB, P(>0 dB) {np.mean(db > 0):.3f}")

g = np.exp(-10 ** (grid / 10))
keep = g >= 1e-7
ax.semilogy(grid[keep], g[keep], color="#8a8a8a", lw=1.6, ls=(0, (4, 3)),
            label="Complex Gaussian reference")

ax.axvline(0, color="#bdbdbd", lw=1, zorder=0)
ax.text(-0.3, 2e-7, "average\npower", ha="right", va="bottom", color="#6b6b6b", fontsize=10)
ax.set_xlim(-15, 16)
ax.set_ylim(5e-8, 1.5)
ax.set_xlabel("Instantaneous power above average (dB)")
ax.set_ylabel("Probability of exceeding")
ax.grid(True, which="major", color="#e6e6e6", lw=0.8)
ax.grid(True, which="minor", axis="y", color="#f2f2f2", lw=0.6)
for s in ("top", "right"):
    ax.spines[s].set_visible(False)
for s in ("left", "bottom"):
    ax.spines[s].set_color("#9c9c9c")
ax.tick_params(colors="#4a4a4a")
leg = ax.legend(loc="upper left", bbox_to_anchor=(-0.13, -0.15), fontsize=10, frameon=False, title="Dot = the file's peak sample, i.e. its PAPR",
                title_fontsize=10, borderpad=0.6)
leg._legend_box.align = "left"

fig.text(0.03, 0.96, "The waveform sets the peak: power CCDF of library files",
         fontsize=15, weight="semibold", color="#1a1a1a")
fig.text(0.03, 0.92, "Share of samples above each power level; each curve ends at its file's PAPR",
         fontsize=11, color="#5a5a5a")
fig.text(0.03, 0.015, "PA Standard Signal Library \u00b7 noyades.github.io/PA-standard-sig \u00b7 "
         "doi:10.1109/MSSC.2026.3724620", fontsize=8.6, color="#7a7a7a")
fig.savefig(OUT)
print("saved", OUT)
