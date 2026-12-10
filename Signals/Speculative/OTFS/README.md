# OTFS reference waveforms (non-standard)

**OTFS is not a standard.** No 3GPP or IEEE 802 specification defines an
Orthogonal Time Frequency Space (OTFS) waveform, so every parameter of these
files is a choice made for this library, not a requirement taken from a
specification. Each choice is listed below and recorded in each file's
sidecar. Every sidecar carries `"standard": "OTFS (non-standard)"` and
`"nonStandard": true`. Quote these files as "OTFS on NR numerology, PA
Standard Signal Library", never as an OTFS standard waveform.

The files are in this folder and in the
[signal browser](https://noyades.github.io/PA-standard-sig/) under the
Speculative class, where every file is shown with a non-standard notice and,
for pilot files, a note on whether the pilot sets its PAPR.

## Why OTFS

OTFS places data symbols on a delay-Doppler grid rather than on subcarriers
and spreads each symbol over the whole time-frequency frame [1], [2]. It is
studied as a 6G candidate for high-mobility links. Its PAPR behaves
differently from OFDM's. With a rectangular pulse, the maximum PAPR grows
with the number of Doppler bins N, not with the number of subcarriers M [3].
That makes OTFS look like a way to get below CP-OFDM without precoding.
These files measure how much of that survives once OTFS is sampled, filtered
and exported like the library's 5G NR files, and what an embedded pilot does
to it.

## How the files are made

OTFS is built on 5G NR numerology, so every file lines up against the 5G
CP-OFDM and DFT-s-OFDM files of the same channel. Everything downstream of
the OTFS modulator is the 5G pipeline unchanged: generation rate, transmit
filter, transmit shaping, PAPR definition, export rate, memory budget and
file format.

| Parameter | Value |
| --- | --- |
| Channels | The nine 5G NR channels of the library: 5, 10, 20 MHz at 15 kHz; 20, 50, 100 MHz at 30 kHz; 100, 200, 400 MHz at 120 kHz |
| Delay bins M | The NR subcarriers of the channel, 12 × N<sub>RB</sub> (e.g. 1272 at 20 MHz / 15 kHz) |
| Doppler bins N | 4, 8, 16, 32 (one frame is N NR OFDM symbol durations) |
| Modulation | QPSK, 16QAM, 64QAM; Gray mapped, unit average power, uncoded |
| Transform | ISFFT (FFT along delay, IFFT along Doppler) onto the NR OFDM modulator; rectangular pulse |
| Cyclic prefix | One per frame, as long as the N NR prefixes it replaces, so airtime matches the 5G files (reduced-CP OTFS [4]) |
| Pilot | Off, 1 % or 10 % of transmitted power: one delay-Doppler impulse at the frame centre in a zero guard [5] |
| Guard | (2·l<sub>max</sub>+1) × (4·k<sub>max</sub>+1) bins, l<sub>max</sub> = the NR cyclic prefix in delay bins, k<sub>max</sub> = 1 (only 3 Doppler bins fit at N = 4); 2–11 % of the frame |
| Reference signals, coding | None. No DM-RS, no channel coding, no CRC |
| Generation and PAPR matching | 4× the NR nominal rate, burst PAPR over every sample (`full` mode) |
| Transmit filter | The 5G NR filter: passband to the edge of the occupied subcarriers, stopband at the channel edge |
| Export | 2× (600 MS/s cap: 400 MHz is exported at 1.22×), float32 interleaved I/Q, peak 1.0, 4 MB |

The cyclic prefix is the main structural choice. Each frame has one prefix
in place of N per-symbol prefixes. In the OTFS prototype
([Code/OTFS/proto_otfs_papr.m](../../../Code/OTFS/proto_otfs_papr.m)), one
prefix per frame and one per symbol gave PAPRs within 0.1 dB of each other,
inside the burst-to-burst spread.

Each file is one burst of whole frames followed by a short idle pad that
fills the 4 MB exactly. As in every library family, memory is the hard limit
and the burst shortens to fit. It holds 32–34 ms at 5 MHz, about 8 ms at
20 MHz, and 0.86–1.04 ms at 200 and 400 MHz / 120 kHz. The 5G NR 400 MHz
files hold 0.75 ms.

### PAPR matching

Each file is drawn repeatedly with fresh random data until its burst PAPR at
4× lies within 0.05 dB of a target, the same tolerance as the 5G and WiFi
files. The targets are in
[Code/OTFS/papr_otfs_targets.csv](../../../Code/OTFS/papr_otfs_targets.csv):
bursts of about 8 ms per configuration, 300 of them up to 50 MHz and 240,
120 and 80 at 100, 200 and 400 MHz. Unlike the
5G and WiFi files, the target is the **median**, not the mean. With a pilot
the PAPR is pinned to a few values and can be bimodal (at 20 MHz, N = 8,
10 %, 15 % of bursts sit at 21.59 dB and 85 % at 21.73 dB), and the mean then
falls between the modes, where no burst lies. Without a pilot the median and
mean agree within 0.11 dB.

## File names and sidecars

```
otfs_N=<N>_mod=<qpsk|16qam|64qam>_pilot=<0|1|10>_bw=<MHz>_scs=<kHz>_osf=<oversampling>_fs=<rate>MSps_<size>MB.bin
e.g. otfs_N=8_mod=qpsk_pilot=10_bw=20_scs=15_osf=2_fs=61.44MSps_4MB.bin
```

`pilot=` is the pilot's share of transmitted power in percent. Play each file
at its `fs=`. Each `.bin` has a `.json` sidecar beside it that holds every
parameter a receiver needs, including:

- `delayBinsM`, `dopplerBinsN`, `modulation`, `frames`, `frameCpSamplesAtGenerationRate`, `burstSamples`, `padSamples`
- `pilotShare`, `pilotIndex1Based`, `pilotEnergy`, `guardDelayBins`, `guardDopplerBins`, `guardBins`
- `paprDb` (the file's burst PAPR at 4×) and `targetMedianDb`, `targetMeanDb`, `targetStdDb`, `targetTrials`
- `seed` and `seedScheme`, from which the data of every frame can be regenerated
- `pilotPinned` and `pilotOnlyPeakDb` (see [The pilot sets the PAPR](#the-pilot-sets-the-papr))

## PAPR results

Burst PAPR at 4×, mean of the target trials, QPSK, next to the 5G NR uplink
files of the same channel (mean of their QPSK configurations, `full` mode, from
[Code/5G/papr_5g_targets.csv](../../../Code/5G/papr_5g_targets.csv)):

| Channel | 5G CP-OFDM | 5G DFT-s-OFDM | OTFS N = 4 | N = 8 | N = 16 | N = 32 | OTFS, 1 % pilot | OTFS, 10 % pilot |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 5 MHz / 15 kHz | 10.9 | 7.6 | 9.6 | 10.0 | 10.4 | 10.7 | 9.9–11.2 | 15.3–17.1 |
| 10 MHz / 15 kHz | 11.2 | 7.8 | 9.7 | 10.3 | 10.6 | 10.9 | 10.1–12.7 | 18.3–19.6 |
| 20 MHz / 15 kHz | 11.5 | 7.9 | 10.0 | 10.5 | 10.8 | 11.1 | 12.1–14.5 | 21.3–22.2 |
| 20 MHz / 30 kHz | 11.4 | 7.9 | 9.9 | 10.5 | 10.9 | 11.1 | 10.3–12.8 | 18.2–19.6 |
| 50 MHz / 30 kHz | 11.7 | 8.1 | 10.1 | 10.7 | 11.1 | 11.4 | 12.9–15.4 | 22.2–23.1 |
| 100 MHz / 30 kHz | 12.0 | 8.2 | 10.3 | 10.9 | 11.3 | 11.6 | 15.7–17.6 | 25.3–25.9 |
| 100 MHz / 120 kHz | 11.9 | 8.2 | 10.3 | 10.9 | 11.3 | 11.6 | 10.7–13.9 | 19.3–20.7 |
| 200 MHz / 120 kHz | 12.2 | 8.3 | 10.5 | 11.1 | 11.5 | 11.8 | 12.9–15.7 | 22.2–23.3 |
| 400 MHz / 120 kHz | 12.4 | 8.4 | 10.6 | 11.3 | 11.6 | 11.8 | 15.5–17.7 | 25.1–25.9 |

All values in dB. The pilot columns give the range over N = 4 to 32. 16QAM and
64QAM follow the same pattern; every configuration is in the targets table.

**Without a pilot**, OTFS is 0.3–1.7 dB below CP-OFDM and 1.9–3.5 dB above
DFT-s-OFDM (QPSK; at 64QAM 0.2–1.2 dB below and 1.2–2.3 dB above). The
advantage is largest at N = 4 and shrinks as N grows, as the N-dependence in
[3] predicts. It does not approach DFT-s-OFDM. The bound in
[3] is reached only when every FFT bin carries a symbol. Critically sampled,
with no guard band, the OTFS prototype hit it exactly (QPSK at N = 4:
6.02 dB = 10·log<sub>10</sub> 4). NR's guard band, the 4× oversampling and
the transmit filter add the rest. The OTFS files carry no DM-RS, which the 5G
uplink files do, so the comparison is of the waveforms, not of complete
links.

### Figures

[Figures/Speculative/OTFS](../../../Figures/Speculative/OTFS) has one figure
per channel and modulation, `otfs_PAPR_mod=<mod>_bw=<MHz>_scs=<kHz>.png`.
The left column shows OTFS without a pilot at each N; the right column shows
N = 8 with each pilot share. Both are set against the 5G NR uplink CP-OFDM
and DFT-s-OFDM files of the same channel and modulation.

- **Top: power CCDF of the published files.** Each file is interpolated to
  at least 8× and its idle pad removed, as the signal browser measures PAPR.
  The curve is the share of samples above each power level, and it ends at
  the file's PAPR.
- **Bottom: PAPR density across random bursts**, as in the 5G NR figures: the
  burst PAPR of 80–300 random bursts of about 8 ms at 4× per curve, the
  statistic each file is matched to. Each curve's kernel width is set by
  Silverman's rule for that curve alone, so the narrow 10 % pilot
  distribution is not smeared. A curve far taller than the others is clipped,
  with its peak density written beside it.

The figures are made by
[otfs_ccdf_figures.py](../../../Code/OTFS/otfs_ccdf_figures.py) from the
burst samples of
[gen_papr_otfs_burst_samples.m](../../../Code/OTFS/gen_papr_otfs_burst_samples.m),
a separate run of the same measurement as the targets (the targets table
keeps only summary statistics). `otfs_ccdf_summary.csv` beside the figures lists each plotted file
and its PAPR.

### The pilot sets the PAPR

An embedded delay-Doppler pilot raises PAPR. That high-power pilots cost
PAPR is recognised in the OTFS literature [6]–[8], and it motivates the
low-PAPR pilot designs of [6] and [7]. These files measure the cost on NR
numerology with the library's PAPR definition. With a rectangular pulse the
pilot impulse becomes one narrow pulse per OFDM symbol at the pilot's delay,
about 10·log<sub>10</sub>(share × M) dB above the mean power (11 dB for a
1 % pilot at M = 1272), and the data add to it at the same instant:

- **10 % pilot**: the pilot sets the PAPR outright: 15–26 dB depending on
  the channel, 4–14 dB above CP-OFDM. The burst-to-burst spread falls to
  0.001–0.3 dB.
- **1 % pilot**: 0.3–6 dB above the same configuration without a pilot.

Because the pulse grows with M, the pilot costs more on wider channels at
the same SCS, and less at a higher SCS for the same bandwidth: the 10 %
pilot gives 15–17 dB at 5 MHz / 15 kHz, 21–22 dB at 20 MHz / 15 kHz, and
18–20 dB at 20 MHz / 30 kHz.

Each sidecar records whether the file's peak sample lies in a pilot pulse
(`pilotPinned`) and the PAPR the pilot alone would set (`pilotOnlyPeakDb`, the
pilot's peak power over the burst's mean power). This is the OTFS counterpart
of the WiFi files whose peak lies in the preamble. The peak lies in a pilot
pulse in all 108 files with a 10 % pilot and in 88 of the 108 with a 1 %
pilot. The 20 exceptions are where the pulse is lowest, at small M, and a
data peak can still top it: 10 at 5 MHz / 15 kHz (every N), and the other
10 at N = 4 or 8 at 10 MHz / 15 kHz, 20 MHz / 30 kHz and 100 MHz / 120 kHz.
The pilot-off files are the
reference for OTFS itself. A PA result measured with a pilot file describes the
pilot as much as OTFS, and should be reported with its pilot share.

## Transmit shaping

The files use the library's transmit shaping (see the main
[README](../../../README.md#transmit-shaping-and-evm)): a raised-cosine
crossfade and a least-squares band-limited fit confined to the first half of
each cyclic prefix, so a receiver reads the ideal waveform. With one prefix
per frame there are N times fewer such regions than in a 5G file, but each is
N times longer, much longer than the filter's ringing. The crossfade is
power-complementary (cosine and sine weights) rather than linear. A linear
fade between independent frames dips to half power mid-fade, which shifted
the PAPR by a constant 0.05 dB, enough to throw a pilot file out of the
0.05 dB match. A shaped burst is discarded if any sample in a shaping region
exceeds the waveform's peak.

## Validation

There is no standard OTFS receiver, so the files are checked against the
library's own OTFS definition, not against an independent implementation.
This is weaker than the 5G NR and WiFi validation, where an independent
toolbox receiver decodes the files. Each file is checked by
[validate_otfs_file.m](../../../Code/OTFS/validate_otfs_file.m) on the bytes
a signal generator plays:

- **Integrity.** Length, sample format, peak of 1.0, declared sample rate, the
  non-standard marking, and that the sidecar's configuration rebuilds the same
  M, N<sub>RB</sub> and frame structure.
- **Peak location.** The peak must not lie in a shaping region
  (`freePeakOverDb` at most 0.1 dB).
- **Spectrum.** Power beyond the channel edge, and in the idle pad.
- **Data-aided receiver.** The file is resampled to the generation rate,
  demodulated to the delay-Doppler domain with
  [papr_otfs_demod.m](../../../Code/OTFS/papr_otfs_demod.m), and compared with
  the grids regenerated from the sidecar seed. Data EVM must be below −60 dB,
  with no hard-decision symbol errors. The pilot must be at its bin with its
  energy, and the guard empty.
- **Pilot pinning.** `pilotPinned` and `pilotOnlyPeakDb` are recomputed and
  must match the sidecar.
- **PAPR.** Re-measured on the file at 4×; must equal the sidecar's `paprDb`
  within 0.02 dB.

All 324 files passed ([validate_otfs.csv](validate_otfs.csv)):

| Check | Worst case |
| --- | --- |
| Hard-decision symbol errors | 0 of 53,310,018 |
| Data EVM against the regenerated grids | −128.7 dB (5 MHz); −136 to −153 dB at wider channels |
| Pilot energy error; power left in the guard | 6 × 10<sup>−8</sup> dB; −147 dB below a data bin |
| `pilotPinned` and `pilotOnlyPeakDb` recomputed against the sidecar | 324 / 324 |
| File PAPR against its target median, at 4× | 0.050 dB |
| PAPR re-measured on the file against the sidecar | 3 × 10<sup>−7</sup> dB |
| Peak location (`freePeakOverDb`) | +0.069 dB in one file (N = 4, 64QAM, no pilot, 100 MHz / 30 kHz); at most −0.03 dB in the other 323 |
| Power beyond the channel edge | −153.6 dBc |
| Declared sample rate error | 0 ppm |

The EVM floor is far below the 5G NR files' (−84 to −127 dB): OTFS has no
coding, so the receiver compares symbols directly, and the transmit shaping
leaves the samples a receiver reads untouched.

The idle pad starts with the last frame fading out over half the frame's
cyclic prefix, as in the 5G NR files. Averaged over the pad, that fade reads
12–18 dB below the burst, and 5–15 dB at 400 MHz, where the pad is only
15.6 µs. The pad can be long: a burst holds only whole frames, so at
100 MHz / 30 kHz with N = 32, where one frame lasts 1.14 ms, each file is one
frame followed by 0.99 ms of pad. Measure average power over the burst, not
the whole file. The sidecar's `burstSamples` and `padSamples` give the split.

To repeat it: `matlab -batch "addpath('Code/OTFS'); validate_otfs"`.

## Demodulating a file

[papr_otfs_demod.m](../../../Code/OTFS/papr_otfs_demod.m) is the receiver the
files are defined against. Rebuild the configuration with
`papr_otfs_config(bandwidthMHz, scsKHz, dopplerBinsN, modulation, pilotShare, 4)`,
the frame map with `papr_otfs_map(info, frames, 0)`, and the transmitted grid
of frame f (0-based) with `papr_otfs_grid(info, seed, f)`. The data have no
coding and no CRC, so an analyzer can measure EVM against these grids but has
no checksum to confirm a decode.

## Reproducing the files

```
matlab -batch "run('Code/OTFS/gen_papr_otfs_targets.m')"   % targets (several hours for all channels)
matlab -batch "addpath('Code/OTFS'); run_otfs_all"         % files; skips files already present
matlab -batch "addpath('Code/OTFS'); validate_otfs"        % validation; writes validate_otfs.csv here
```

Both scripts take filters through `PAPR_TARGET_*` and `PAPR_ALL_*` environment
variables (see the headers of
[gen_papr_otfs_targets.m](../../../Code/OTFS/gen_papr_otfs_targets.m) and
[run_otfs_all.m](../../../Code/OTFS/run_otfs_all.m)). They need MATLAB with 5G
Toolbox (NR numerology) and Communications Toolbox; Parallel Computing Toolbox
speeds up the target sweep.

## Not included

- **Low-PAPR pilots.** Zadoff-Chu or superimposed pilots that avoid the
  impulse [6], [7].
- **DFT-spread OTFS**, which spreads the data across the Doppler axis to lower
  the PAPR further [9].
- **Other pulses.** Only the rectangular pulse is used. Smoother pulses change
  both the PAPR [3], [9] and the spectrum.
- **Zak-OTFS**, the formulation of [10], which is defined directly in the
  delay-Doppler domain rather than on top of an OFDM modulator.

## References

[1] R. Hadani, S. Rakib, M. Tsatsanis, A. Monk, A. J. Goldsmith, A. F. Molisch, and R. Calderbank, "Orthogonal time frequency space modulation," in *Proc. IEEE Wireless Commun. Netw. Conf. (WCNC)*, 2017, pp. 1–6, doi: [10.1109/WCNC.2017.7925924](https://doi.org/10.1109/WCNC.2017.7925924).

[2] Z. Wei, W. Yuan, S. Li, J. Yuan, G. Bharatula, R. Hadani, and L. Hanzo, "Orthogonal time-frequency space modulation: A promising next-generation waveform," *IEEE Wireless Commun.*, vol. 28, no. 4, pp. 136–144, Aug. 2021, doi: [10.1109/MWC.001.2000408](https://doi.org/10.1109/MWC.001.2000408).

[3] G. D. Surabhi, R. M. Augustine, and A. Chockalingam, "Peak-to-average power ratio of OTFS modulation," *IEEE Commun. Lett.*, vol. 23, no. 6, pp. 999–1002, Jun. 2019, doi: [10.1109/LCOMM.2019.2914042](https://doi.org/10.1109/LCOMM.2019.2914042).

[4] P. Raviteja, Y. Hong, E. Viterbo, and E. Biglieri, "Practical pulse-shaping waveforms for reduced-cyclic-prefix OTFS," *IEEE Trans. Veh. Technol.*, vol. 68, no. 1, pp. 957–961, Jan. 2019, doi: [10.1109/TVT.2018.2878891](https://doi.org/10.1109/TVT.2018.2878891).

[5] P. Raviteja, K. T. Phan, and Y. Hong, "Embedded pilot-aided channel estimation for OTFS in delay–Doppler channels," *IEEE Trans. Veh. Technol.*, vol. 68, no. 5, pp. 4906–4917, May 2019, doi: [10.1109/TVT.2019.2906357](https://doi.org/10.1109/TVT.2019.2906357).

[6] T. Ma, Y. Xu, X. Ou, H. Li, D. He, and W. Zhang, "Low-PAPR pilot arrangement and iterative channel estimation for OTFS," *IEEE Trans. Wireless Commun.*, vol. 24, no. 12, pp. 9945–9961, Dec. 2025, doi: [10.1109/TWC.2025.3575843](https://doi.org/10.1109/TWC.2025.3575843).

[7] D. Bergamasco, F. Clazzer, A. Munari, and P. Casari, "A low-PAPR pilot design and optimization for OTFS modulation," in *Proc. IEEE Int. Conf. Commun. (ICC)*, 2025, pp. 976–982, doi: [10.1109/ICC52391.2025.11160918](https://doi.org/10.1109/ICC52391.2025.11160918).

[8] S. Kumari, H. B. Mishra, and S. Mukhopadhyay, "Peak-to-average power ratio analysis for embedded pilot and superimposed pilot aided OTFS waveform," in *Proc. IEEE Guwahati Subsection Conf. (GCON)*, 2023, pp. 1–6, doi: [10.1109/GCON58516.2023.10183560](https://doi.org/10.1109/GCON58516.2023.10183560).

[9] J. Zhu, S. Pungayil Sasindran, and A. Farhang, "PAPR of DFT-s-OTFS with pulse shaping," *IEEE Commun. Lett.*, vol. 30, pp. 512–516, 2026, doi: [10.1109/LCOMM.2025.3643648](https://doi.org/10.1109/LCOMM.2025.3643648).

[10] S. K. Mohammed, R. Hadani, A. Chockalingam, and R. Calderbank, "OTFS—A mathematical foundation for communication and radar sensing in the delay-Doppler domain," *IEEE BITS Inf. Theory Mag.*, vol. 2, no. 2, pp. 36–55, Nov. 2022, doi: [10.1109/MBITS.2022.3216536](https://doi.org/10.1109/MBITS.2022.3216536).

For the effect of a nonlinear PA on OTFS bit error rate, see S. Sharma, A. Singh, K. Deka, and C. Adjih, "Impact of nonlinear power amplifier on BER performance of OTFS modulation," in *Proc. IEEE Int. Conf. Adv. Netw. Telecommun. Syst. (ANTS)*, 2023, pp. 627–632, doi: [10.1109/ANTS59832.2023.10469563](https://doi.org/10.1109/ANTS59832.2023.10469563).
