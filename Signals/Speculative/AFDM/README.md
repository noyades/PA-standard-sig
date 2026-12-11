# AFDM reference waveforms (non-standard)

**AFDM is not a standard.** No 3GPP or IEEE 802 specification defines an
Affine Frequency Division Multiplexing (AFDM) waveform, so every parameter of
these files is a choice made for this library, not a requirement taken from a
specification. Each choice is listed below and recorded in each file's
sidecar. Every sidecar carries `"standard": "AFDM (non-standard)"` and
`"nonStandard": true`. Quote these files as "AFDM on NR numerology, PA
Standard Signal Library", never as an AFDM standard waveform.

The files are in this folder and in the
[signal browser](https://noyades.github.io/PA-standard-sig/) under the
Speculative class, beside OTFS, where every file is shown with a
non-standard notice and, for pilot files, a note on what the pilot does to
its PAPR.

## Why AFDM

AFDM modulates data onto chirps rather than onto fixed subcarriers, through
the discrete affine Fourier transform (DAFT) [1]. Like OTFS it is studied as
a 6G candidate for high-mobility links. Unlike OTFS it keeps a
one-dimensional transform close to OFDM's. These files sit beside the
[OTFS files](../OTFS/README.md) on the same numerology, so the two candidates
can be compared on a PA against each other and against 5G NR.

## How the files are made

AFDM is built on 5G NR numerology, and everything downstream of the AFDM
modulator is the 5G pipeline unchanged: generation rate, transmit filter,
transmit shaping, PAPR definition, export rate, memory budget and file
format. The frame-layout, crossfade and shaping helpers are the OTFS ones,
with one AFDM symbol in place of an OTFS frame.

| Parameter | Value |
| --- | --- |
| Channels | The nine 5G NR channels of the library: 5, 10, 20 MHz at 15 kHz; 20, 50, 100 MHz at 30 kHz; 100, 200, 400 MHz at 120 kHz |
| Chirp subcarriers N | The NR subcarriers of the channel, 12 × N<sub>RB</sub> (e.g. 1272 at 20 MHz / 15 kHz) |
| Symbols | One AFDM symbol per NR OFDM symbol duration, 14 per slot |
| Transform | Critical-rate inverse DAFT s = Λ<sub>c1</sub><sup>H</sup> F<sup>H</sup> Λ<sub>c2</sub><sup>H</sup> x [1], band-limited onto the N NR subcarriers |
| c<sub>1</sub> | 3/(2N): q = 3, one Doppler bin plus a fractional-Doppler guard [1] |
| c<sub>2</sub> | √2/N, irrational as [1] recommends |
| Prefix | The NR cyclic prefix of each symbol. With N even and 2N·c<sub>1</sub> an integer, the chirp-periodic prefix of [1] is a plain cyclic prefix |
| Modulation | QPSK, 16QAM, 64QAM; Gray mapped, unit average power, uncoded |
| Pilot | Off, 1 % or 10 % of transmitted power: one DAFT-domain pilot at bin N/2 + 1 of every symbol [1] |
| Guard | Q zero bins each side of the pilot, Q = (l<sub>max</sub> + 1)·q − 1 [1], l<sub>max</sub> = the NR cyclic prefix in critical samples; 42–46 % of the symbol at every channel |
| Reference signals, coding | None. No DM-RS, no channel coding, no CRC |
| Generation and PAPR matching | 4× the NR nominal rate, burst PAPR over every sample (`full` mode) |
| Transmit filter | The 5G NR filter: passband to the edge of the occupied subcarriers, stopband at the channel edge |
| Export | 2× (600 MS/s cap: 400 MHz is exported at 1.22×), float32 interleaved I/Q, peak 1.0, 4 MB |

The guard is the costly choice. The rule of [1] sizes it for the delay
spread an NR cyclic prefix allows, and on NR numerology that blanks about
43 % of every symbol whenever a pilot is on. The pilot-off files carry data
on every bin.

Each file is one burst of whole symbols followed by a short idle pad that
fills the 4 MB exactly. As in every library family, memory is the hard limit
and the burst shortens to fit: 34 ms at 5 MHz, 8.5 ms at 20 MHz, and
0.87–1.06 ms at 200 and 400 MHz / 120 kHz.

### PAPR matching

Each file is drawn repeatedly with fresh random data until its burst PAPR at
4× lies within 0.05 dB of a target, the same tolerance as the 5G, WiFi and
OTFS files. The targets are in
[Code/AFDM/papr_afdm_targets.csv](../../../Code/AFDM/papr_afdm_targets.csv):
bursts of 8 ms per configuration, 300 of them up to 50 MHz and 240, 120 and
80 at 100, 200 and 400 MHz. As for OTFS, the target is the **median** of the
burst PAPRs, so the two families are matched to the same statistic. For AFDM
the median and the mean differ by 0.002–0.09 dB. A burst is also rejected if
its peak lies in a shaping region (see [Transmit shaping](#transmit-shaping)).

## File names and sidecars

```
afdm_mod=<qpsk|16qam|64qam>_pilot=<0|1|10>_bw=<MHz>_scs=<kHz>_osf=<oversampling>_fs=<rate>MSps_<size>MB.bin
e.g. afdm_mod=qpsk_pilot=10_bw=20_scs=15_osf=2_fs=61.44MSps_4MB.bin
```

`pilot=` is the pilot's share of transmitted power in percent. Play each file
at its `fs=`. Each `.bin` has a `.json` sidecar beside it that holds every
parameter a receiver needs, including:

- `chirpSubcarriersN`, `c1`, `c2` (with `c1Definition`, `c2Definition`), `modulation`, `symbols`, `cpPatternAtGenerationRate`, `burstSamples`, `padSamples`
- `pilotShare`, `pilotIndex1Based`, `pilotEnergy`, `guardHalfWidthQ`, `guardLmax`, `guardBins`
- `paprDb` (the file's burst PAPR at 4×) and `targetMedianDb`, `targetMeanDb`, `targetStdDb`, `targetTrials`
- `seed` and `seedScheme`, from which the data of every symbol can be regenerated
- `pilotPinned` and `pilotOnlyPeakDb`, as for OTFS

## PAPR results

Burst PAPR at 4×, mean of the target trials, QPSK, next to the 5G NR uplink
files of the same channel (mean of their QPSK configurations, from
[Code/5G/papr_5g_targets.csv](../../../Code/5G/papr_5g_targets.csv)) and
OTFS at N = 8 without a pilot:

| Channel | 5G CP-OFDM, full file | 5G CP-OFDM, data field | 5G DFT-s-OFDM | OTFS N = 8 | AFDM, no pilot | AFDM, 1 % pilot | AFDM, 10 % pilot |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 5 MHz / 15 kHz | 11.0 | 10.77 | 7.6 | 10.0 | 10.75 | 10.69 | 10.66 |
| 10 MHz / 15 kHz | 11.2 | 11.06 | 7.8 | 10.3 | 11.10 | 11.04 | 11.01 |
| 20 MHz / 15 kHz | 11.5 | 11.31 | 7.9 | 10.5 | 11.30 | 11.30 | 11.19 |
| 20 MHz / 30 kHz | 11.4 | 11.29 | 7.9 | 10.5 | 11.29 | 11.26 | 11.16 |
| 50 MHz / 30 kHz | 11.7 | 11.59 | 8.0 | 10.7 | 11.63 | 11.56 | 11.47 |
| 100 MHz / 30 kHz | 12.0 | 11.80 | 8.2 | 10.9 | 11.81 | 11.79 | 11.73 |
| 100 MHz / 120 kHz | 11.9 | 11.79 | 8.2 | 10.9 | 11.80 | 11.75 | 11.69 |
| 200 MHz / 120 kHz | 12.2 | 11.99 | 8.3 | 11.1 | 12.04 | 11.96 | 11.89 |
| 400 MHz / 120 kHz | 12.3 | 12.19 | 8.4 | 11.3 | 12.27 | 12.18 | 12.07 |

All values in dB; every configuration is in the targets table.

**Without a pilot, AFDM has the PAPR of CP-OFDM.** Against the data field of
the 5G CP-OFDM uplink files it is within −0.04 to +0.08 dB at every channel
and modulation (mean +0.015 dB), inside the burst-to-burst spread of about
0.4 dB. It reads 0.07–0.20 dB below the full 5G files only because those
carry DM-RS symbols, which AFDM does not. At the critical rate the two chirps
change only phase, so the samples are statistically those of OFDM with
random data; neither c<sub>1</sub> nor c<sub>2</sub> moved the PAPR in the
prototype ([Code/AFDM/proto_afdm_papr.m](../../../Code/AFDM/proto_afdm_papr.m)).
AFDM sits 0.5–1.0 dB above OTFS at N = 8 and 2.0–3.9 dB above DFT-s-OFDM.

**The pilot barely moves the PAPR.** Against the pilot-off files, the median
burst PAPR changes by −0.11 to +0.01 dB with a 1 % pilot (it rises, by at
most 0.012 dB, in 3 of the 27 configurations) and falls by 0.03–0.19 dB with
a 10 % pilot. This is the opposite of OTFS, where a 10 % pilot sets the PAPR at
15–26 dB. A DAFT-domain pilot becomes a chirp in time, spread over the whole
symbol at constant envelope, not an impulse: alone it would peak 17.4 dB
(1 %) or 7.4 dB (10 %) below the burst's mean power (`pilotOnlyPeakDb`).
Adding a constant-envelope component tends to lower PAPR in proportion to the
power it takes from the data; at 1 % that is within the burst-to-burst spread. The peak lies in the pilot in none of the 81 files
(`pilotPinned` is false throughout), so every AFDM file, with or without a
pilot, characterizes AFDM rather than its pilot. Report the share with any
pilot-file result all the same: the guard removes 43 % of the data.

### Figures

[Figures/Speculative/AFDM](../../../Figures/Speculative/AFDM) has one figure
per channel and modulation, `afdm_PAPR_mod=<mod>_bw=<MHz>_scs=<kHz>.png`, with
AFDM at each pilot share against the 5G NR uplink CP-OFDM and DFT-s-OFDM
files and the OTFS N = 8 file without a pilot, of the same channel and
modulation.

- **Left: power CCDF of the published files.** Each file is interpolated to
  at least 8× and its idle pad removed, as the signal browser measures PAPR.
  The curve is the share of samples above each power level, and it ends at
  the file's PAPR.
- **Right: PAPR density across random bursts**: the burst PAPR of 80–300
  random bursts of 8 ms at 4× per curve, the statistic each file is matched
  to. Each curve's kernel width is set by Silverman's rule for that curve.

The figures are made by
[afdm_ccdf_figures.py](../../../Code/AFDM/afdm_ccdf_figures.py). The AFDM
burst samples come from
[gen_papr_afdm_burst_samples.m](../../../Code/AFDM/gen_papr_afdm_burst_samples.m),
the 5G and OTFS ones from the OTFS run
([gen_papr_otfs_burst_samples.m](../../../Code/OTFS/gen_papr_otfs_burst_samples.m)),
both separate runs of the same measurement as the targets.
`afdm_ccdf_summary.csv` beside the figures lists each plotted file and its
PAPR.

## Transmit shaping

The files use the library's transmit shaping (see the main
[README](../../../README.md#transmit-shaping-and-evm)): a power-complementary
crossfade and a least-squares band-limited fit confined to the first half of
each cyclic prefix, so a receiver reads the ideal waveform. AFDM has a prefix
on every symbol, as 5G NR does, so it has N times as many shaping regions as
an OTFS file. In the first batch the fit put a file's peak inside a shaping
region in 2 of 81 files (0.14 and 0.46 dB above the peak of the data
samples). The generator now discards any burst whose peak lies more than
0.05 dB above the data samples' peak in a shaping region, and those two
files were drawn again.

## Validation

There is no standard AFDM receiver, so the files are checked against the
library's own AFDM definition, not against an independent implementation.
This is weaker than the 5G NR and WiFi validation, where an independent
toolbox receiver decodes the files. Each file is checked by
[validate_afdm_file.m](../../../Code/AFDM/validate_afdm_file.m) on the bytes
a signal generator plays:

- **Integrity.** Length, sample format, peak of 1.0, declared sample rate,
  the non-standard marking, and that the sidecar's configuration rebuilds the
  same N, N<sub>RB</sub>, c<sub>1</sub>, c<sub>2</sub>, prefix pattern,
  symbol count and pilot energy.
- **Peak location.** The peak must not lie in a shaping region
  (`freePeakOverDb` at most 0.1 dB).
- **Spectrum.** Power beyond the channel edge, and in the idle pad.
- **Data-aided receiver.** The file is resampled to the generation rate,
  demodulated to the DAFT domain with
  [papr_afdm_demod.m](../../../Code/AFDM/papr_afdm_demod.m) (prefix removal,
  FFT, DAFT), and compared with the symbols regenerated from the sidecar
  seed. Data EVM must be below −60 dB, with no hard-decision symbol errors.
  The pilot must be at its bin with its magnitude (within 0.1 dB in every
  symbol) and its energy (within 0.01 dB on average), and the guard empty.
- **Pilot pinning.** `pilotPinned` and `pilotOnlyPeakDb` are recomputed and
  must match the sidecar.
- **PAPR.** Re-measured on the file at 4×; must equal the sidecar's `paprDb`
  within 0.02 dB.

All 81 files passed ([validate_afdm.csv](validate_afdm.csv)):

| Check | Worst case |
| --- | --- |
| Hard-decision symbol errors | 0 of 10,623,672 |
| Data EVM against the regenerated symbols | −95.7 dB (5 MHz); −104 to −137 dB at wider channels |
| Pilot energy error; power left in the guard | 1.2 × 10<sup>−5</sup> dB; −97 dB below a data bin |
| `pilotPinned` and `pilotOnlyPeakDb` recomputed against the sidecar | 81 / 81 |
| File PAPR against its target median, at 4× | 0.050 dB |
| PAPR re-measured on the file against the sidecar | 3 × 10<sup>−7</sup> dB |
| Peak location (`freePeakOverDb`) | −0.19 dB |
| Power beyond the channel edge | −153.6 dBc |
| Declared sample rate error | 0 ppm |

The pilot check first looked for the pilot as the strongest bin of each
symbol. At a 1 % share on the narrowest channel the pilot carries 1.65 times
a data symbol's average energy, less than a 16QAM (1.8) or 64QAM (2.33)
corner point, so that test failed on two correct files. It now checks the
pilot's magnitude at its known bin.

The idle pad starts with the last symbol fading out over half its prefix,
as in the 5G NR and OTFS files. Averaged over the pad, that fade reads 12–20 dB
below the burst. Measure average power over the burst, not the whole file.
The sidecar's `burstSamples` and `padSamples` give the split.

To repeat it: `matlab -batch "addpath('Code/AFDM'); validate_afdm"`.

## Demodulating a file

[papr_afdm_demod.m](../../../Code/AFDM/papr_afdm_demod.m) is the receiver the
files are defined against. Rebuild the configuration with
`papr_afdm_config(bandwidthMHz, scsKHz, modulation, pilotShare, 4)`, the
symbol map with `papr_otfs_map(info, symbols, 0)` (one AFDM symbol per
frame), and the DAFT-domain symbols of symbol t (0-based) with
`papr_afdm_grid(info, seed, t)`. The data have no coding and no CRC, so an
analyzer can measure EVM against these symbols but has no checksum to
confirm a decode.

## Reproducing the files

```
matlab -batch "run('Code/AFDM/gen_papr_afdm_targets.m')"   % targets (several hours for all channels)
matlab -batch "addpath('Code/AFDM'); run_afdm_all"         % files; skips files already present
matlab -batch "addpath('Code/AFDM'); validate_afdm"        % validation; writes validate_afdm.csv here
```

The scripts take filters through `PAPR_TARGET_*` and `PAPR_ALL_*`
environment variables (see the headers of
[gen_papr_afdm_targets.m](../../../Code/AFDM/gen_papr_afdm_targets.m) and
[run_afdm_all.m](../../../Code/AFDM/run_afdm_all.m)). They need MATLAB with
5G Toolbox (NR numerology) and Communications Toolbox, and the OTFS helpers
in [Code/OTFS](../../../Code/OTFS); Parallel Computing Toolbox speeds up the
target sweep.

## Not included

- **Other c<sub>1</sub> and c<sub>2</sub>.** The prototype found no PAPR
  change with q = 1, 3 or 13, or with c<sub>2</sub> = 0, so only q = 3 and
  c<sub>2</sub> = √2/N are published.
- **DFT-spread or precoded AFDM**, which would lower the PAPR towards
  DFT-s-OFDM's.
- **Smaller pilot guards.** The guard rule of [1] for the full NR cyclic
  prefix is used as is.

## References

[1] A. Bemani, N. Ksairi, and M. Kountouris, "Affine frequency division multiplexing for next generation wireless communications," *IEEE Trans. Wireless Commun.*, vol. 22, no. 11, pp. 8214–8229, Nov. 2023, doi: [10.1109/TWC.2023.3260906](https://doi.org/10.1109/TWC.2023.3260906).

For OTFS, and the references on OTFS PAPR and pilots, see the
[OTFS README](../OTFS/README.md#references).
