# PA Standard Signal Library

[![Paper DOI](https://img.shields.io/badge/IEEE%20SSC%20Magazine-10.1109%2FMSSC.2026.3724620-blue)](https://doi.org/10.1109/MSSC.2026.3724620)
[![Preprint DOI](https://zenodo.org/badge/DOI/10.5281/zenodo.22048739.svg)](https://doi.org/10.5281/zenodo.22048739)
[![Dataset DOI](https://zenodo.org/badge/DOI/10.5281/zenodo.24826973.svg)](https://doi.org/10.5281/zenodo.24826973)
[![Signal Browser](https://img.shields.io/badge/Signal%20Browser-open-brightgreen)](https://noyades.github.io/PA-standard-sig/)


A community-oriented library of standard RF test signals for vector signal generators, intended to support more consistent and meaningful power amplifier (PA) comparisons.

## Interactive Signal Browser

**[Open the Signal Browser → noyades.github.io/PA-standard-sig](https://noyades.github.io/PA-standard-sig/)**

The quickest way to find a waveform is the signal browser. Filter the library, then download the file you need along with the sample rate it must be played at. You do not need to clone the repository, which is about 14 GB.

- Multi-carrier WiFi and 5G NR selections using standard (including 5G downlink, CP-OFDM uplink and DFT-s-OFDM uplink), MCS, bandwidth (with subcarrier spacing for 5G), and file size
- Single-carrier QAM selections using modulation order, roll-off, sequence length, and PAPR variant (average or max)
- Speculative (non-standard) OTFS and AFDM selections using channel, Doppler bins N (OTFS), modulation, and pilot share, each shown with a non-standard notice (see [Speculative waveforms: OTFS](#speculative-waveforms-non-standard-otfs) and [AFDM](#speculative-waveforms-non-standard-afdm))
- Direct links to downloadable signal files, with the sample rate each file must be played at
- Inline previews of associated plots when present
- Per-file PAPR statistics and demodulation notes (see [What the browser reports per file](#what-the-browser-reports-per-file))

The site also has short guides:

- [Using the files](https://noyades.github.io/PA-standard-sig/guide.html): file format, sample rates, loading in MATLAB or Python, and playback on a signal generator
- [How PAPR is measured](https://noyades.github.io/PA-standard-sig/papr.html): the definition behind the per-file figures
- [Contributing](https://noyades.github.io/PA-standard-sig/contributing.html): offering a waveform and what happens after you submit

### Generate a signal

**[Generate a Signal → noyades.github.io/PA-standard-sig/generate.html](https://noyades.github.io/PA-standard-sig/generate.html)**

The Generate page makes a single-carrier QAM loop in your browser, at a PAPR you choose or at a stated rarity: the PAPR exceeded by only 1 random loop in 100, 1,000 or 10,000 of that configuration, measured in [sc_papr_tails.csv](Code/SC/sc_papr_tails.csv). Such loops stress a PA with the rare peaks that the library's typical-PAPR files do not. The library stores only the signal's recipe, which regenerates the same bytes, under a permanent ID you can cite; see [registry/README.md](registry/README.md).

**WiFi and 5G NR on request.** WiFi and 5G NR signals are made by MATLAB's WLAN and 5G Toolboxes, which cannot run in a browser, so they are requested instead. The page's [request section](https://noyades.github.io/PA-standard-sig/generate.html#request) lists every configuration the library has measured: 947 of them (173 WiFi, 774 5G NR), each at 4 or 8 MB. Pick one and a PAPR target, either the library's mean for that configuration or a value in dB within the range the page shows, and the page opens a prefilled GitHub issue. A GitHub Actions workflow then searches seeds with the library's own generator and checks the file with the validator used for the published files. It regenerates the file from its seed in the same run, then replies on the issue with the file and its recipe ID. Requests from people outside the project run once a maintainer approves them. A WiFi or NR file can differ between machines in the last bit of a float32 sample, so its ID pins the configuration, seed, generator commit and MATLAB release, and the file's SHA-256 is recorded as a checksum only. Rarity targets are offered for single-carrier loops only so far.

**Measuring a rare-peak signal.** Measure around the peak, not over the whole file. A rare-peak loop differs from a typical one only near its largest peak. EVM or ACLR averaged over the whole loop dilutes the error there among all the other symbols. For example, suppose the 10 symbols around the peak of a 1,000-symbol loop reach −25 dB EVM while the rest stay at −40 dB. The whole-loop EVM is still −38.8 dB, as if the peak were harmless. Instead:

- **Find the peak.** Every generated loop is scaled so its largest sample has magnitude 1, so the peak is the sample with the largest |x|. Align the captured output with the file before measuring.
- **Measure in a window around it.** Report the EVM of the few symbols either side of the peak (the RRC pulse spreads one peak over several symbols) and the gain compression at the peak sample itself, next to the same figures for the whole loop.
- **Measure the recovery.** Report the error of the symbols just after the peak, compared with symbols far from it. A PA with memory effects (bias-network droop, charge trapping) can stay degraded after the peak has passed, and DPD trained on typical signals may not correct it.
- **State the conditions.** Deployed transmitters commonly apply crest-factor reduction (CFR), clipping peaks to about 7–8 dB PAPR, so these loops will not reach a PA there. They are validation signals for a PA, or a PA with DPD, measured without CFR. Say so when reporting results.

**Browser support.** The page is tested in Microsoft Edge (Chromium, V8), Firefox (SpiderMonkey) and WebKit (JavaScriptCore) by [scripts/test_generate_page.py](scripts/test_generate_page.py), and its generator in Node.js. In all three browsers the library's seed regenerates a published SC file byte for byte, and a 1M-symbol search gives the same recipe ID. The generator is built to produce identical bytes in every engine: it uses only exactly rounded arithmetic on the signal path, not the engine's own `sin`, `cos` or `log`. Safari itself has not been tested: WebKit was tested on Windows, which is Safari's engine but not the browser. A difference would not go unnoticed: regenerating a recipe checks the file against its recorded SHA-256, and registration regenerates the file independently in Node.js.

Site source: [docs/](docs)

## Citation

This library accompanies the following article. If you use the waveforms, please cite it, along with the dataset DOI below:

> J. S. Walling, G. Venturini, B. Jamadi, J. Lee, and P. Reynaert, "Leveling the Peak: Standard Waveforms for Consistent PA Benchmarking," *IEEE Solid-State Circuits Magazine*, vol. 18, no. 4, pp. 69–78, 2026, doi: [10.1109/MSSC.2026.3724620](https://doi.org/10.1109/MSSC.2026.3724620).

```bibtex
@article{walling2026leveling,
  author  = {Walling, Jeffrey S. and Venturini, Giacomo and Jamadi, Behdad and Lee, Jungmin and Reynaert, Patrick},
  title   = {Leveling the Peak: Standard Waveforms for Consistent {PA} Benchmarking},
  journal = {IEEE Solid-State Circuits Magazine},
  volume  = {18},
  number  = {4},
  pages   = {69--78},
  year    = {2026},
  doi     = {10.1109/MSSC.2026.3724620}
}
```

A preprint is archived at [doi:10.5281/zenodo.22048739](https://doi.org/10.5281/zenodo.22048739).

The signal repository itself is archived on Zenodo at [doi:10.5281/zenodo.24826973](https://doi.org/10.5281/zenodo.24826973). If you use the waveforms, please cite the dataset as well as the article:

> J. S. Walling, G. Venturini, B. Jamadi, J. Lee, P. Reynaert, T. S. Cousik, and R. Rangaraj, "PA Standard Signal Library," Zenodo, 2026, doi: [10.5281/zenodo.24826973](https://doi.org/10.5281/zenodo.24826973).

```bibtex
@misc{walling2026pasignals,
  author    = {Walling, Jeffrey S. and Venturini, Giacomo and Jamadi, Behdad and Lee, Jungmin and Reynaert, Patrick and Cousik, Tarun Suman and Rangaraj, Rohit},
  title     = {{PA} Standard Signal Library},
  publisher = {Zenodo},
  year      = {2026},
  doi       = {10.5281/zenodo.24826973}
}
```

Machine-readable citation metadata is in [CITATION.cff](CITATION.cff), which GitHub shows as "Cite this repository".

## Purpose

Different test waveforms can produce very different PA behavior, which makes cross-study comparisons difficult. This repository provides curated, reusable signal sets and associated statistics so researchers and engineers can benchmark PAs with common references.

## What This Repository Provides

1. Standard signal sets for PA testing.
2. Per-signal-type PAPR distribution statistics.
3. Practical waveform selections that preserve target statistical behavior while staying usable on typical signal generators.

## Signal Types

### Multi-Carrier (MC)

Multi-Carrier (MC) modulation formats, such as orthogonal frequency division multiplexing (OFDM), are standard at lower frequencies (e.g., sub-6 GHz) for base stations and WiFi systems. In OFDM, the signal is split into multiple tightly packed frequency-domain subcarriers, structured so that the peak of one subcarrier overlaps with the nulls of its adjacent subcarriers.  

Because an OFDM signal acts as a collection of single-carrier signals transmitted in parallel, the subcarriers can constructively or destructively interfere with one another. This interference leads to massive peaks and nulls in the time domain, which intrinsically generates a high peak-to-average power ratio (PAPR). Unlike single-carrier (SC) signals—where PAPR is largely dictated by the modulation type, pulse shaping filter, and sequence length—the PAPR in MC signals is fundamentally driven by the number of subcarriers and the specific modulation applied to each.  

Because the mathematical analysis of these dynamics exceeds the scope of the main magazine article, we provide the detailed statistical breakdown here. To assist with standardized benchmarking of these complex signals, this repository includes comprehensive statistical data for each Modulation and Coding Scheme (MCS) across common standards (e.g., IEEE 802.11N/AC/AX/BE and 5G-NR). For each MCS, we provide:

- Probability Density Functions (PDFs): Illustrating the distribution of the signal envelope and phase to help visualize MC signal dynamics.
- Complementary Cumulative Distribution Functions (CCDFs): Quantifying the precise probability of the signal exceeding specific PAPR thresholds for rigorous PA evaluation.

For multi-carrier signals, this repository includes waveforms selected to match the global mean PAPR at two practical file sizes:

- 4 MB
- 8 MB

MC files are provided in binary format with:

- 32-bit I data per sample
- 32-bit Q data per sample

MC signals are oversampled by 2x, capped at a 600 MS/s ARB clock for the widest bandwidths (see [WiFi Generation Methodology](#wifi-generation-methodology)). Example:

- A 20 MHz signal is sampled at 40 MHz.
- A 320 MHz signal is sampled at 600 MHz (1.875x).

Files generated before this change were oversampled by 4x; the `osf=` field in the file name gives the rate.

MC file names follow a `key=value` convention, so a downloaded file keeps its description:

```
wifi<N>_mcs=<mcs>_bw=<MHz>_osf=<oversampling>_<size>MB.bin
5g_<dl|ul_cpofdm|ul_dftsofdm>_mcs=<mcs>_bw=<MHz>_scs=<kHz>_osf=<oversampling>_fs=<rate>MSps_<size>MB.bin
e.g. wifi7_mcs=13_bw=320_osf=1.875_8MB.bin
```

5G NR names also carry `fs=`, because the NR sample rate is Nfft × SCS × osf rather than bandwidth × osf; each 5G file has a `.json` sidecar with its full configuration. The guard interval is fixed per standard and is not in the name:

| Standard | Guard interval | LTF |
| --- | --- | --- |
| 802.11n (HT), 802.11ac (VHT) | 0.8 µs (long GI) | — |
| 802.11ax (HE), 802.11be (EHT) | 3.2 µs | 4x HE-LTF / EHT-LTF |

WiFi 4 files were published before November 2026 with a `GI=Long` field (e.g. `wifi4_mcs=0_bw=20_GI=Long_osf=2_4MB.bin`). [wifi4_rename_map.csv](Signals/Multi%20Carrier/WiFi/wifi4_rename_map.csv) maps each old path to its new one.

#### Before demodulating a 5G NR file

None of the following changes a file's PAPR or how a PA responds to it. They matter if you put the file on a signal analyzer and decode it, and the browser repeats the relevant ones for each file.

- **HARQ retransmissions.** Each transport block is sent in four consecutive slots, at redundancy versions 0, 2, 3 and 1. New data starts every fourth slot; the slots in between carry the same block coded differently. Set the analyzer's redundancy-version sequence to `0 2 3 1` with one HARQ process.
- **Downlink limited-buffer rate matching.** Downlink files use limited-buffer rate matching as MATLAB's 5G Toolbox computes it. The toolbox counts the code blocks C in TS 38.212 §5.4.2.1 on the reference LBRM block size; reading C as the code-block count of the block actually sent gives a different buffer for about half the downlink transport blocks. An analyzer using the second reading decodes the first transmission but fails on the retransmission slots. Uplink files do not use limited-buffer rate matching.
- **High code rate in the SS-block slot (downlink, top MCS).** PDSCH is rate-matched around the SS block, which shrinks that slot. In 32 of the 522 downlink files (16 bandwidth/SCS/MCS combinations, all at MCS 24 or above), the first transmission in the SS-block slot exceeds code rate 0.95, which TS 38.214 does not require a UE to decode; in 20 of them it exceeds 1.0, so that slot cannot carry the block on its own. An analyzer that decodes slot by slot reports a CRC failure there; a HARQ-combining receiver decodes the block from its retransmissions. [5g_first_tx_rate.csv](Validation/5g_first_tx_rate.csv) lists the worst first-transmission rate for every downlink configuration.
- **The idle pad starts with a fade-out.** Each file ends with a short pad that fills the memory size exactly. Its first half cyclic prefix (0.3–2.3 µs, depending on the subcarrier spacing) carries the last symbol fading out on a raised cosine, as 802.11 symbol windowing does (see [Transmit shaping and EVM](#transmit-shaping-and-evm)). Averaged over a pad of only tens of microseconds, that fade reads 15–37 dB below the burst (the `padDb` column of [5g_dl_validation.csv](Validation/5g_dl_validation.csv)). The rest of the pad is quiet: 80–139 dB below the burst on average, with its loudest sample 61–94 dB down. Uplink files made before the transmit shaping, which are being replaced, have no fade-out; instead, filter ringing fills their pad 30–55 dB below the burst.

#### WiFi Generation Methodology

The WiFi signal generators ([Code/WiFi](Code/WiFi)) target two things simultaneously for every standard/MCS/bandwidth combination:

1. **A specific mean PAPR.** Each generator repeatedly generates a fresh burst (random bits, random scrambler seed) and measures its PAPR until it lands within a tolerance of a pre-computed target (default `0.05 dB`). Targets are the mean/std of the data-field PAPR measured across many trials and are stored in [papr_targets.csv](Code/WiFi/papr_targets.csv) (regenerated by `gen_papr_targets.m`).
2. **Uniform airtime across MCS/bandwidth.** Because higher MCS indices carry more bits per symbol, a fixed `APEPLength` would make packet duration vary wildly by MCS. To keep airtime comparable:
   - **802.11n (HT) / 802.11ac (VHT):** `APEPLength` is scaled per-MCS/bandwidth so every packet targets ~1.5 ms of airtime (`target_packet_duration_sec`), clipped to the standard's max PSDU length.
   - **802.11ax (HE) / 802.11be (EHT):** `APEPLength` is instead chosen so every packet spans a fixed number of OFDM data symbols (default 300, `PAPR_GEN_SYMBOLS`), which keeps airtime uniform without depending on an approximate bitrate table.

Every exported file (WiFi and 5G NR) is then made suitable for PA linearity measurements and looped playback:

- **Transmit filtering.** The OFDM generators only window symbol edges, which leaves the file's own sidelobes at about -35 dBc in the adjacent channel. [papr_loop_filter.m](Code/WiFi/papr_loop_filter.m) applies a raised-cosine mask that is flat across the occupied subcarriers and zero from the channel edge on, pushing the file's ACLR below -125 dBc.
- **Glitch-free looping.** The mask is applied to the whole file, idle padding included, in the DFT domain, so the waveform is filtered as one period of a periodic signal and stays band-limited where the generator wraps from the last sample to the first.
- **Peak-normalized.** Samples are float32 interleaved I,Q scaled to a peak magnitude of 1.0, so an import that treats ±1 as full scale cannot clip them.
- **2x export rate.** Signals are generated and PAPR-matched at 4x (the rate the PAPR targets were measured at), then resampled exactly in the DFT domain to 2x the native rate, so they play on generators with modest ARB clocks. The signal generator's ARB interpolates up to its DAC rate itself. Very wide signals are capped at an ARB clock of 600 MS/s (`PAPR_MAX_FS_MHZ`), e.g. 320 MHz EHT exports at 1.875x. The factor and cap are overridable (`PAPR_EXPORT_OSF`, `PAPR_MAX_FS_MHZ`) and the export rate is in each file name (`osf=`).

PAPR matching is done on the filtered burst at 4x, so the matched value is the analog PAPR of the exported file; the file's own samples can read a few tenths of a dB lower because they miss peaks between samples.

Representative mean/std PAPR values (MCS 0, data-field only) from `papr_targets.csv`:

| Standard | Bandwidth | Mean PAPR (dB) | Std (dB) | Airtime target |
| --- | --- | --- | --- | --- |
| 802.11n (HT) | 20 MHz | 11.74 | 0.59 | ~1.5 ms/packet |
| 802.11n (HT) | 40 MHz | 11.77 | 0.49 | ~1.5 ms/packet |
| 802.11ac (VHT) | 20 MHz | 11.67 | 0.56 | ~1.5 ms/packet |
| 802.11ac (VHT) | 40 MHz | 11.80 | 0.45 | ~1.5 ms/packet |
| 802.11ac (VHT) | 80 MHz | 12.16 | 0.54 | ~1.5 ms/packet |
| 802.11ac (VHT) | 160 MHz | 12.34 | 0.52 | ~1.5 ms/packet |
| 802.11ax (HE) | 20 MHz | 11.55 | 0.55 | 300 data symbols/packet |
| 802.11ax (HE) | 40 MHz | 11.71 | 0.47 | 300 data symbols/packet |
| 802.11ax (HE) | 80 MHz | 11.89 | 0.45 | 300 data symbols/packet |
| 802.11ax (HE) | 160 MHz | 12.12 | 0.44 | 300 data symbols/packet |
| 802.11be (EHT) | 20 MHz | 11.56 | 0.55 | 300 data symbols/packet |
| 802.11be (EHT) | 40 MHz | 11.72 | 0.51 | 300 data symbols/packet |
| 802.11be (EHT) | 80 MHz | 11.89 | 0.51 | 300 data symbols/packet |
| 802.11be (EHT) | 160 MHz | 12.12 | 0.47 | 300 data symbols/packet |
| 802.11be (EHT) | 320 MHz | 12.30 | 0.57 | 300 data symbols/packet |

See [papr_targets.csv](Code/WiFi/papr_targets.csv) for the full per-MCS/bandwidth table across all standards.

### Single-Carrier QAM (SC)

For single-carrier QAM, the RRC filter and the waveform duration strongly impact the PAPR. Long SC signals (greater than 1M symbols) show relatively tight PAPR distributions, but those durations may not fit on all signal generators.

To address this, we provide SC waveforms for multiple sequence lengths. For each modulation order, RRC roll-off factor, and sequence length two waveforms are provided: one with the average PAPR for the given length (`papr=avg`), and one with the PAPR equivalent to the one of a 1M symbols waveform (`papr=max`).

SC file names follow the same `key=value` convention as the WiFi and 5G NR files, so a downloaded file keeps its full description:

```
sc_<order>qam_<filter>_alpha=<roll-off>_sym=<length>_osf=<oversampling>_papr=<avg|max>.bin
e.g. sc_4096qam_rrc_alpha=0.45_sym=1M_osf=4_papr=avg.bin
```

Each SC file is one period of a seamless loop. [pa_sc_loop.m](Code/SC/pa_sc_loop.m) places the symbols on a grid of `sym × osf` samples and applies the exact root-raised-cosine spectrum in the frequency domain, so the file is band-limited exactly to (1 + α)/2 of the symbol rate, with no jump where a generator wraps it and no truncated-filter sidelobes. The `papr=avg` and `papr=max` targets are the mean PAPR of random loops of that length and of 1M-symbol loops, recomputed for this pulse shape in [sc_papr_targets.csv](Code/SC/sc_papr_targets.csv). Samples are float32 interleaved I,Q, peak-normalized to 1.0. The files published before December 2026 were cut from a linearly filtered stream with a truncated RRC; played as a loop, their wrap put 25–50 dBc of energy outside the channel and lifted the PAPR of five 100-symbol files by 0.1–0.6 dB.

SC files have no fixed sample rate; the symbol rate is the generator's sample rate divided by `osf`. The `_properties.csv`, `_properties.mat` and `_constellation.png` files beside each waveform share its name. Files published before October 2026 were named `<order>-QAM_PAPR_{average,max}.bin`; [sc_rename_map.csv](Signals/Single%20Carrier/sc_rename_map.csv) maps every old path to its new one.

### Speculative waveforms (non-standard): OTFS

Orthogonal Time Frequency Space (OTFS) is a 6G candidate for high-mobility links. Its PAPR grows with the number of Doppler bins rather than the number of subcarriers (G. D. Surabhi, R. M. Augustine, and A. Chockalingam, "Peak-to-average power ratio of OTFS modulation," *IEEE Commun. Lett.*, vol. 23, no. 6, pp. 999–1002, 2019, doi: [10.1109/LCOMM.2019.2914042](https://doi.org/10.1109/LCOMM.2019.2914042)). **No standard defines OTFS**, so these files are kept apart from the 3GPP and IEEE families, in [Signals/Speculative/OTFS](Signals/Speculative/OTFS), and every sidecar is marked `"nonStandard": true`. Every parameter is the library's choice and is stated in [the OTFS README](Signals/Speculative/OTFS/README.md), which also gives the references.

The 324 files cover the nine 5G NR channels × N = 4, 8, 16, 32 Doppler bins × QPSK, 16QAM, 64QAM × an embedded pilot at 0, 1 % or 10 % of transmitted power. They are built on NR numerology and run through the 5G pipeline unchanged, so each lines up against the 5G CP-OFDM and DFT-s-OFDM files of the same channel:

```
otfs_N=<N>_mod=<mod>_pilot=<percent>_bw=<MHz>_scs=<kHz>_osf=<oversampling>_fs=<rate>MSps_<size>MB.bin
e.g. otfs_N=8_mod=qpsk_pilot=0_bw=20_scs=15_osf=2_fs=61.44MSps_4MB.bin
```

Without a pilot, OTFS is 0.3–1.7 dB below CP-OFDM and well above DFT-s-OFDM. With a pilot, the pilot sets the PAPR: a 10 % pilot puts it 4–14 dB above CP-OFDM. Use the pilot-off files to characterize OTFS, and report the pilot share with any result measured on a pilot file. [Figures/Speculative/OTFS](Figures/Speculative/OTFS) holds a power CCDF and a burst-PAPR density for every channel and modulation, on shared axes with the 5G NR uplink files. The OTFS files are in the [signal browser](https://noyades.github.io/PA-standard-sig/) under the Speculative class, each with a non-standard notice.

### Speculative waveforms (non-standard): AFDM

Affine Frequency Division Multiplexing (AFDM) is the chirp-based alternative to OTFS for high-mobility links (A. Bemani, N. Ksairi, and M. Kountouris, "Affine frequency division multiplexing for next generation wireless communications," *IEEE Trans. Wireless Commun.*, vol. 22, no. 11, pp. 8214–8229, 2023, doi: [10.1109/TWC.2023.3260906](https://doi.org/10.1109/TWC.2023.3260906)). **No standard defines AFDM**, so, like OTFS, these files are kept in [Signals/Speculative/AFDM](Signals/Speculative/AFDM), every sidecar is marked `"nonStandard": true`, and every parameter is stated in [the AFDM README](Signals/Speculative/AFDM/README.md).

The 81 files cover the nine 5G NR channels × QPSK, 16QAM, 64QAM × an embedded pilot at 0, 1 % or 10 % of transmitted power, with one AFDM symbol per NR symbol and c<sub>1</sub> = 3/(2N), c<sub>2</sub> = √2/N. They run through the same 5G pipeline as the OTFS files:

```
afdm_mod=<mod>_pilot=<percent>_bw=<MHz>_scs=<kHz>_osf=<oversampling>_fs=<rate>MSps_<size>MB.bin
e.g. afdm_mod=qpsk_pilot=0_bw=20_scs=15_osf=2_fs=61.44MSps_4MB.bin
```

Without a pilot, AFDM has the PAPR of CP-OFDM: within −0.04 to +0.08 dB of the 5G CP-OFDM uplink data field at every channel and modulation, 0.5–1.0 dB above OTFS at N = 8. Unlike OTFS, the pilot does not set the PAPR: it becomes a constant-envelope chirp in time and moves the median burst PAPR by −0.19 to +0.01 dB. [Figures/Speculative/AFDM](Figures/Speculative/AFDM) holds a power CCDF and a burst-PAPR density for every channel and modulation, with AFDM at each pilot share, the 5G NR uplink files and OTFS on shared axes. The AFDM files are in the [signal browser](https://noyades.github.io/PA-standard-sig/) under the Speculative class, beside OTFS, each with a non-standard notice.

## PAPR Statistics

Rigorous PAPR distribution statistics are collected and provided on a per-signal-type basis. These statistics are intended to support:

- Fairer PA comparisons across labs and test setups
- Better understanding of waveform-dependent PA stress
- Repeatable benchmarking workflows

### What the browser reports per file

The browser leads with the PAPR the PA sees, and gives the data-field PAPR each
file was matched on beside it. The first two figures below are measured
directly from each published file by
[scripts/signal_analysis.py](scripts/signal_analysis.py):

- **PAPR** -- the PAPR the PA sees: `10*log10(peak power / mean power)` over
  the samples that carry signal, on the waveform as a generator plays it. The
  file is interpolated 4x (exact DFT interpolation of the loop), because at the
  export rate the stored samples miss peaks between samples: 0.16 dB on average,
  up to 0.9 dB for 2x files and 1.6 dB for the 400 MHz 5G NR files at 1.22x. The ratio on the stored samples is kept in the catalog as
  `paprSampled`. Inter-packet idle and the trailing pad are excluded; they are found
  rather than assumed, since a bare I/Q file does not describe its own packet
  layout. A run of at least 32 samples whose power is 70 dB or more below the
  file's peak is idle. The threshold is set below the peak rather than at
  zero because the transmit shaping band-limits the whole file, which leaves
  the gaps and pad with a residue far below the signal instead of exact zeros.
  Averaging the idle in would drag the denominator down and inflate the figure
  by a few tenths of a dB.
- **Mean packet PAPR** -- the same ratio computed inside each packet and
  averaged. It is only shown for a file that holds more than one packet; a
  long packet at a wide bandwidth fills the memory on its own, and averaging a
  single measurement with itself would dress it up as a distribution.

- **Data-field PAPR** -- for WiFi and 5G NR files, the same ratio over the data
  field alone at the 4x generation rate: the quantity each file was matched to
  the mean of its configuration on, within 0.05 dB, and the statistic in
  [Code/WiFi/papr_targets.csv](Code/WiFi/papr_targets.csv). It comes from each
  file's `.json` sidecar, written by the 5G NR generators and, for WiFi, by
  `validate_wifi('Sidecars', true)`, which re-measures it from the published
  bytes.

The two agree within 0.25 dB in WiFi 4, 5 and 6, where the data field holds the
peak and sets the average power. They differ, by the waveform and not by the
measurement, in two places. In WiFi 7 the EHT preamble's signal fields carry a
fixed peak 25-40 us into each packet, above every data sample by more than 1 dB
in 92 of 140 files and by up to 6.0 dB at 320 MHz (and by 0.75 dB, in VHT-SIG-A,
in the two WiFi 5 160 MHz MCS 2 files). In the 5G NR downlink the two PDCCH
symbols at the start of every slot sit about 10 dB below the rest, which lowers
the average power, so the PAPR the PA sees is 0.5-0.9 dB above the data-field
figure. In both cases the offset does not depend on the payload, so a
file matched to the mean data-field PAPR is also typical by the PAPR the PA
sees. Quote the PAPR when describing the file you measured with, and the
data-field PAPR when comparing with the statistics in the article. See
[How PAPR is measured](https://noyades.github.io/PA-standard-sig/papr.html).

## Validation

The published files are checked by demodulating the files themselves, the bytes a signal generator plays, rather than the waveform in memory before filtering, resampling and export. Results are in [Validation](Validation).

**5G NR** ([validate_5g.m](Code/5G/validate_5g.m), [validate_5g_file.m](Code/5G/validate_5g_file.m)). For each file:

- **Integrity.** The file's length, sample format, peak of 1.0, and declared sample rate agree with its sidecar.
- **Peak location.** The file's peak must be a sample a receiver reads, not one in the part of each cyclic prefix the transmit shaping may change (see [Transmit shaping and EVM](#transmit-shaping-and-evm)). The `freePeakOverDb` column must be at most 0.1 dB, which allows for resampling to the export rate.
- **Spectrum.** Power beyond the channel edge.
- **Receiver.** The file is OFDM-demodulated and decoded as a UE or gNB receiver would. Every transport block must pass its CRC and match the payload regenerated from the sidecar seed. Every retransmission slot must equal the decoded block re-encoded at its redundancy version, bit for bit.
- **Grid comparison.** Every active resource element (data, DM-RS, PDCCH, SS block) is compared with the regenerated waveform.

The receiver is also run on the regenerated waveform as a self-test, so a receiver error cannot be mistaken for a bad file.

Every downlink file was validated: 522 files, 2,639 transport blocks, 10,150 slots. All 522 passed ([5g_dl_validation.csv](Validation/5g_dl_validation.csv)):

| Check | Worst case |
| --- | --- |
| Transport blocks decoded, payload matched | 2,639 / 2,639 |
| Slots bit-exact against the re-encoded block | 10,150 / 10,150 |
| Grid EVM against the regenerated waveform | −84.0 dB (5 MHz); −92 to −127 dB at wider channels |
| Peak location (`freePeakOverDb`) | −0.02 dB |
| Power beyond the channel edge | −153.6 dBc |
| Declared sample rate error | 0 ppm |

Every uplink file was validated the same way, after regeneration with the same transmit shaping: 1,026 files (522 CP-OFDM, 504 DFT-s-OFDM), 5,187 transport blocks, 19,950 slots. All 1,026 passed ([5g_ul_validation.csv](Validation/5g_ul_validation.csv)):

| Check | Worst case |
| --- | --- |
| Transport blocks decoded, payload matched | 5,187 / 5,187 |
| Slots bit-exact against the re-encoded block | 19,950 / 19,950 |
| Grid EVM against the regenerated waveform | −83.9 dB (5 MHz); −91.5 to −127 dB at wider channels |
| Peak location (`freePeakOverDb`) | +0.004 dB |
| Power beyond the channel edge | −153.5 dBc |
| Declared sample rate error | 0 ppm |

[5g_validation.csv](Validation/5g_validation.csv) holds the earlier spot check, made on files from before the shaping.

This checks that each exported file faithfully carries the waveform MATLAB's 5G Toolbox generated. It is not an independent check of the 3GPP configuration itself, since the receiver takes its channel and DM-RS positions from the same toolbox. The independent check so far is a set of spot measurements on Rohde & Schwarz equipment; a broader one on a third-party analyzer is planned. The findings above under [Before demodulating a 5G NR file](#before-demodulating-a-5g-nr-file) came out of this validation.

To repeat it: `matlab -batch "addpath('Code/5G'); validate_5g"`, or `validate_5g('All', true)` for all 1,548 files.

**WiFi** ([validate_wifi.m](Code/WiFi/validate_wifi.m), [validate_wifi_file.m](Code/WiFi/validate_wifi_file.m)). The WiFi files carry no sidecar or payload seed, so everything is recovered from the file, as an analyzer would:

- **Integrity, peak location and spectrum.** As for 5G NR, plus a check that every packet sits where the generator places it: one packet every packet length plus 16 µs of idle, starting at sample 0.
- **Blind receiver.** Only standard WLAN Toolbox functions are used, on the first and the last packet: packet detection and timing, L-SIG parity, `wlanFormatDetect`, and the CRC of the format's own signal field (HT-SIG, VHT-SIG-A, HE-SIG-A or U-SIG). The detected format, MCS and bandwidth must match the file name. At 320 MHz the receiver works on the lowest 20 MHz subchannel, since the legacy functions stop at 160 MHz.
- **Exact preamble.** The payload length is recovered from the file: from HT-SIG, from VHT-SIG-B, or for HE and EHT from the L-SIG duration together with the generators' 300-symbol rule. The packet is regenerated through the generator's own pipeline, and every field before the data must match the file. That includes fields the receiver does not decode, such as EHT-SIG, which carries the EHT MCS.
- **Data-field PAPR.** With the packet layout recovered, the file is resampled back to the 4x generation rate (exact, since the loop is band-limited) and its data-field PAPR measured by the generators' own definition. It must be within 0.06 dB of the target mean in [papr_targets.csv](Code/WiFi/papr_targets.csv): the generators' 0.05 dB tolerance plus 0.01 dB for resampling. `validate_wifi('Sidecars', true)` writes the result into a `.json` beside each file, which the signal browser shows as its data-field PAPR.
- **Data.** The data EVM is measured against the constellation the file name claims. It must be within 3 dB of a perfect regenerated packet measured the same way, or below -80 dB. The second condition exists because wide EHT channels reach a floor of about -113 dB, where a 3 dB margin only reflects rounding-level differences far below what any instrument can resolve. The bits themselves cannot be checked, because the 802.11 data field has no frame check sequence and the files have no seed.

Both comparisons are self-tested on regenerated packets. Every file was validated: 346 files, 1,106 packets, including 320 MHz at 1.875x. All 346 passed ([wifi_validation.csv](Validation/wifi_validation.csv)):

| Check | Worst case |
| --- | --- |
| Format, MCS and bandwidth decoded from the file match its name | 346 / 346 |
| Signal-field CRC, first and last packet | all pass |
| Preamble against the regenerated packet | −77.3 dB |
| Data EVM | −72.5 dB (HT/VHT 20 MHz) |
| Peak location (`freePeakOverDb`) | +0.004 dB |
| Power beyond the channel edge | −154.9 dBc |
| Data-field PAPR at 4x against its target (`dataPaprOverTargetDb`) | 0.050 dB |

A peak-location figure a few thousandths of a dB above zero is expected. A cyclic prefix is a copy of the end of its symbol, so its first samples nearly equal samples a receiver reads. The check is there to catch a peak the shaping built, which would show up as tenths of a dB or more.

To repeat it: `matlab -batch "addpath('Code/WiFi'); validate_wifi"`, or `validate_wifi('All', true)` for all 346 files.

### Transmit shaping and EVM

Every file is band-limited at the channel edge so that a signal generator plays exactly the channel and nothing beyond it. A steep filter alone has a cost: it spreads the abrupt transitions between OFDM symbols into the neighbouring symbols' FFT windows. Earlier versions of the library had an EVM floor from this of −43 dB for HT and VHT at 20 MHz and −57 dB for 5G NR at 5 MHz.

The current files remove that floor without giving up the band limit. The ideal waveform is first crossfaded with a raised cosine inside the first half of every cyclic prefix, the 802.11 symbol windowing confined to samples no receiver reads. A band-limited waveform is then fitted by least squares ([papr_cp_shape.m](Code/WiFi/papr_cp_shape.m)). It matches the ideal on every sample a receiver reads, the FFT windows and the second half of each prefix, and leans on the crossfaded waveform elsewhere. The 5G NR sidecars record this as `"txShaping": "papr_cp_shape+crossfade"`. A shaped candidate is discarded if any sample in the free region exceeds the waveform's peak, so the PAPR of every file is set by samples a receiver reads.

The floor a perfect regenerated packet reaches through this pipeline, the `selfTestDataEvmDb` column of [wifi_validation.csv](Validation/wifi_validation.csv), is now:

| Files | Data EVM floor |
| --- | --- |
| HT and VHT, 20 MHz | −73 dB |
| HT and VHT, 40 to 160 MHz | −85 to −92 dB |
| HE and EHT, 20 MHz | −85 to −88 dB |
| HE and EHT, 40 to 320 MHz | −99 to −115 dB |
| 5G NR downlink (grid EVM) | −84 dB at 5 MHz, −92 to −130 dB wider |

These are 35 dB or more below the 802.11 transmitter EVM limit at every MCS (−28 dB for 64-QAM up to −38 dB for 4096-QAM), and below what signal generators and analyzers resolve, typically −50 to −60 dB. A PA measurement with these files is therefore limited by the instruments, not the files. Measure the file through the generator and analyzer alone first, and treat that as the baseline.

**Single-carrier** ([pa_sc_loop.m](Code/SC/pa_sc_loop.m)). Each file is checked on the bytes written, as it would be played: looped. All 250 passed ([sc_validation.csv](Validation/sc_validation.csv)):

| Check | Worst case |
| --- | --- |
| Length (`sym × osf` samples) and peak of 1.0 | 250 / 250 |
| PAPR against its `papr=avg` or `papr=max` target | 0.020 dB |
| Power beyond the RRC band edge, file played as a loop | −152.8 dBc |
| Matched-filter EVM against the symbols from the stored bits | −156.7 dB |

To repeat it: `matlab -batch "addpath('Code/SC'); pa_sc_loop('Stage', 'files')"` regenerates every file from its fixed seed and re-checks it.

**OTFS (non-standard)** ([validate_otfs.m](Code/OTFS/validate_otfs.m), [validate_otfs_file.m](Code/OTFS/validate_otfs_file.m)). No standard OTFS receiver exists, so each file is checked against the library's own OTFS definition, not an independent implementation. This is weaker than the 5G NR and WiFi validation. The checks are integrity, peak location and spectrum as for 5G NR, then a data-aided delay-Doppler receiver compared with the grids regenerated from the sidecar seed, the pilot's position and energy, and the PAPR. The files carry no coding or CRC, so there is no checksum to confirm a decode. The full list is in [the OTFS README](Signals/Speculative/OTFS/README.md#validation).

All 324 files passed ([validate_otfs.csv](Signals/Speculative/OTFS/validate_otfs.csv)):

| Check | Worst case |
| --- | --- |
| Hard-decision symbol errors | 0 of 53,310,018 |
| Data EVM against the regenerated grids | −128.7 dB (5 MHz); −136 to −153 dB at wider channels |
| Pilot position and energy, guard empty | all pass |
| File PAPR against its target median, at 4× | 0.050 dB |
| Peak location (`freePeakOverDb`) | +0.069 dB (one file); −0.03 dB or below in the other 323 |
| Power beyond the channel edge | −153.6 dBc |
| Declared sample rate error | 0 ppm |

To repeat it: `matlab -batch "addpath('Code/OTFS'); validate_otfs"`.

**AFDM (non-standard)** ([validate_afdm.m](Code/AFDM/validate_afdm.m), [validate_afdm_file.m](Code/AFDM/validate_afdm_file.m)). The same checks as OTFS, with a DAFT-domain receiver: integrity, peak location and spectrum, then the data compared with the symbols regenerated from the sidecar seed, the pilot's position and energy, and the PAPR. As for OTFS, it checks the files against the library's own AFDM definition, not an independent implementation. The full list is in [the AFDM README](Signals/Speculative/AFDM/README.md#validation).

All 81 files passed ([validate_afdm.csv](Signals/Speculative/AFDM/validate_afdm.csv)):

| Check | Worst case |
| --- | --- |
| Hard-decision symbol errors | 0 of 10,623,672 |
| Data EVM against the regenerated symbols | −95.7 dB (5 MHz); −104 to −137 dB at wider channels |
| Pilot position and energy, guard empty | all pass |
| File PAPR against its target median, at 4× | 0.050 dB |
| Peak location (`freePeakOverDb`) | −0.19 dB |
| Power beyond the channel edge | −153.6 dBc |
| Declared sample rate error | 0 ppm |

To repeat it: `matlab -batch "addpath('Code/AFDM'); validate_afdm"`.

**Generated and requested signals.** The browser's SC generator ([docs/sc-gen.js](docs/sc-gen.js)) is checked against the published SC files by [scripts/test_sc_gen.js](scripts/test_sc_gen.js). Of the 250 files, 212 regenerate byte-identical; the other 38 differ in at most 1 sample in 800,000, by one float32 step at full scale ([sc_js_port.csv](Validation/sc_js_port.csv)). Registration regenerates each SC recipe independently in Node.js and checks its SHA-256, PAPR, out-of-band power and EVM. Each requested WiFi or 5G NR file must pass the validator of its family, as the published files do, and is regenerated from its seed in the same run before its recipe is registered.

## Requirements

Nothing is required to *use* the waveforms: the files under [Signals](Signals) are plain interleaved binary I/Q and can be loaded by a signal generator or any language.

The generation and analysis scripts under [Code](Code) are MATLAB, and they do depend on several toolboxes:

| Toolbox | Required? | Used for |
| --- | --- | --- |
| MATLAB | Required | Everything. Developed and tested on R2023b. |
| WLAN Toolbox | Required | All WiFi waveform generation and measurement: `wlanWaveformGenerator`, the `wlanHTConfig` / `wlanVHTConfig` / `wlanHESUConfig` / `wlanEHTMUConfig` objects, `wlanFieldIndices`, `wlanSampleRate`, and the HT/VHT receiver chain (`wlanPacketDetect`, `wlanCoarseCFOEstimate`, `wlan*LTFChannelEstimate`, `wlan*DataRecover`). |
| 5G Toolbox | Required for 5G NR, OTFS and AFDM | 5G NR waveform generation and decoding, and the NR numerology the OTFS and AFDM files are built on (`nrCarrierConfig`, `nrOFDMInfo`). |
| Communications Toolbox | Required | `comm.EVM` in the HT/VHT receiver verification, and a prerequisite of WLAN Toolbox. |
| DSP System Toolbox | Required | `dsp.FIRRateConverter` in the HT/VHT receiver resampling, and a prerequisite of WLAN Toolbox. |
| Signal Processing Toolbox | Required | Not called directly, but a prerequisite of the DSP System and Communications toolboxes. |
| Statistics and Machine Learning Toolbox | Required | `ksdensity` in [papr_density.m](Code/WiFi/papr_density.m), which produces every PDF and CCDF curve in this repository. |
| Parallel Computing Toolbox | Optional | The `parfor` trial loops in the `pa_wifi_*.m` generators and [gen_papr_targets.m](Code/WiFi/gen_papr_targets.m). Without it MATLAB runs those loops serially, which gives the same results but takes considerably longer. |

802.11be (EHT) generation additionally needs a release whose WLAN Toolbox ships the EHT objects (R2023a or newer); the WiFi 4/5/6 scripts run on older releases.

Run `ver` in MATLAB to list the toolboxes installed on your machine.

## Repository Layout

- [Code](Code): Scripts and tooling used to generate/analyze signals.
- [Signals](Signals): Signal files organized by modulation and use case.
- [Figures](Figures): Plots and summary visualizations, including roll-off and WiFi/cellular breakdowns.
- [Validation](Validation): Validation reports for the published files.
- [registry](registry): Recipes of generated and requested signals, under their permanent IDs.
- [docs](docs): The signal browser, the Generate page and the contribution page.
- [scripts](scripts): Catalog, ingest, recipe and test scripts.
- [LICENSE](LICENSE): Repository license.

## Current Coverage

The repository currently includes 2,550 waveforms (about 14 GB). Further signals can be generated or requested as recipes; see [Generate a signal](#generate-a-signal).

| Family | Waveforms | Coverage |
| --- | --- | --- |
| 5G NR downlink (CP-OFDM) | 522 | MCS 0–28 (64QAM table), 5–400 MHz, 15/30/120 kHz SCS |
| 5G NR uplink, CP-OFDM | 522 | as downlink |
| 5G NR uplink, DFT-s-OFDM | 504 | MCS 0–27, as downlink otherwise |
| WiFi 4 (802.11n, HT) | 32 | MCS 0–7, 20/40 MHz |
| WiFi 5 (802.11ac, VHT) | 78 | MCS 0–9, 20–160 MHz |
| WiFi 6 (802.11ax, HE) | 96 | MCS 0–11, 20–160 MHz |
| WiFi 7 (802.11be, EHT) | 140 | MCS 0–13, 20–320 MHz |
| Single-carrier QAM | 250 | 16- to 4096-QAM, roll-off 0.05–0.45, 100 to 1M symbols |
| OTFS (non-standard) | 324 | N = 4–32, QPSK/16QAM/64QAM, pilot 0/1/10 %, the nine 5G NR channels; see [Speculative waveforms](#speculative-waveforms-non-standard-otfs) |
| AFDM (non-standard) | 81 | QPSK/16QAM/64QAM, pilot 0/1/10 %, the nine 5G NR channels; see [Speculative waveforms](#speculative-waveforms-non-standard-afdm) |
| Contributed | 1 | An 802.11a-like 64-QAM OFDM signal, 16.6 MHz at 320 MSa/s: the test input of a 2009 JSSC class-G PA paper, linked to its row in the Hua Wang PA survey; see [Contributing a signal](#contributing-a-signal) |

Each WiFi 5 file is a real VHT packet, including at MCS 0–7 and 20/40 MHz. Its data field has the same PAPR statistics as the matching WiFi 4 file, but its preamble differs (VHT-SIG-A rather than HT-SIG), so an 802.11ac analyzer needs the WiFi 5 file.

## Contributing

Contributions are welcome. This repository will continue to grow as new waveform sets, statistics, and validation workflows are added.

### Contributing a signal

The quickest route is the contribution page:

- Published page: https://noyades.github.io/PA-standard-sig/contribute.html
- Page source: [docs/contribute.html](docs/contribute.html)

It reads your waveform in your own browser -- nothing is uploaded by the page --
detects the sample format, measures max and mean PAPR with the same estimator the
catalog is built with, and checks what it measures against what you declare. It
then asks for the metadata the library needs to file the signal:

- Whether it is single-carrier or multi-carrier
- Whether it follows a standard, and if so the standard, MCS and channel bandwidth
- If not, the modulation, occupied bandwidth, pulse-shaping filter and roll-off, and symbol rate
- Sample rate, sample format and oversampling ratio
- Provenance: who generated it, with which tool, and under what licence
- Whether the PA it was measured with appears in the Hua Wang PA survey, and if so
  the DOI, survey edition and row, together with how certain the match is, and
  the contributor's ORCID iD

The page produces a `.zip` bundle holding the waveform and a `submission.json`,
and opens a prefilled issue for you to attach it to. The fields it collects are
defined in [docs/contribution-schema.json](docs/contribution-schema.json), which is
also what the ingest script validates against, so the two cannot drift apart.

A maintainer then checks and files the submission:

```bash
# validate without touching the tree
python scripts/ingest_submission.py submission.json --signal waveform.bin

# accept: re-measure, copy into Signals/Contributed/ and write the catalog sidecar
python scripts/ingest_submission.py submission.json --signal waveform.bin --accept
python scripts/build_manifest.py
```

The ingest re-measures the waveform rather than trusting the browser: the
submitted statistics are a claim to be checked, and a mismatch is reported.

#### Who can publish, and who can link a paper

Anyone with a GitHub account can *offer* a signal by opening an issue, but only
the library's maintainers can *publish* one: a waveform reaches `Signals/` only
when a maintainer with write access runs the ingest with `--accept` and pushes.

A link to a paper in the Hua Wang PA survey says "this is the waveform this PA
was measured with", so it is only accepted from an author of that paper.
[scripts/orcid_verify.py](scripts/orcid_verify.py) checks that from public
records, with no server or login:

1. The contributor's ORCID iD is well formed and its check digit is right.
2. Crossref lists that ORCID iD among the authors of the paper's DOI.
3. The contributor's ORCID record lists, among its websites, the GitHub account
   that opened the contribution issue. Only the owner can edit an ORCID record,
   so this ties the two together.

The maintainer passes that GitHub account, read from the issue itself, so it is
not something the contributor declares:

```bash
python scripts/ingest_submission.py submission.json --signal waveform.bin \
    --github-user <issue-author> --accept
```

If any check fails, the survey link is refused. Older papers often carry no
ORCID iDs in Crossref; then the maintainer confirms authorship another way, for
example by email to the corresponding author's address in the paper, and
records how with `--survey-verified-manually "<how>"`. As a last resort,
`--allow-unverified-survey` publishes the link marked as unverified. The browser
shows which of the three applies next to every survey link.

Contributed metadata cannot be inferred from a file path the way the curated tree
is, so each accepted signal carries a `.contribution.json` sidecar next to its
waveform, which [scripts/build_manifest.py](scripts/build_manifest.py) reads back
into the catalog.

### Contributing anything else

For fixes, figures, generator changes or new signal families, open an issue or
pull request with:

1. A clear description of the signal type and intended use.
2. Generation settings and assumptions.
3. Any accompanying PAPR/statistical characterization.

## Roadmap

Planned ongoing improvements include:

- Expanded signal families and bandwidth profiles
- Additional statistical summaries and metadata
- Improved documentation for repeatable signal generation and validation

Our goal is to keep this library relevant, practical, and useful for the RF PA community.
