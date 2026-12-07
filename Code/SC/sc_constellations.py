"""Constellation figure for each single-carrier file written by pa_sc_loop.m.

Each .bin is one period of an exact root-raised-cosine loop at 4 samples per
symbol. The matched filter (the same RRC spectrum, applied to the loop's DFT)
and symbol-spaced sampling return the symbols; the figure shows them, scaled
to the unit-average-power constellation, with the EVM against the nearest
ideal point. Run from the repository root:

    python Code/SC/sc_constellations.py [substring-filter]
"""
import glob
import os
import re
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np

REPO = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SC_ROOT = os.path.join(REPO, "Signals", "Single Carrier")
NAME_RE = re.compile(r"sc_(\d+)qam_rrc_alpha=([\d.]+)_sym=\w+_osf=(\d+)_papr=\w+\.bin$")
MAX_POINTS = 20000


def rrc_spectrum(n, sps, alpha):
    """Same response as rrc_spectrum in pa_sc_loop.m."""
    f = np.fft.fftfreq(n)
    x = np.abs(f) * sps
    rc = np.zeros(n)
    rc[x <= (1 - alpha) / 2] = 1.0
    band = (x > (1 - alpha) / 2) & (x <= (1 + alpha) / 2)
    rc[band] = 0.5 * (1 + np.cos(np.pi / alpha * (x[band] - (1 - alpha) / 2)))
    return np.sqrt(sps * rc)


def qam_points(m):
    """Unit-average-power square M-QAM constellation."""
    side = int(round(np.sqrt(m)))
    levels = np.arange(-(side - 1), side, 2, dtype=float)
    pts = (levels[:, None] + 1j * levels[None, :]).ravel()
    return pts / np.sqrt(np.mean(np.abs(pts) ** 2))


def nearest(r, pts):
    """Nearest ideal point to each sample; square QAM decides I and Q apart."""
    levels = np.unique(np.round(pts.real, 12))

    def snap(v):
        idx = np.clip(np.searchsorted(levels, v), 1, len(levels) - 1)
        lo, hi = levels[idx - 1], levels[idx]
        return np.where(np.abs(v - lo) <= np.abs(v - hi), lo, hi)

    return snap(r.real) + 1j * snap(r.imag)


def constellation(path):
    m, alpha, sps = NAME_RE.search(os.path.basename(path)).groups()
    m, alpha, sps = int(m), float(alpha), int(sps)
    raw = np.fromfile(path, dtype="<f4").astype(np.float64)
    y = raw[0::2] + 1j * raw[1::2]
    r = np.fft.ifft(np.fft.fft(y) * rrc_spectrum(len(y), sps, alpha))[::sps]
    pts = qam_points(m)
    # A short file's symbols do not average exactly unit power, so scaling by
    # RMS alone puts a dense constellation off its grid. Search the scale that
    # fits the grid best on a subset, then refine it on every symbol.
    r = r / np.sqrt(np.mean(np.abs(r) ** 2))
    sub = r[:5000]
    best = min(np.linspace(0.85, 1.15, 601),
               key=lambda s: np.mean(np.abs(sub * s - nearest(sub * s, pts)) ** 2))
    r = r * best
    ref = nearest(r, pts)
    gain = np.vdot(ref, r) / np.vdot(ref, ref)
    r = r / gain
    ref = nearest(r, pts)
    evm = 10 * np.log10(np.mean(np.abs(r - ref) ** 2) / np.mean(np.abs(ref) ** 2) + 1e-300)

    show = r[:MAX_POINTS]
    lim = 1.15 * np.max(np.abs(pts.real))
    fig, ax = plt.subplots(figsize=(6, 6), dpi=150)
    ax.plot(show.real, show.imag, ".", ms=3, color="#257de0")
    ax.set_xlim(-lim, lim)
    ax.set_ylim(-lim, lim)
    ax.set_aspect("equal")
    ax.grid(True, color="#d9d9d9")
    for s in ("top", "right"):
        ax.spines[s].set_visible(False)
    ax.set_xlabel("In-Phase")
    ax.set_ylabel("Quadrature")
    ax.set_title(f"{m}-QAM (Rolloff = {alpha:.2f}, exact RRC loop, EVM = {evm:.0f} dB)",
                 fontsize=11, weight="bold")
    fig.tight_layout()
    out = path[:-4] + "_constellation.png"
    fig.savefig(out)
    plt.close(fig)
    return evm


def main():
    key = sys.argv[1] if len(sys.argv) > 1 else ""
    files = sorted(f for f in glob.glob(os.path.join(SC_ROOT, "**", "*.bin"), recursive=True)
                   if key in os.path.basename(f))
    for i, f in enumerate(files, 1):
        evm = constellation(f)
        print(f"[{i}/{len(files)}] {os.path.basename(f)}: EVM {evm:.1f} dB", flush=True)


if __name__ == "__main__":
    main()
