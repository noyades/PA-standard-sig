# PA Standard Signal Library — To-Do

Planned work for the signal library and the [interactive signal browser](https://noyades.github.io/PA-standard-sig/). Items keep their original numbering so they can be referenced directly; they are grouped by theme rather than by priority.

Notes marked **Current state** were verified against the repository on 2026-08-26 and should be re-checked before acting on them. Items 1, 2 and 3 carry a **Built** note describing what shipped on 2026-08-30 and what is still open. Items 7 and 9 were re-checked on 2026-10-19, and item 7 was completed on 2026-12-13; item 9 was completed on 2026-11-27. Item 10 carries a **Prototype** note (2026-11-29) and the **Decisions** taken from it (2026-11-30); item 11 carries a **Prototype** note (2026-12-06) and its **Decisions** (2026-12-08). Both carry a **Pilot-share rerun** (2026-12-08); item 10's pulse shape and both pilot axes were settled that day. Item 10 was completed on 2026-12-09 and item 11 on 2026-12-10. Items 12–14 were added on 2026-12-11.

## Summary

| # | Item | Theme | Blocked by |
| --- | --- | --- | --- |
| 1 | User uploads a signal, we analyze its statistics | Portal | — (first pass built) |
| 2 | Users contribute signals to the library, sorted by type/modulation/sample rate | Portal | 8 (first pass built) |
| 3 | Add signals from prior papers, cross-referenced to the Hua Wang PA Survey | Portal | survey data source |
| 6 | Parse-signal app | Portal | 1 |
| 4 | Resample to a user-supplied sig-gen sample rate and desired bandwidth | Instrument workflow | — |
| 5 | Per-instrument upload instructions for R&S and Keysight VSGs | Instrument workflow | — |
| 7 | Not all SC signals are downloadable from the web app | Catalog integrity | — (done 2026-12-13: UI fixed, CI check added) |
| 8 | Custom SC naming convention to mirror the MC convention | Naming | — (done) |
| 9 | Drop `GI` from the MC naming convention, note it in the README | Naming | — (done 2026-11-27) |
| 10 | Speculative OTFS signals | Speculative waveforms | — (done 2026-12-09) |
| 11 | Speculative AFDM signals | Speculative waveforms | — (done 2026-12-10) |
| 12 | Tail-percentile stress variants (`papr=p99`, `p99.9`, …) | Stress and validation | — |
| 13 | Matched-statistics ensembles, with DPD train/test splits | Stress and validation | — |
| 14 | Generate a signal on demand in the browser; keep only its recipe, with a permanent ID | Stress and validation | — (SC done 2026-12-12; WiFi and NR generation on a runner probed 2026-12-15; NR request path run 2026-12-18, first ID `pasig-nr-2c46aea79887`; WiFi request path run 2026-12-24, first ID `pasig-wifi-f2004ee365d8`; Generate page request section 2026-12-25) |

---

## Portal: analysis, contribution, and cross-referencing

### 1. User can add a signal and we analyze its statistics

**Goal.** Let a user hand the portal a waveform file and get back the same statistical characterization the library publishes for its own signals — PAPR mean/max, PAPR CCDF and PDF, envelope and phase distributions, constellation where meaningful.

**Why.** The statistics are the reason the library exists. A user who brings their own waveform should be able to place it on the same axes as the curated ones rather than trusting an unverified number from their own toolchain.

**Notes.**

- Python is the intended implementation language. [scripts/build_manifest.py](scripts/build_manifest.py) already computes max and mean PAPR from interleaved `float32` binaries and from delimited text, so the analysis core partly exists and should be factored out rather than rewritten.
- The MATLAB side already produces the richer statistics (KDE-based PDF and CCDF via [Code/WiFi/papr_density.m](Code/WiFi/papr_density.m)). Decide whether the portal reimplements those in Python or whether the published curves stay MATLAB-generated and only user uploads go through Python. Divergent estimators would make user signals non-comparable to library signals, which defeats the purpose.
- A hosted upload path needs a backend. The site is currently a static GitHub Pages app that links to `raw.githubusercontent.com`, so this is the first item that changes the deployment model. In-browser analysis (WASM/JS) is the alternative that preserves the static hosting.

**Built (2026-08-30).** [docs/contribute.html](docs/contribute.html) reads a dropped waveform in the browser, detects its sample format, and reports sample count, max and mean PAPR, RMS, peak and DC offset. The estimator was factored out of `build_manifest.py` into [scripts/signal_analysis.py](scripts/signal_analysis.py) and reimplemented in [docs/contribute.js](docs/contribute.js) against the same definition, so the browser number equals the catalog number for the same file; this was verified end to end against the Python implementation. Large files are read in frame-aligned chunks, so peak memory does not scale with file length.

**Still open.** Only scalar statistics, no plots. The richer MATLAB curves (KDE PDF and CCDF via [Code/WiFi/papr_density.m](Code/WiFi/papr_density.m), envelope and phase distributions, constellation) are not reimplemented, and the question of whether they should be reimplemented in JavaScript or left MATLAB-generated is still open. Rendering a user waveform against the library reference curves is not done.

**Done when.** A user can submit a waveform plus its declared sample rate and receive PAPR statistics and plots rendered against the library's reference curves.

### 2. Users can contribute signals

**Goal.** Accept user-uploaded signals into the library, cataloged by type, modulation, sample rate, and the other axes the browser filters on.

**Why.** The README already invites contributions by issue and pull request; this makes the path self-service and ensures what arrives is described consistently enough to be filterable.

**Notes.**

- The catalog schema is [docs/manifest.json](docs/manifest.json), built by [scripts/build_manifest.py](scripts/build_manifest.py) from the on-disk directory layout. Today the metadata is *inferred from the file path*, so any contributed signal must either land in a conforming directory or carry a sidecar metadata file. Item 8 is effectively the prerequisite here.
- Required metadata to collect at upload time, at minimum: signal class (SC/MC), family, modulation, symbol or packet length, sample rate, oversampling ratio, pulse-shaping filter and roll-off, sample format, and provenance (who generated it, with what tool).
- Needs a review/acceptance step. Deciding what that is — automated validation only, or human review — is an open question.

**Built (2026-08-30).** The metadata to collect is defined once in [docs/contribution-schema.json](docs/contribution-schema.json); the contribution page generates its form from that file and [scripts/ingest_submission.py](scripts/ingest_submission.py) validates against the same file, so the two cannot drift. Collected: signal class, family, whether a standard applies and if so standard/MCS/bandwidth/guard interval, otherwise modulation/bandwidth/symbol rate/filter and roll-off, plus sample rate, sample format, oversampling, normalization, provenance (contributor, tool, generation notes) and licence with an explicit rights confirmation.

The sidecar question is settled: an accepted signal is filed under `Signals/Contributed/<id>/` with a `<id>.contribution.json` next to it, and `build_manifest.py` reads those back into the catalog rather than inferring anything from the path. A sidecar whose waveform is missing is skipped rather than published as a dead link.

Submission travels by hand, because the site is static and has no upload endpoint: the page emits a zip of the waveform plus `submission.json` and opens a prefilled issue to attach it to. The submit step is isolated in `buildSubmission`/`openPrefilledIssue`, so a hosted endpoint can replace it without touching the form or the analysis.

**Still open.** The review step is a human running `ingest_submission.py`; there is no automation and no queue. GitHub caps an attachment at 25 MB, so a larger waveform needs an out-of-band link. Contributed entries reuse the existing MC/SC facets, so a contributed signal that does not fit those facets is selectable only if its fields happen to line up -- that is item 7 and item 8 work.

**Done when.** A contributed signal appears in the browser with the same filter facets as a curated one, and its provenance is recorded.

### 3. Signals from prior papers, cross-referenced to the Hua Wang PA Survey

**Goal.** Let users add signals used in previously published work, and where possible link the entry to the corresponding PA in the Hua Wang PA survey.

**Why.** Ties the waveform to the measured PA result it was used with, which is the missing link when comparing published PA numbers across labs.

**Open questions.**

- What is the authoritative, citable, machine-readable form of the survey data, and does its license permit redistribution or only linking?
- What is the join key — a DOI, a survey row ID, a paper reference? Whatever it is has to survive survey updates.
- Many papers do not state their test waveform precisely enough to reconstruct. Decide how to represent a partial or best-effort match so the cross-reference is not read as stronger evidence than it is.

**Built (2026-08-30).** The contribution form asks whether the PA the waveform was measured with appears in the survey, and when it does collects the survey edition or access date, the row identifier, the paper DOI (validated as a bare DOI, since a DOI outlives any row numbering), title, authors, venue and year, PA technology and centre frequency. It also requires a match confidence -- exact, reconstructed, or representative -- so a cross-reference cannot silently read as stronger evidence than it is. The ingest stores this as a `paSurvey` block on the catalog entry and [docs/app.js](docs/app.js) renders it in the summary card as a DOI link with its confidence shown.

**Author verification (2026-11-27).** A survey link is now accepted only from an author of the linked paper. The form asks for the contributor's ORCID iD; [scripts/orcid_verify.py](scripts/orcid_verify.py) checks it is on the paper in Crossref and that the ORCID record links the GitHub account that opened the issue (passed by the maintainer as `--github-user`). Papers without ORCID iDs in Crossref need a manual check (`--survey-verified-manually`). The browser labels every survey link as ORCID-verified, maintainer-verified or unverified. This settles who may assert a link, not whether the claimed survey row exists.

**Still open.** All three open questions below stand: nothing here consumes the survey itself. There is no authoritative machine-readable copy in the repository, no check that a claimed row exists, and no automated join -- only a recorded, human-supplied reference.

**Done when.** A catalog entry can carry one or more survey/paper references, and the browser surfaces them as links.

### 6. Parse-signal app

**Goal.** A tool that inspects an arbitrary signal file and reports what it actually contains — sample format, endianness, I/Q interleaving, length, implied sample rate, and a first guess at modulation and filtering.

**Why.** Every other portal feature assumes the user can describe their file correctly. In practice binary I/Q files arrive with no header and the parameters are guesswork. This is the front end for items 1 and 2.

**Notes.**

- Library convention for MC is interleaved 32-bit float I, 32-bit float Q, 8 bytes per complex sample. `build_manifest.py` already probes `float32` and falls back to `float64`, which is the seed of the format-detection logic.
- Detection is heuristic and can be wrong. Report a confidence and let the user override every inferred field rather than silently committing to a guess.

**Done when.** Dropping an unlabeled binary yields a correct parse for the library's own files and a sensible, overridable guess for outside files.

---

## Instrument workflow

### 4. Resample to a given sig-gen sample rate and desired bandwidth

**Goal.** The user supplies their signal generator's sample rate and the bandwidth they want; we deliver a resampled waveform that fits.

**Why.** Single-carrier signals in this library are sequences of symbols with a fixed length; they have no inherent bandwidth. All are generated and then RRC-filtered at 4x oversampling. Bandwidth only becomes meaningful once a sample rate is chosen, so "what bandwidth is this SC signal?" is a question the library currently cannot answer for the user — it can only be answered *with* their instrument's sample rate in hand.

**Notes.**

- The occupied bandwidth of an RRC-shaped SC signal is `symbol_rate * (1 + alpha)`, and `symbol_rate = sample_rate / OSR`. So the user's desired bandwidth and their instrument's sample rate together determine the required resampling ratio. The library ships roll-offs 0.05 / 0.15 / 0.25 / 0.35 / 0.45.
- MC signals do have an inherent bandwidth and are already fixed at 4x oversampling, so for those this is a straight rate conversion rather than a bandwidth choice.
- Resampling changes PAPR. Whatever the tool emits should be re-characterized and the new statistics reported, not inherited from the source file.
- Watch for instruments that only accept specific sample rates or integer-related clock ratios; the achievable rate may not be the requested one.

**Done when.** Given a sample rate and target bandwidth, the tool emits a correctly resampled file plus its recomputed statistics, or explains why that combination is not reachable.

### 5. Per-instrument upload instructions for R&S and Keysight VSGs

**Goal.** Document how to get a downloaded binary onto the instrument, for each of several specific VSG models across the Rohde & Schwarz and Keysight families — not one generic procedure.

**Why.** The file format is the easy part; the per-model loading procedure is where users actually get stuck.

**Notes.**

- Cover at least: required file format and container per family, how the instrument wants the sample rate and any scaling/level metadata communicated, transfer mechanism (USB, LAN/SCPI, shared folder), and the marker/trigger and looping setup for continuous playback.
- The library's native format is raw interleaved `float32` I/Q with no header, which is generally *not* what these instruments ingest directly. Say plainly what conversion each family needs.
- Model coverage should be an explicit list agreed up front, so "several models" does not silently become one.

**Done when.** A user with one of the listed instruments can go from a downloaded file to a playing waveform without leaving the documentation.

---

## Catalog integrity and naming

### 7. Not all signals are downloadable from the web app

**Goal.** Verify that every catalog entry resolves to a real, downloadable file, and fix those that do not.

**Current state.** All three problems found on 2026-08-26 are fixed (the last on 2026-10-24); the CI check was added on 2026-12-13 (see **Check** below). Re-checked 2026-10-19:

1. **Fixed 2026-10-24: most SC entries were unreachable through the UI.** The browser now has Sequence Length and PAPR Variant selectors (the latter from the `paprVariant` field item 8 added), and every one of the 250 SC entries is the single match for its modulation / roll-off / length / variant combination. Original finding: All 625 SC entries in `docs/manifest.json` point at files that exist on disk *and* are committed to git, so the download links themselves are sound. The problem is the filter set: [docs/app.js:63](docs/app.js#L63) defines the SC facets as `["modulation", "rolloff", "filterType"]` only. There is no selector for symbol length (100 / 1k / 10k / 100k / 1M) or for the `PAPR_average` vs `PAPR_max` variant, even though the manifest carries `symbols`. That is 25 addressable combinations covering 625 entries, so the great majority cannot be selected.
2. **Fixed: the 16 WiFi 5 160 MHz entries that pointed at missing files.** The `wifi5_..._7.617188e+00MB.bin` files were regenerated through [Code/WiFi/papr_fit_airtime.m](Code/WiFi/papr_fit_airtime.m) at real 4 and 8 MB sizes (`wifi5_mcs=N_bw=160_osf=2_4MB.bin`) and the malformed ones are gone.
3. **Fixed: WiFi 6 and WiFi 7 signals not committed.** All 96 WiFi 6 and 140 WiFi 7 files are tracked.

A fourth failure of the same kind was found and fixed on 2026-10-19: [scripts/build_manifest.py](scripts/build_manifest.py) silently skipped any `.bin` its filename patterns did not recognise. That dropped the 28 WiFi 7 320 MHz files (fractional `osf=1.875`) and every 5G NR file. Both are now parsed, but the builder still skips an unrecognised filename without saying so; since 2026-12-13 the catalog check fails on it instead.

**Notes.** Add a CI step to [.github/workflows/pages.yml](.github/workflows/pages.yml) that fails when a manifest `data_file` is missing from disk or absent from the committed tree, and that warns, or fails, when a `.bin` under `Signals/` matches no pattern in `build_manifest.py`. The first converts "a user reports a broken download" into a failing build; the second would have caught the 320 MHz and 5G omissions above.

**Check (2026-12-13).** [scripts/check_catalog.py](scripts/check_catalog.py) runs in [pages.yml](.github/workflows/pages.yml) after the manifest is built, so a failure stops the deploy. It fails when:
- a `data_file`, figure or `speculativeReadme` path is missing, empty, or not in `git ls-files` under exactly that name (raw.githubusercontent.com is case-sensitive);
- a committed `.bin` under `Signals/` is the `data_file` of no entry. This is what catches a filename the builder's patterns do not recognise, without repeating those patterns;
- an entry with a `data_file` has no PAPR, meaning the builder could not read the file;
- two entries of one class and family share every filter value in `docs/app.js` (or an SC entry lacks `symbols` or `paprVariant`). The browser shows only the first match, so the second could never be selected.

On the current tree it passes: 2,551 entries, 2,549 data files, 2,270 figure links, every committed `.bin` listed, every entry selectable. Each check was confirmed against a manifest with faults planted for it (missing file, case-changed path, dropped entry, duplicate filter values, missing field, missing PAPR, uncommitted file, missing figure). It runs on pushes to `main` only, not on pull requests, because building the manifest reads every signal file. `python scripts/check_catalog.py` runs it locally against the committed manifest.

**Done when.** Every manifest entry is reachable through the UI and resolves to a committed file, and a check exists to keep it that way.

### 8. Custom naming convention for SC files

**Goal.** Give SC files a structured filename mirroring the MC convention:

```
SC_<Modulation>_<Filter>_<Length>[_<Extension>]
```

where `Extension` captures anything exotic. Our own signals will not need it, but a contributed signal that differs in oversampling ratio, filter type, or any other parameter needs somewhere to record that difference rather than being silently mislabeled.

**Why.** SC metadata currently lives in the directory path, not the filename. A file taken out of its directory — which is exactly what happens when a user downloads one — loses everything except its modulation and PAPR variant.

**Current state.** SC files are laid out as `Signals/Single Carrier/<length> symbols/<order>QAM/alpha<NNN>/<order>-QAM_PAPR_{average,max}.bin`, e.g. `Signals/Single Carrier/1M symbols/4096QAM/alpha045/4096-QAM_PAPR_average.bin`. Roll-off and length appear only in the path; the filename carries modulation and the average/max variant. Each directory also holds `_constellation.png`, `_properties.csv`, `_properties.mat`, and a `summary.txt`.

**Open questions.**

- The `PAPR_average` / `PAPR_max` distinction is real and currently only in the filename. Where does it go in the new scheme — is it part of `Extension`, or a field of its own?
- Roll-off is not in the proposed pattern. Is it meant to be folded into `Filter` (e.g. `RRC045`), or does it need its own field?

**Notes.** Renaming is a breaking change: it invalidates `docs/manifest.json`, the derived `id` values, any `raw.githubusercontent.com` link a user has already saved, and any path referenced by the archived Zenodo release. Plan the rename together with item 9 so the catalog churns once rather than twice, and consider whether old paths need redirects or a compatibility table.

**Built (2026-10-24).** SC files were renamed to `sc_<order>qam_<filter>_alpha=<a>_sym=<len>_osf=<n>_papr=<avg|max>.bin`, e.g. `sc_4096qam_rrc_alpha=0.45_sym=1M_osf=4_papr=avg.bin`, mirroring the WiFi/5G `key=value` style. Both open questions are settled: the PAPR variant is its own `papr=` field, and roll-off is its own `alpha=` field, written as a decimal the way `osf=1.875` is. The directory tree was kept. The `_properties.csv/.mat` and `_constellation.png` sidecars follow the waveform's name; `summary.txt` is per directory and was left alone. [scripts/rename_sc.py](scripts/rename_sc.py) did the rename with `git mv` and wrote [sc_rename_map.csv](Signals/Single%20Carrier/sc_rename_map.csv) (old to new path) for saved links and the Zenodo release. `build_manifest.py` now parses SC metadata from the filename alone, adds a `paprVariant` field, and warns about any SC `.bin` that does not match. The README documents the convention.

The browser exposes `symbols` and `paprVariant` as filters (see item 7). **Zenodo (2026-11-27).** The existing Zenodo DOI (10.5281/zenodo.22048739) is the preprint PDF only; no dataset has been archived yet, so the first dataset release carries the new names and no archived path breaks. The release notes should still mention the rename for saved GitHub links.

**Done when.** SC filenames are self-describing, `build_manifest.py` reads metadata from the filename rather than inferring it from the directory, and the browser exposes the fields as filters.

### 9. Drop `GI` from the MC naming convention

**Goal.** Remove the `GI=Long` field from WiFi 4 filenames, which is the only family that carries it, and record the guard-interval convention in the README instead.

**Current state.** Re-checked 2026-10-19. The original goal also dropped `osf`, on the grounds that every MC signal used 4x. That is no longer true, and `osf` must stay:

- MC signals are now exported at 2x (generated and PAPR-matched at 4x, then resampled), capped at a 600 MS/s ARB clock, so `osf` varies: 318 WiFi files at `osf=2`, 28 WiFi 7 320 MHz files at `osf=1.875`, and 400 MHz 5G NR at `osf=1.2207`. The README already says the factor is in the file name.
- For 5G NR, `osf` alone does not give the sample rate, because the rate is Nfft × SCS × osf rather than bandwidth × osf. The 5G names therefore also carry `fs=`, e.g. `5g_dl_mcs=20_bw=100_scs=30_osf=2_fs=245.76MSps_4MB.bin`.

Committed WiFi filenames follow two patterns:

- `wifi4_mcs=N_bw=N_GI=Long_osf=N_NMB.bin`, WiFi 4 only
- `wifiN_mcs=N_bw=N_osf=N_NMB.bin`, WiFi 5/6/7

Dropping `GI` yields a uniform `wifiN_mcs=N_bw=N_osf=N_NMB.bin`.

**Notes.**

- The guard-interval convention should be stated in the README next to the oversampling note. "GI=Long" is meaningful for HT/VHT (0.8 µs), whereas HE/EHT use a numeric guard interval. The README wording should not imply a single shared setting where there is not one.
- Same breaking-change caveat as item 8: filenames are embedded in `docs/manifest.json`, in saved raw URLs, and in the Zenodo-archived release. Do this rename in the same pass as item 8.
- The generators that construct these names live in the `fname`/`filename` assignments in [Code/WiFi](Code/WiFi); the parser that consumes them is [scripts/build_manifest.py](scripts/build_manifest.py). Both change together.
- With `GI` the only field removed, the gain is small. Consider whether it is worth a breaking rename on its own, or whether it should only happen if item 8 goes ahead.

**Built (2026-11-27).** `GI=Long` was dropped from the 32 WiFi 4 waveforms and 46 constellation figures with `git mv`, before the first Zenodo dataset release so no archived path changes. [pa_wifi_ht.m](Code/WiFi/pa_wifi_ht.m) and [run_wifi_all.m](Code/WiFi/run_wifi_all.m) no longer write or expect the field; [build_manifest.py](scripts/build_manifest.py) still accepts it so an old name parses. [wifi4_rename_map.csv](Signals/Multi%20Carrier/WiFi/wifi4_rename_map.csv) maps old to new paths, and the README documents the per-standard guard interval (0.8 us for HT/VHT, 3.2 us with 4x LTF for HE/EHT) and the MC naming convention.

**Done when.** MC filenames carry only the fields that vary, the generators and manifest builder agree on the new pattern, and the README documents the fixed conventions.

---

## Speculative waveforms

Candidate 6G waveforms with no published standard. They are worth characterizing because their PAPR behaves differently from OFDM, but every parameter is our choice rather than a specification's, so results are only meaningful if those choices are stated and kept few. Both items share the conventions below.

- Keep them out of the standard families: own folder (`Code/OTFS/`, `Code/AFDM/`), own `pa_<waveform>_*.m` scripts, and a sidecar field marking the signal as non-standard so the browser never presents it alongside a 3GPP or IEEE waveform without that label.
- Reuse NR numerology (e.g. 100 MHz / 30 kHz and 400 MHz / 120 kHz) so every result lines up directly against the 5G CP-OFDM and DFT-s-OFDM rows in [Code/5G/papr_5g_targets.csv](Code/5G/papr_5g_targets.csv).
- No toolbox generates either waveform, so each needs a custom generator. Everything downstream should be reused unchanged: the PAPR definition and accumulation ([Code/WiFi/papr_burst_db.m](Code/WiFi/papr_burst_db.m)), the memory-budget/airtime policy ([Code/5G/papr_5g_fit_airtime.m](Code/5G/papr_5g_fit_airtime.m)), loop filtering, export rate and the memory-capped parallel trials ([Code/5G/papr_5g_trials.m](Code/5G/papr_5g_trials.m)).

### 10. Speculative OTFS signals

**Goal.** Generate and characterize Orthogonal Time Frequency Space (OTFS) waveforms on a small, explicit parameter grid, with PAPR targets and generator-ready files in the same form as the 5G set.

**Why.** OTFS spreads each delay-Doppler symbol across the whole time-frequency frame. With a rectangular pulse, each time-domain sample is a combination of roughly N Doppler-axis symbols rather than all M subcarriers, so the PAPR bound scales with N instead of with the subcarrier count. The textbook expectation is that this places OTFS between CP-OFDM and DFT-s-OFDM. The prototype below says it does not once the signal is sampled and filtered like the 5G files, which is itself a result worth publishing.

**Prototype (2026-11-29).** [Code/OTFS/proto_otfs_papr.m](Code/OTFS/proto_otfs_papr.m), one channel (20 MHz / 15 kHz, M = 1272), 60 bursts of 8 ms, burst PAPR at the 4× generation rate after the 5G TX mask. Uncoded random QAM, no DM-RS, one on-grid pilot. Its own CP-OFDM and DFT-s-OFDM reproduce [papr_5g_targets.csv](Code/5G/papr_5g_targets.csv) (CP-OFDM QPSK 11.26 vs 11.26 dB; DFT-s-OFDM QPSK 7.73 vs 7.73 dB), so the OTFS numbers are on the library's scale. Results in [Code/OTFS/proto_results/](Code/OTFS/proto_results/).

- Without a pilot, OTFS sits 0.1–0.8 dB below CP-OFDM, nowhere near DFT-s-OFDM: QPSK 10.5 / 10.9 / 11.0–11.1 dB at N = 8 / 16 / 32, against CP-OFDM 11.26 dB and DFT-s-OFDM 7.73 dB. The gap closes as N grows, consistent with Surabhi, Augustine and Chockalingam, "Peak-to-Average Power Ratio of OTFS Modulation", IEEE Commun. Lett., 2019 (about 2 dB at N = 4, 0.3 dB at N = 32).
- The N bound holds only when every FFT bin carries a subcarrier (N = 8 QPSK gives exactly 9.03 dB = 10·log10 8). NR's guard band, oversampling and the TX filter add about 1.4 dB and remove most of the advantage.
- N = 4 (rerun 2026-12-02, one prefix per frame) is the best case and still closer to CP-OFDM than to DFT-s-OFDM: 9.96 / 10.32 / 10.39 dB for QPSK / 16QAM / 64QAM, against CP-OFDM 11.26 / 11.32 / 11.36 and DFT-s-OFDM 7.73 / 8.71 / 8.99 dB. Critically sampled it hits the bound exactly (QPSK 6.02 dB = 10·log10 4, as Surabhi et al. report). The rerun reproduced every N = 8–32 and baseline value within 0.15 dB; the first run is kept in [proto_results/run_2026-11-29_symframe_N8-32/](Code/OTFS/proto_results/run_2026-11-29_symframe_N8-32/).
- One prefix per frame and one per symbol differ by ≤ 0.1 dB, inside the trial spread.
- The embedded pilot dominates. At energy-neutral power (the pilot carries the guard region's energy) it adds +10.8 / +8.2 / +5.8 dB at N = 8 / 16 / 32 (+11.6 dB at N = 4), and still +1.9 to +5.8 dB at 6 dB below that. The peak is deterministic (std 0.03–0.1 dB, the same at every sampling rate): with a rectangular pulse the DD impulse becomes one narrow pulse per symbol at the pilot delay, 10·log10(Ep/N) above the mean (20.5 dB at N = 8, 14.5 dB at N = 32), occupying about 0.1% of samples at the 4× rate. That shows as a flat shelf near 10⁻³ in the CCDF. It is the same pinning `warn_if_preamble_pinned` flags in WiFi. This contradicts the claim in Raviteja, Phan and Hong, IEEE TVT 2019, that pilot power does not affect peak transmit power; that paper does not measure it.

**Pilot-share rerun (2026-12-08).** The same prototype with the pilot set by its share of transmitted power (pilot power over total power: off, 1%, 10%), so OTFS and AFDM pilots compare directly. Results in `proto_otfs_papr_share.csv`; the shared CCDF figure is [Code/AFDM/proto_results/proto_share_ccdf.html](Code/AFDM/proto_results/proto_share_ccdf.html). Pilot-off values and baselines repeat the first run within 0.1 dB.

| Burst PAPR, QPSK (dB) | no pilot | 1% pilot | 10% pilot |
| --- | --- | --- | --- |
| OTFS N = 4 | 9.96 | 12.08 | 21.32 |
| OTFS N = 8 | 10.46 | 13.21 | 21.74 |
| OTFS N = 16 | 10.83 | 14.20 | 22.07 |
| OTFS N = 32 | 11.15 | 14.53 | 22.19 |

16QAM and 64QAM agree within 0.3 dB (CP-OFDM 11.26 dB, DFT-s-OFDM 7.73 dB).

- Even 1% pins the peak, 1–3 dB above no pilot. The estimate that it would sit at the data peak (pulse alone 10·log10(0.01·1272) ≈ 11 dB) was wrong: the data adds to the pulse at the same instant.
- At 1% the rise grows with N because the guard blanks less of the pilot's neighbourhood: at N = 4 it zeroes 3 of the 4 Doppler bins around the pilot delay, so the pulse sits in a nearly empty stretch; at N = 32 it zeroes 5 of 32. The 1% std is 0.06–0.13 dB at N = 4 and 0.35–0.45 dB at N = 32, the same picture.
- At 10% the pilot sets the peak outright (21.3–22.2 dB, std ≤ 0.16 dB), close to the pulse-alone estimate of 21 dB.

**Decisions (2026-11-30).**

- Generation: ISFFT (FFT along delay, IFFT along Doppler) onto the NR OFDM modulator, rectangular pulse, **one cyclic prefix per frame** (the length of the N NR CPs it replaces, so airtime matches the 5G files). With the FFT size equal to M this is the inverse-Zak / DD-domain form. One prefix per symbol is dropped: the prototype showed no PAPR difference.
- Sweep: **N ∈ {4, 8, 16, 32}**; QPSK / 16QAM / 64QAM; pilot as below. N = 4 is added because the separation from CP-OFDM is largest at small N and N = 8 was the only setting that differed meaningfully.
- Pilot (2026-12-08): **its own axis, set by power share: off, 1%, 10%**, the same shares as AFDM. Guard as in the prototype: (2·l_max+1) × (4·k_max+1) bins with l_max = the NR CP in delay bins and k_max = 1 (905 bins; 543 at N = 4, where only 3 Doppler bins fit). Full-file PAPR stays primary for every file; the pilot-off files are the OTFS-only reference. State the share and guard overhead (2–11% of the frame) in each sidecar.
- Pulse (2026-12-08): **rectangular only**. No windowed or smoother pulse, so the grid does not multiply.

**Notes.**

- Because the pilot peak is deterministic, pilot files are pinned to it in `full` mode, the way WiFi files are pinned by their preamble. Flag it the same way (`warn_if_preamble_pinned`) and say in the README that the pilot, not OTFS, sets those numbers.
- With one prefix per frame, `papr_cp_shape` has almost no free samples (it relies on the first half of every symbol's CP), so the free mask needs its own design and the asymmetry against 5G needs stating.
- No standard receiver exists, so validation is our own inverse transform plus DD-domain EVM and pilot location, which is weaker than the 5G/WiFi validation; the README should say so.

**Open questions.**

- Reference anchor: no 3GPP numerology exists (RAN1 #124–#126 chair notes do not mention OTFS; #124 briefly listed "AFDM based on DFT-s-OFDM", not OTFS, and dropped it at #124bis; see item 11). Citable candidates are Raviteja et al. (M = 512, N = 128, Δf = 15 kHz, fc = 4 GHz; low-latency case M = 128, N = 16) and the NR-aligned preprint "Zak-OTFS over CP-OFDM" (arXiv:2508.03906, M = 48 at 15/30 kHz, not peer reviewed). Values were read from arXiv / author preprints; check them against the published IEEE versions before citing.

**Done when.** A target table and a set of exported files exist for the agreed grid, each labeled non-standard, with PDF/CCDF figures directly comparable to the 5G results.

**Status (2026-12-09): done.** 324 files in `Signals/Speculative/OTFS/` (all pass `validate_otfs`), targets in `Code/OTFS/papr_otfs_targets.csv`, 27 CCDF/PDF figures in `Figures/Speculative/OTFS/`, README in `Signals/Speculative/OTFS/README.md`. Raviteja and Surabhi references checked against the published IEEE versions; the arXiv numerology is not cited.

### 11. Speculative AFDM signals

**Goal.** Same as item 10 for Affine Frequency Division Multiplexing (AFDM), the chirp-based multicarrier candidate proposed for high-mobility 6G links.

**Why.** AFDM is the main alternative to OTFS for doubly dispersive channels and, unlike OTFS, keeps a one-dimensional transform structure close to OFDM. Measuring both on the same numerology answers whether the choice between them has a PA cost.

**Prototype (2026-12-06).** [Code/AFDM/proto_afdm_papr.m](Code/AFDM/proto_afdm_papr.m), the companion of the OTFS prototype: same channel (20 MHz / 15 kHz, N = M = 1272), same 8 ms burst, filter, seeds and baselines, 60 bursts, burst PAPR at the 4× generation rate. One AFDM symbol per NR symbol duration: the critical-rate IDAFT s = Λc1ᴴ Fᴴ Λc2ᴴ x (Bemani, Ksairi and Kountouris, IEEE TWC 2023, eq. 16), DFT-precoded onto the NR subcarriers like the DFT-s-OFDM baseline. With N even and c1 = q/(2N), the CPP is a plain CP (the paper's own condition), so the NR CP serves as the CPP. Results and a CCDF figure sharing axes with the OTFS pilot curve are in [Code/AFDM/proto_results/](Code/AFDM/proto_results/). The QPSK baselines reproduce the OTFS run exactly (same seeds).

- Without a pilot, AFDM is CP-OFDM for PAPR: 11.29–11.43 dB across all modulations, c1 = q/(2N) with q ∈ {1, 3, 13}, and c2 = 0 or irrational, against CP-OFDM 11.26–11.51 dB; every setting crosses CCDF 10⁻⁴ at 9.6 dB. Neither c1 nor c2 moves it, consistent with Lu, El-Hajjar and Yang (arXiv:2512.17679). At the critical rate the chirps change only phase.
- The embedded pilot lowers PAPR instead of raising it. A DAFT-domain pilot is a constant-envelope chirp in time, not a pulse. At pilot shares (pilot power over total power) comparable to the OTFS case, the effect is −0.1 to −0.3 dB (q = 1 at energy-neutral power, 14% share; q = 3 at −6 dB, 16%), against +10.8 dB for OTFS N = 8 at a 9% share. No source read so far states or measures this.
- Large pilots reach DFT-s-OFDM levels (q = 3, +6 dB: 8.3–8.4 dB) only because 75% of the power is then pilot: like adding a constant-envelope carrier, PAPR falls as the data's share falls. Do not report this as AFDM approaching DFT-s-OFDM.

**Pilot-share rerun (2026-12-08).** With c1 = 3/(2N), irrational c2, and the pilot set by power share as in item 10 (results in `proto_afdm_papr_share.csv`, figure [proto_share_ccdf.html](Code/AFDM/proto_results/proto_share_ccdf.html)): no pilot 11.33–11.37 dB, 1% 11.23–11.28 dB, 10% 11.15–11.27 dB across QPSK / 16QAM / 64QAM. The pilot lowers PAPR by 0.06–0.19 dB, against a burst-to-burst spread of about 0.4 dB; OTFS N = 8 rises to 13.2 dB at 1% and 21.7 dB at 10%.
- The guard is expensive on NR numerology: the paper's Q = (l_max+1)(2(α_max+ξν)+1) − 1 zeros each side (eq. 52), with l_max = the NR CP in critical samples (89), gives 179 bins at q = 1 and 539 bins (42% of the symbol) at q = 3. At q = 13, the largest c1 the delay spread allows, no guard fits.

**Decisions (2026-12-08).**

- c1 = **3/(2N)** (q = 3, i.e. α_max + ξν = 1), fixed for every file. This is the usual design-channel value; PAPR does not depend on it, and the cost is the larger pilot guard (539 bins with the NR CP as l_max).
- Pilot: **off, 1%, 10% of transmitted power**, the same shares as OTFS, with the 539-bin guard (eq. 52 with the NR CP as l_max). A shorter design delay spread would be an arbitrary number; the 42% overhead is a real cost of the guard rule on NR numerology and goes in the sidecar and README. High shares (like the prototype's 75%) are left out: there the drop comes from the pilot carrying the power.

**Notes.**

- Generation: as the prototype, IDAFT DFT-precoded onto the NR OFDM modulator. Per file, state c1, c2 and that the CPP equals the CP.
- The pilot is swept by power share, not by power relative to energy-neutral: energy-neutral depends on the guard, which differs between OTFS and AFDM and across N. For OTFS the pilot sets the PAPR; for AFDM it barely moves it. Report the share with every pilot file.
- The sweep can be small: c1 and c2 do not change PAPR, so fix them (c2 irrational, as Bemani et al. recommend, Sec. VII) and vary modulation and pilot share.
- Build after item 10 so the scaffolding (sidecar labeling, sweep script shape, target table) is written once.
- 3GPP: "AFDM based on DFT-s-OFDM" was listed for further consideration at RAN1 #124 (R1-2600999, R1-2601019) and dropped at #124bis in favour of FDSS. There is no AFDM agreement or study-item text, so AFDM has no standard anchor either.

**Open questions.**

- The formulas above were read from the arXiv version (2204.12798) through a summarizing fetch tool; check the equation numbers against the published IEEE TWC paper before citing.

**Done (2026-12-10).** 81 files in [Signals/Speculative/AFDM](Signals/Speculative/AFDM) (nine NR channels × QPSK / 16QAM / 64QAM × pilot off, 1%, 10%), matched to the median of [papr_afdm_targets.csv](Code/AFDM/papr_afdm_targets.csv); all 81 pass `validate_afdm`. README, figures with AFDM, OTFS N = 8 and the 5G uplink baselines on shared axes ([Figures/Speculative/AFDM](Figures/Speculative/AFDM)), and metadata updated.

- Without a pilot AFDM equals the 5G CP-OFDM uplink data field (−0.04 to +0.08 dB, mean +0.015 dB), 0.5–1.0 dB above OTFS N = 8. The pilot lowers PAPR by up to 0.2 dB and pins none of the 81 files.
- The committed guard is 545 bins at 20 MHz / 15 kHz, not 539: l_max is the NR CP rounded up to whole critical samples, as for OTFS (42–46% of the symbol across channels).
- Two validation fixes. `pa_afdm` now rejects a burst whose peak lies in a shaping region (two first-batch files had it 0.14 and 0.46 dB above the data peak; AFDM has a prefix per symbol, so many more shaping regions than OTFS). `validate_afdm_file` finds the pilot by its magnitude at its bin: at 1% on 5 MHz the pilot (1.65× a data symbol's energy) is weaker than a 16/64QAM corner point, so the strongest-bin test failed on correct files.
- Still open: the equation numbers in the notes above against the published IEEE TWC paper; the README cites the paper without them.

**Done when.** As item 10, with AFDM and OTFS results plotted on shared axes with the 5G CP-OFDM and DFT-s-OFDM baselines.

---

## Stress and validation signals

Every file in the library is matched to a *typical* statistic: the mean PAPR of its configuration (`papr=avg`), or for SC the mean of a long loop (`papr=max`). That makes the library a fair point of comparison, but it does not stress a PA with the rare, high-PAPR burst that statistically will occur, and one file per configuration cannot show that a PA (or its DPD) works whatever the trajectory. Items 12 and 13 close those two gaps; item 14 is the delivery mechanism that lets both be produced on demand without growing the repository.

### 12. Tail-percentile stress variants

**Goal.** Alongside `papr=avg`, offer files whose PAPR sits at a stated tail probability of the per-burst distribution: `papr=p99` (one burst in 100), `p99.9` (one in 1,000), `p99.99` (one in 10,000).

**Why.** A level stated as a probability means the same thing across standards ("one frame in 10⁴") and is tied to the distributions the library already publishes. An absolute dB value is not comparable from 20 MHz WiFi to 100 MHz NR.

**Notes.**

- The percentile is per burst, not per file. A file's peak grows with its length, so the level must be defined on the standard's natural unit: a packet (WiFi), a slot or frame (NR), a loop of fixed length (SC). The file name and sidecar must say which.
- Stay physical: every stress burst is still a valid, decodable waveform from random data and seeds, run through the same validation. The theoretical ceiling (10·log10 N) is not a target.
- Generation: rejection sampling, as now, reaches p99.9 at about 10³ draws per hit; that is cheap for SC and WiFi, heavy for long NR frames. Beyond p99.9, set targets from a fitted tail of a large draw pool and select from that pool, rather than waiting for a hit.
- The targets need the tail of the per-burst distribution, which the current target tables (mean, std, max of 300 trials) do not resolve. Re-run the target stages with enough trials for the percentiles offered, and store the percentiles.
- Measure the tail; do not fit it. A Gumbel fit to the SC mean and std (2026-12-11, against 50,000 measured loops each for 64QAM α 0.25 1k, 256QAM α 0.05 100 and 1024QAM α 0.45 1k symbols) put the 1-in-100 level 0.14–0.27 dB too high, 1-in-1,000 0.37–0.80 dB and 1-in-10,000 0.59–1.53 dB: QAM loops have a lighter tail than the extreme-value law. The generate page therefore shows no tail levels yet.
- *SC measured 2026-12-12:* `pa_sc_loop('Stage', 'tails')` writes [Code/SC/sc_papr_tails.csv](Code/SC/sc_papr_tails.csv): for all 125 configurations, the levels exceeded by 1 loop in 100, 1,000 and 10,000, each the order statistic of a pool of random loops with a 95% distribution-free interval. Pools: 10⁶ loops at 100 and 1k symbols (all three levels), 10⁵ at 10k and 100k (1 in 100 and 1 in 1,000), 10⁴ at 1M (1 in 100 and 1 in 1,000); a level is reported only where at least 10 loops exceed it. Draws use `select_loop`'s seed and column layout from `config_seed(..., 3)`, so any pool loop regenerates in `docs/sc-gen.js`. About 7 h of wall time with two MATLAB processes on this machine for the first pass, which used 10⁴ loops at 100k and 10³ at 1M; the larger pools there (2026-12-15) took about 37 h more, again with two processes.
  - Intervals (95%, half-width, median over configurations): ±0.005 dB (1 in 100) to ±0.034 dB (1 in 10,000) at 100 symbols; ±0.007 dB (1 in 100) and ±0.016 dB (1 in 1,000, up to ±0.032) at 100k; ±0.016 dB (1 in 100, up to ±0.034) and ±0.047 dB (1 in 1,000, up to ±0.12) at 1M. With the first pass's pools, 1 in 1,000 at 100k and 1 in 100 at 1M were ±0.07 dB (up to ±0.19), with only about 10 loops above them. The larger pools put every new level inside its old interval but one (24 of 25 for 1 in 100 at 100k, as a 95% interval predicts), within −0.04 to +0.05 dB of the old value. 1 in 1,000 at 1M, with 10 loops above it, is reported but not offered.
  - Size of the effect: 1 in 10,000 lies 1.2–3.0 dB above the mean at 100 symbols and 0.65–2.3 dB at 1k; 1 in 100 lies 0.11–0.69 dB and 1 in 1,000 0.14–1.00 dB above the mean at 1M. For example 64QAM α 0.25, 1k symbols: mean 6.31, 1 in 100 7.35, 1 in 1,000 7.71, 1 in 10,000 7.99 dB.
  - Over all 125 configurations the Gumbel fit overstates 1 in 100 by 0.02–0.34 dB (median 0.11), 1 in 1,000 by 0.07–0.94 dB (median 0.29; 0.39 before the 1M levels were added) and 1 in 10,000 by 0.39–1.66 dB (median 1.04).
  - Search cost at a 0.02 dB tolerance, from the pool (draws per loop within the window): 1 in 100 about 40–1,000 draws, 1 in 1,000 about 900–10,000, 1 in 10,000 about 10,000–77,000. At 100 and 1k symbols the browser does that in seconds to minutes. At 100k, 1 in 1,000 takes about 400–3,700 draws, and at 1M, 1 in 100 about 40–450; one draw takes 6–40 s at 1M in V8 and, scaling by length, roughly a tenth of that at 100k, so those searches run for minutes to hours, as the page's estimate says.
  - Checked by [scripts/check_sc_tails.js](scripts/check_sc_tails.js) (report: [Validation/sc_tails_check.csv](Validation/sc_tails_check.csv)), 125 of 125 pass. The checks: levels ordered and inside their intervals; exceedance counts as predicted; pool means against the independent target table within |z| < 2.6 (largest 2.55, 64QAM α 0.25 1M, whose target mean rests on only 60 loops); and each pool's maximum regenerated in JavaScript from its seed and column to within 10⁻⁹ dB (all 125, 1M included, within 5·10⁻¹³ dB).
  - *Percentile targets on the generate page, 2026-12-12:* the page offers each measured level as a target ("1 loop in 1,000 exceeds 7.71 dB"), with its interval and the expected draws, and places any dB target among the levels; a record's target can be `{"kind": "percentile", "oneIn", "value", "tolDb"}`, which the Action checks against the table. A level is offered only where at least 100 pool loops exceed it (`TAIL_MIN_EXCEED` in [docs/recipe.js](docs/recipe.js)): all three at 100 and 1k symbols, 1 in 100 and 1 in 1,000 at 10k and (since 2026-12-15) 100k, 1 in 100 at 1M (before: 1 in 100 at 100k, none at 1M). The expected-draws estimate matched 240 replayed searches within one standard error.
  - Still open: WiFi and NR tails.
  - *WiFi and NR pilot 2026-12-30:* 10⁴ unshaped draws (seeds 1–10,000, the request path's filtered PAPR) for six configurations: NR DL 100 MHz 30 kHz MCS 20 8 MB, NR UL DFT-s-OFDM 20 MHz 30 kHz MCS 2 4 MB, HT 20 MHz MCS 4 4 MB, VHT 160 MHz MCS 9 8 MB, HE 20 MHz MCS 5 4 MB, EHT 320 MHz MCS 0 8 MB. About 9 h of wall time with two MATLAB processes. Unshaped draws take 0.2–0.9 s each.
    - The distributions are right-skewed (skewness +0.7 to +1.1). The measured 1-in-100 level is 0.11–0.37 dB above the pool's own mean + 2.33σ, and the 1-in-1,000 level 0.24–0.86 dB above mean + 3.09σ; the low tail is shorter than a Gaussian's. A Gumbel fit by moments errs the other way, as for SC: fitted to 300–1,000 draws it puts the 1-in-100 level up to 0.30 dB too high. So, as for SC, the tails must be measured, not derived from mean and std.
    - Measured 1-in-100 levels [95% distribution-free interval]: NR DL 12.70 [12.65, 12.74], NR UL 8.42 [8.40, 8.45], HT 12.37 [12.34, 12.43], VHT 12.88 [12.82, 12.93], HE 12.53 [12.50, 12.59], EHT 13.05 [12.99, 13.12] dB.
    - The target tables do not describe a request's file. Table means are above the pool means by 0.66 dB (EHT 320 MHz), 0.37 dB (VHT 160 MHz) and 0.14 dB (NR DL 100 MHz); the other three agree within 0.04 dB. Probable cause, for WiFi: the table measures a fixed 2 ms × 8-packet burst, while a request measures the file's own layout (1–2 packets at 8 MB at these bandwidths) after the loop filter. Not yet checked for NR.
    - Consequence for the request rule (table mean ± 2.5σ, 3,000 attempts): at 0.05 dB tolerance, EHT 320 MHz targets above 13.29 dB (the top 11% of the allowed range) succeed less than 95% of the time, 59% at the top, and NR UL DFT-s-OFDM targets below about 7.2 dB never succeed (the rule allows 7.14 dB; 1 draw in 1,000 is below 7.27 dB). At 0.2 dB tolerance every allowed target is reachable.
    - Shaping barely moves PAPR: −0.04 dB for HT, at most 0.005 dB for the other five (10 seeds each). Unshaped pools describe shaped files.
    - Proposed next step: pools of 1,000 draws for each configuration and file size, and a request rule that allows targets between a pool's 1st and 99th percentile (no assumption about the distribution's shape). About 30 h for the 346 WiFi pools and 300 h for the 1,548 NR pools, so NR in batches across runners or on demand with caching. Rarer targets need larger pools.
  - *NR target table check 2026-12-31:* 200 unshaped draws (seeds 1–200, the request path's filtered PAPR) at MCS 10 for 30 configurations: DL CP-OFDM on all nine channels, UL CP-OFDM and UL DFT-s-OFDM at 5/15, 50/30 and 400/120 MHz/kHz, each at 4 and 8 MB. About 1.2–2.7 s a draw.
    - Cause: [gen_papr_5g_targets.m](Code/5G/gen_papr_5g_targets.m) measures every configuration on a fixed 8 ms burst (`PAPR_TARGET_MS`). A request, like the published files, measures the file's own burst, which `papr_5g_fit_airtime` sets from the file size and sample rate. That burst is 34/68 ms at 5 MHz, 8/17 ms at 20 MHz, 4/8 ms at 50 MHz, 2/4 ms at 100 MHz and 0.75/1 ms at 400 MHz (4/8 MB).
    - Result: a request's mean PAPR depends on the file size, hardly on the bandwidth. DL CP-OFDM is 11.24–11.46 dB at 4 MB and 11.51–11.59 dB at 8 MB on every channel, while the table runs from 10.70 (5 MHz) to 12.17 dB (400 MHz). Pool mean minus table mean: DL −0.71 to +0.85 dB, UL CP-OFDM −0.61 to +0.78 dB, UL DFT-s-OFDM −0.42 to +0.51 dB. The table is right only where the burst is about 8 ms (20 MHz at 4 MB, 50 MHz at 8 MB: within 0.06 dB).
    - Model: the gap fits a + b·log₁₀(burst / 8 ms) within 0.02–0.08 dB at every point: DL a = 0.05, b = 0.77; UL CP-OFDM a = 0.10, b = 0.71; UL DFT-s-OFDM a = 0.07, b = 0.48. Pool σ is 0.23–0.44 dB, close to the table's.
    - Consequences:
      - **The "mean" target.** At 5 MHz and 8 MB the table mean is below the pool's 2nd percentile in all three waveforms (2.0–2.2σ low). At 400 MHz it is 1.2–1.9σ high.
      - **The ±2.5σ rule is off-centre.** 5 MHz DL 8 MB allows 9.54–11.86 dB against draws spanning 10.94–12.67 dB (2nd–98th percentile). 400 MHz DL 4 MB allows 11.32–13.02 dB against 10.87–12.42 dB.
      - **The published NR files** were matched to the 8 ms table mean, so they agree with the article's statistic. In their own configuration's spread they sit up to about 2σ off centre: a 400 MHz 4 MB file in about the top 3%, a 5 MHz 8 MB file in about the bottom 2%. This needs documenting, not regenerating.
    - Options for the NR request rule: (A) 1,000-draw pools as for WiFi (weeks on this machine; 200 draws each, a rough p2–p98, about 3–4 days with two processes); (B) shift the table's mean and range per waveform and size with the log-length fit, after checking that it holds across MCS (only MCS 10 drawn; about 2 h); (C) keep the rule and state the caveat. *Decided 2026-12-31:* C for v1.3.0 (caveat in the release notes); B proposed next.
    - Scripts and pools (scratch, not committed): `draws.m`, `bursts.m` and `analyze.py`.
  - *WiFi pools 2027-01-01:* [pa_wifi_tails.m](Code/WiFi/pa_wifi_tails.m) drew 1,000 unshaped candidates (seeds 1–1,000, the request path's filtered PAPR, `stats.p0` of [papr_shape_loop.m](Code/WiFi/papr_shape_loop.m)) for all 173 WiFi configurations at 4 and 8 MB: 346 pools in [Code/WiFi/tail_pools](Code/WiFi/tail_pools), summarized in [Code/WiFi/wifi_papr_tails.csv](Code/WiFi/wifi_papr_tails.csv) (mean, σ, 1st/2nd/98th/99th percentiles with 95% distribution-free intervals, extreme draws with their seeds, and the table's mean and σ). About 37 h with two MATLAB processes (a third, the NR check, ran beside them for part of it). The pool code reproduces the pilot's draws exactly.
    - Pool mean minus table mean: −0.92 to +0.38 dB (median −0.25). As for NR, it depends on bandwidth and file size, because the table measures a fixed 2 ms × 8-packet burst and a request the file's own: +0.17 to +0.38 dB at 20 MHz 8 MB, within 0.1 dB at 20 MHz 4 MB and 40 MHz 8 MB, −0.65 to −0.92 dB at 320 MHz 4 MB.
    - Right-skewed, as in the pilot: the 98th percentile lies a median 0.94 dB above the mean, the 2nd 0.64 dB below it. The p2–p98 range is 1.4–2.6 dB wide; its edges are uncertain by a median ±0.12 dB (up to ±0.35 dB) at 1,000 draws.
    - New WiFi request rule: a dB target must lie within a pool's p2–p98 range, rounded inward to 0.01 dB (`WIFI.poolRange` in [docs/request-rules.js](docs/request-rules.js)), checked on the Generate page and by [scripts/wifi_request.js](scripts/wifi_request.js). Chosen on 10 independent 1,000-draw slices of the pilot pools: at tolerances 0.02–0.2 dB every p2–p98 target succeeded within 3,000 attempts with probability at least 0.96, against 0.45 for p1–p99. The table mean lies inside the range for all 346 rows, so a "mean" request stays reachable. Configurations without a pool row fall back to the ±2.5σ rule. Tested in Edge, Firefox and WebKit ([scripts/test_generate_page.py](scripts/test_generate_page.py)).
    - Still open: NR (see the check above); the "mean" target still means the table's mean, which is off-centre in the pool where the gap is large.
- Measurement: EVM or ACLR averaged over a whole file barely registers one rare peak. The README and browser must recommend a peak-local metric (EVM or gain error in a window around the peak; recovery afterwards) or the files will look harmless. *README note added 2026-12-13* ("Measuring a rare-peak signal", under Generate a signal): find and align the peak, report EVM in a window around it and gain compression at it beside the whole-loop figures, report recovery afterwards, and state that the loops are for PAs measured without CFR. Its worked example: 10 symbols at −25 dB EVM in a 1,000-symbol loop at −40 dB give −38.8 dB over the loop. *On the Generate page 2026-12-13:* every result gives the peak's sample and symbol index (from 0), and a rare-peak result (a rarity target, or a PAPR at or above the 1-in-100 level) adds a short "Measuring it" note naming that sample, linked to the README section. Checked by [scripts/test_generate_page.py](scripts/test_generate_page.py): the index matches the published file's largest sample, and the note appears for a 1-in-1,000 loop but not for the library's typical loop.
- Context: deployed NR radios apply crest-factor reduction (about 7–8 dB). Frame these as validation signals for PAs measured without CFR, not as typical-use signals.

**Done when.** SC, WiFi and NR configurations in a representative subset carry `p99` and `p99.9` variants (and `p99.99` where the cost allows), with per-burst percentile targets in the target tables, a peak-local measurement recommendation in the README, and the variants filterable in the browser.

### 13. Matched-statistics ensembles and DPD train/test splits

**Goal.** For a representative subset of configurations, publish K independent realizations (K ≈ 8–16) matched to the same statistics but with different trajectories, so a PA or DPD result can be reported as a spread across trajectories rather than a single number.

**Why.** Two files with the same PAPR can stress a PA very differently: memory effects, bias-network droop and GaN charge trapping respond to how long the envelope stays high and how closely peaks cluster, not to the peak alone. Much of the DPD literature also trains and evaluates on the same looped file, which overstates performance. A standard split (train on realization 1, report the spread over realizations 2…K) would make DPD results comparable.

**Notes.**

- Match more than the scalar PAPR: the mean power, and the CCDF at several levels (for example 10⁻², 10⁻³, 10⁻⁴).
- Publish, but do not match, trajectory descriptors that show the ensemble really differs: dwell time above (peak − 3 dB), peak clustering (spacing between the largest peaks), and envelope slew rate near peaks.
- Size: the repository is already about 14 GB. Ship ensembles for one configuration per family (for example WiFi 6/7 80 MHz high MCS, NR DL 100 MHz 256QAM, SC 64QAM α = 0.25) and publish the seeds so the rest can be regenerated; item 14 makes that regeneration one click.
- Every member is a publication reference and gets the full validation pass.

**Done when.** The subset ships with K matched realizations each, the matching tolerances and the trajectory descriptors are reported per member, and the README states the recommended DPD train/test protocol.

### 14. Generate a signal on demand; store only its recipe, with a permanent ID

**Goal.** In the signal browser, a user picks a configuration and a target PAPR (as dB or as a percentile, item 12), gets the file, and can register it. The library never stores the samples, only the **recipe** that regenerates them byte for byte, under a permanent ID that a paper can cite.

**Why.** Items 12 and 13 multiply the number of useful files far beyond what the repository can hold. A recipe is a few hundred bytes; a verified recipe plus a hash is as good as the file for cross-referencing.

**Design.**

- **Recipe:** generator method and version, the git commit of the generator, the RNG algorithm, the parameters, the requested target, the accepted seed (and column), the measured PAPR, and the SHA-256 of the output file. Only the accepted seed is stored; the search is never replayed.
- **ID:** a hash of the canonical recipe (for example `PASIG-sc-7f3a9c2e41`). Anyone can recompute it, so it cannot be forged or reassigned, and the static site can show it immediately.
- **Registry:** append-only `registry/<id>.json` in the repository, archived with every Zenodo release, so a citation reads "PASIG-…, registry in doi:10.5281/zenodo.…" and survives GitHub.
- **Registration without a backend:** the site stays static. "Register" opens a pre-filled GitHub issue with the recipe; a GitHub Action regenerates the file with the reference implementation, checks the PAPR and the hash, runs the usual validation, commits the record and replies with the ID. No ID is issued without an independent regeneration.
- **Determinism:** ECMAScript allows `Math.sin`, `Math.cos`, `Math.exp`, `Math.log` to differ between engines; `+ − × ÷` and `Math.sqrt` are exact. The browser generator therefore uses its own MT19937, its own trig, a fixed-order FFT and only exact operations on the signal path, so Chrome, Firefox, Safari and Node write the same bytes. The JavaScript generator is the reference for registered recipes; MATLAB agreement is checked to float32 precision, not to the byte.
- **WiFi and NR:** their generators depend on MATLAB's WLAN and 5G Toolboxes, which cannot run in a browser and should not be reimplemented. For these the browser only *requests* a file; the Action runs MATLAB (free for public repositories) and attaches the result to the issue. The recipe then also pins the MATLAB release.

**Steps.**

1. SC generator in JavaScript (`docs/sc-gen.js`), ported from [pa_sc_loop.m](Code/SC/pa_sc_loop.m), checked against the published SC files (which record their seed and column). *Built 2026-12-11:* [docs/sc-gen.js](docs/sc-gen.js), checked by [scripts/test_sc_gen.js](scripts/test_sc_gen.js) (report: [Validation/sc_js_port.csv](Validation/sc_js_port.csv)). MATLAB's RNG, `randi` bits and `qammod` Gray mapping are reproduced exactly; 212 of 250 files regenerate byte-identical, the other 38 differ in at most 1 sample in 800,000 by one float32 ulp at full scale (2⁻²⁴); replaying `pa_sc_loop.m`'s search from the config seed lands on the published seed and column for all 250. The cross-engine claim (same bytes in Firefox and Safari as in V8) was by construction only, since only V8 was available. *Tested 2026-12-29:* [scripts/test_generate_page.py](scripts/test_generate_page.py) takes `--browser firefox` and `--browser webkit` (Playwright's Firefox and WebKit 26.5, Windows); all 47 checks pass in Edge, Firefox and WebKit. The library seed and target reproduce the published 1k 64-QAM α 0.25 file byte for byte in SpiderMonkey and JavaScriptCore as in V8, and the rarity search, records, links, request buttons (947 configurations) and copy buttons work in each. A draw takes about 18 ms in Firefox and WebKit against about 3 ms in Edge; the page's time estimate is measured per browser, so it stays right. Firefox and WebKit cannot grant clipboard access in Playwright, so there the test records the text the page hands to `writeText` (the real call still runs); a new check fails if any copy falls back to the prompt. *Still open:* Safari itself (WebKit on Windows is the engine, not the browser; macOS or iOS needed). A 1M-symbol loop takes 6–40 s in V8 and about 200 MB, so the page should run it in a Web Worker: *it does, since the page was built (2026-12-11, [generate-worker.js](docs/generate-worker.js)); checked 2026-12-29* with a 1M-symbol 64-QAM α 0.25 search from the library seed to the library mean: Edge 12 s, Firefox 12–13 s (three runs), WebKit 19 s, the longest main-thread pause 79–272 ms, so the page stays responsive. All three give the same ID (`pasig-sc-2de7df8dab49`, seed 64258892 column 1, the published file's), so the cross-engine bytes hold at 1M too; that file is one of the 38 that differ from MATLAB's by one float32 step in one value. One earlier round was slow everywhere (Edge 21 s, Firefox 321 s with a 7 s pause) and did not recur, most likely load on the machine. The 200 MB was not measured.
2. Recipe format, canonical serialization and ID; the registry folder; the verification Action, for SC only. *Built 2026-12-11:* [docs/recipe.js](docs/recipe.js) (identity, RFC 8785 canonical JSON, ID = `pasig-sc-` + 12 hex of its SHA-256), [scripts/pasig_recipe.js](scripts/pasig_recipe.js) (`make`, `make --search`, `verify`), [registry/README.md](registry/README.md), the [issue form](.github/ISSUE_TEMPLATE/register-recipe.yml) and [workflow](.github/workflows/register-recipe.yml). Tested locally: a recipe for a published file hashes to that file (`pasig-sc-a73e18dbb31b` = the 1k 64QAM α 0.25 `papr=avg` file); a wrong hash, ID, seed, target, length, order or extra field is rejected. *Run on GitHub 2026-12-12:* with the `recipe` label created and "Allow GitHub Actions to create and approve pull requests" enabled, two test issues were verified and registered: [#18](https://github.com/noyades/PA-standard-sig/issues/18) gave `pasig-sc-4eaef52e866d` (64QAM α 0.25 1k, 1 in 1,000) and [#21](https://github.com/noyades/PA-standard-sig/issues/21) gave `pasig-sc-ae28327ed4b4` (16QAM α 0.35 10k, 1 in 100). In each run the workflow regenerated the same SHA-256 as the local run, commented on the issue and opened the registry pull request. A sparse checkout (docs, scripts, registry, Code/SC) cut a run from about 5 minutes to 7 s. Opening a labelled issue starts two runs (opened, labeled); the concurrency group cancels one. *Still open:* whether to register the 250 published SC files as recipes, so library files also carry IDs, is undecided.
3. Browser page: configuration, target (dB or percentile, with the estimated search time), generate, download, register. *Built 2026-12-11:* [docs/generate.html](docs/generate.html) with [generate.js](docs/generate.js) and a Web Worker ([generate-worker.js](docs/generate-worker.js)): configuration, dB target with the library's mean/std and `papr=avg`/`papr=max` shortcuts, search with progress and Stop, download of the file and recipe, a prefilled registration issue, `?recipe=` links that regenerate a signal without the registry, and `?id=` links that regenerate a registered one. Tested end to end in Edge (Playwright): the library seed and `papr=avg` target reproduce the published 1k 64QAM α 0.25 file byte for byte. Percentile targets wait for item 12's measured tails.
4. Percentile targets for SC (item 12), then WiFi and NR through the Action. *SC tails measured and offered as targets on the page 2026-12-12* ([Code/SC/sc_papr_tails.csv](Code/SC/sc_papr_tails.csv), see item 12). WiFi and NR remain.
5. WiFi and NR through the Action: can a hosted runner run the library's MATLAB generators? *Probed 2026-12-15* with [.github/workflows/mc-generate-probe.yml](.github/workflows/mc-generate-probe.yml) (manual run: one WiFi or NR DL case, or `heavy-set`). It installs MATLAB R2026a with the WLAN or 5G Toolbox through `matlab-actions/setup-matlab` (no licence token on a public repository, 1.5–2 min), regenerates a library configuration with its own generator, and runs `validate_wifi_file` / `validate_5g_file` on the new and the published file. Four cases, all passing every check the published file passes ([run 1](https://github.com/noyades/PA-standard-sig/actions/runs/49671362367), [run 2](https://github.com/noyades/PA-standard-sig/actions/runs/49679779751)):

   | Case | Generate | Attempts | Validate both | Data PAPR − target | Data EVM (new / published) |
   |---|---|---|---|---|---|
   | WiFi 6 MCS 7 80 MHz 4 MB | 2m47s | 24 | 3m26s | +0.014 dB | −108.4 / −108.0 dB |
   | WiFi 7 MCS 0 320 MHz 8 MB | 7m58s | 189 | 7m21s | +0.021 dB | −115.8 / −115.7 dB |
   | WiFi 5 MCS 9 160 MHz 8 MB | 2m19s | 3 | 4m03s | −0.048 dB | −91.6 / −91.6 dB |
   | NR DL MCS 20 100 MHz 30 kHz 8 MB | 4m08s | 2 | 0m13s | −0.035 dB | −108.9 / −108.5 dB (8 of 8 slots bit-exact) |

   WiFi 7 320 MHz MCS 0 has the widest PAPR spread in the library (σ 0.57 dB), so a mean ±0.05 dB request costs at most about 20 minutes of runner time, far inside the 6-hour job limit. `ubuntu-latest` has moved past the Ubuntu MathWorks supports for R2026a (setup-matlab warned), so the runner is pinned to `ubuntu-24.04`. *Still open:* (a) the request path itself (issue form → Action → file attached): *built for NR 2026-12-17, first run on GitHub 2026-12-18; built for WiFi 2026-12-24, first run on GitHub the same day*, see below; (b) permanent IDs for WiFi: the published WiFi files record no seed. *Seeded generators built 2026-12-22* (branch `wifi-seeds`): [papr_wifi_setup](Code/WiFi/papr_wifi_setup.m), [papr_wifi_candidate](Code/WiFi/papr_wifi_candidate.m) (payload bits, then scrambler init, from one Mersenne Twister seed; the global generator is left alone), [papr_wifi_export](Code/WiFi/papr_wifi_export.m), [papr_wifi_sidecar](Code/WiFi/papr_wifi_sidecar.m) and [papr_wifi_regenerate](Code/WiFi/papr_wifi_regenerate.m); the four `pa_wifi_*.m` generators use them, draw a seed per attempt and write a `.json` sidecar beside each file, and `PAPR_SIG_DIR` redirects their output. `check_5g_regen` dispatches WiFi sidecars to the WiFi regenerator. Tested locally (Windows, R2026a): one file per standard (HT MCS 4 20 MHz, VHT MCS 9 80 MHz, HE MCS 5 20 MHz, EHT MCS 0 20 MHz, 4 MB) regenerated byte-identical from its sidecar and passed `validate_wifi_file` (out-of-band about −155 dB; the generators' own receiver check gave about −67 dB EVM with no bit errors, but that check adds −70 dBc of noise and reads about −67 dB on every library file, so it does not measure the file); `papr_wifi_setup` gives the right export length for all 346 published WiFi files. *Still open:* the published files get seeds only by regenerating the WiFi library (a library-wide change, undecided); the WiFi request path does not need them (see below); (c) rare targets: WiFi and NR tail targets must come from a measured pool, as for SC. A per-request 1-in-1,000 search would fit the job limit (about 1 h for WiFi 7 320 MHz at 0.4 s a draw, measured 2026-12-29), but the allowed range has to come from measured tails: *pilot 2026-12-30*, see item 12; (d) NR uplink is not in the probe; *run through the request path 2026-12-28 (DFT-s-OFDM, `pasig-nr-989446a6e0c8`), see below*.

   *NR regeneration from the sidecar seed, 2026-12-16/17:* [Code/5G/papr_5g_regenerate.m](Code/5G/papr_5g_regenerate.m) repeats `pa_5G_dl`/`pa_5G_ul`'s export steps for the accepted seed only (shaping is a fixed function of the candidate; the search's statistics only decide whether to shape), and [Code/5G/check_5g_regen.m](Code/5G/check_5g_regen.m) compares the result with the file. All 1,548 published NR sidecars record the current pipeline (`papr_cp_shape+crossfade`). On 17 files (every 97th in `git ls-files` order plus DL MCS 20 100 MHz 30 kHz 8 MB: DL, UL CP-OFDM and DFT-s-OFDM, 5–400 MHz, 4 and 8 MB, 23–195 s each):

   | Where (MATLAB R2026a) | Byte-identical to the published file | Largest difference | PAPR difference |
   |---|---|---|---|
   | This machine (Windows), where the files were made | 17 of 17 | 0 | 0 |
   | Ubuntu 24.04 runner, [run 1](https://github.com/noyades/PA-standard-sig/actions/runs/49775735891) | 0 of 17 (13 to 816,368 values per file) | 2⁻²⁸ of full scale | < 10⁻¹⁴ dB |
   | Ubuntu 24.04 runner, [run 2](https://github.com/noyades/PA-standard-sig/actions/runs/50029820118) | 0 of 17; same SHA-256 as run 1 for 17 of 17 | as run 1 | as run 1 |
   | Ubuntu 24.04 runner, [run 3](https://github.com/noyades/PA-standard-sig/actions/runs/50045503306) (2 of the files) | 0 of 2; **different** SHA-256 from runs 1 and 2 (2,134 and 3,240 values differ, against 2,120 and 3,196) | 2⁻²⁸ of full scale | < 10⁻¹⁴ dB |

   The last bits of the double-precision FFTs differ between machines (Windows against Linux, and between runner instances, presumably different CPU models; GitHub does not report them) and flip some float32 values by less than one step. *Consequence for NR recipes:* there is no machine-independent byte reference, not even the Action. An NR recipe's ID must be the hash of the recipe (configuration, seed, generator commit, MATLAB release), not of the output; registration regenerates on the runner and accepts the file if every value is within 2⁻²⁴ of full scale and the PAPR within 10⁻⁶ dB of the recorded file (`nr-regen`'s pass criterion), and the recipe records the SHA-256 of the file it was made from as a checksum of that file only. This differs from SC, whose generator uses only exact operations and so is byte-identical everywhere.
   *NR request path, built 2026-12-17:*
   - **Request:** the [issue form](.github/ISSUE_TEMPLATE/request-nr.yml) takes the link and waveform, bandwidth, subcarrier spacing, MCS, size and PAPR target ("mean" or dB within 2.5σ, tolerance 0.02–0.2 dB). [scripts/nr_request.js](scripts/nr_request.js) `parse` checks it against [papr_5g_targets.csv](Code/5G/papr_5g_targets.csv); the issue body reaches it only through an environment variable, and only numbers and fixed strings leave it. Tested on good and bad bodies (out-of-range target, unmeasured configuration, injection in the MCS field, unknown link, bad tolerance).
   - **Generation:** [papr_5g_request.m](Code/5G/papr_5g_request.m) searches candidate seeds from a stream seeded by the issue number. [papr_5g_regenerate.m](Code/5G/papr_5g_regenerate.m) was split into [papr_5g_setup](Code/5G/papr_5g_setup.m), [papr_5g_candidate](Code/5G/papr_5g_candidate.m) and [papr_5g_export](Code/5G/papr_5g_export.m) so the search and regeneration share one code path; three published files still regenerate byte-identical after the split. It writes the file and a sidecar in the generators' format.
   - **Record:** the [request-nr workflow](.github/workflows/request-nr.yml) validates the file with `validate_5g_file`, regenerates it from its seed in the same run, and builds the record with `nr_request.js record`: ID `pasig-nr-` + 12 hex of the recipe (configuration, seed, commit, MATLAB release), the file's SHA-256 as a checksum only. It uploads the file, sidecar and record as a 90-day artifact, opens a registry pull request (`registry/nr/`) and comments on the issue. `papr_5g_regenerate` also reads a record, so a file can be rebuilt after the artifact expires.
   - **Who can run it:** runs start only for the owner, members and collaborators, or once a maintainer adds `approved`; one at a time.
   - **Tested locally** (Windows, R2026a): DL CP-OFDM MCS 2, 20 MHz / 30 kHz, 4 MB at the library mean (11.2146 ± 0.05 dB) hit 11.1745 dB on attempt 3 in 1 minute, passed `validate_5g_file`, regenerated byte-identical from its sidecar and from its record (`pasig-nr-0e2d5f8d5bde` there, not registered).
   - **Run on GitHub 2026-12-18:** with the `nr-request` and `approved` labels created, test issue [#31](https://github.com/noyades/PA-standard-sig/issues/31) (the configuration tested locally) gave `pasig-nr-2c46aea79887`, registered by [#32](https://github.com/noyades/PA-standard-sig/pull/32). [Run 50295337260](https://github.com/noyades/PA-standard-sig/actions/runs/50295337260) took 4 min 28 s (MATLAB setup about 1.5 min): search seed 31 found seed 952499 on attempt 7, PAPR 11.2378 dB (target 11.2146 ± 0.05), `validate_5g_file` passed (EVM −96.6 dB, out-of-band −153.7 dB), the same-run regeneration passed, and the workflow commented on the issue and opened the registry pull request. The second run, from the `labeled` event, was skipped by the gate as intended. *Cross-check on Windows:* the artifact's SHA-256 matched the record; regenerating it from its sidecar and from the registry record gave 4,013 of 1,048,576 values different, at most about 2⁻⁴² of full scale, PAPR difference 0 and 4.2×10⁻⁸ dB (the record's 6-decimal rounding): within tolerance, not byte-identical, as expected across machines.
   - **Uplink run on GitHub 2026-12-28:** test issue [#43](https://github.com/noyades/PA-standard-sig/issues/43) (UL DFT-s-OFDM MCS 2, 20 MHz / 30 kHz, 51 RB, 4 MB at the mean) gave `pasig-nr-989446a6e0c8`, registered by [#44](https://github.com/noyades/PA-standard-sig/pull/44). [Run 52336346385](https://github.com/noyades/PA-standard-sig/actions/runs/52336346385) took 7 min 43 s from the issue (queue included): search seed 43 found seed 638653 on attempt 2, PAPR 7.7719 dB (target 7.7440 ± 0.05), `validate_5g_file` passed (EVM −96.6 dB, out-of-band −153.5 dB), the same-run regeneration passed, and the `labeled` run was skipped by the gate. *Cross-check on Windows:* the artifact's SHA-256 matched the record, the record in #44 matched the artifact, and the ID recomputed from its identity; regenerating the file from its sidecar and from the registry record gave 460 of 1,048,576 values different, at most 2⁻⁴¹ of full scale, PAPR difference 8.9×10⁻¹⁶ and −2.4×10⁻⁷ dB (the record's rounding): within tolerance, not byte-identical. `validate_5g_file` on the downloaded file passed locally (4 of 4 transport blocks pass CRC, 16 of 16 slots bit-exact). Both links and both waveforms of the NR request path have now run on GitHub. (The Generate page's request section: built 2026-12-25, below.)
   *WiFi request path, built 2026-12-24* on the seeded generators (item (b)), as for NR:
   - **Request:** the [issue form](.github/ISSUE_TEMPLATE/request-wifi.yml) takes the standard (WiFi 4 to 7), bandwidth, MCS, size (4 or 8 MB) and PAPR target; [scripts/wifi_request.js](scripts/wifi_request.js) `parse` checks it against [papr_targets.csv](Code/WiFi/papr_targets.csv). The helpers both request scripts use moved to [scripts/request_common.js](scripts/request_common.js); `nr_request.js` gives the same output as before on six good and bad requests, and rebuilds the record of run 31 with the same ID, `pasig-nr-2c46aea79887`.
   - **Generation and record:** [papr_wifi_request.m](Code/WiFi/papr_wifi_request.m) searches seeds from a stream seeded by the issue number and writes the file and sidecar under the generators' names; the [request-wifi workflow](.github/workflows/request-wifi.yml) validates it with `validate_wifi_file`, regenerates it from its seed, builds the record (`pasig-wifi-` + 12 hex of the recipe; `registry/wifi/`) and opens the registry pull request. `validate_wifi_file` fails a file more than 0.06 dB from the library mean (`papr-target`); for a dB target that one failure is set aside and the PAPR is checked against the requested target. `papr_wifi_regenerate` also reads a record. Label `wifi-request`.
   - **Tested locally** (Windows, R2026a), the workflow's MATLAB command verbatim: WiFi 6 MCS 5 20 MHz 4 MB at the mean (11.4142 ± 0.05 dB) hit 11.3887 dB on attempt 12 in 102 s; WiFi 4 MCS 4 20 MHz 8 MB at 11.6 ± 0.1 dB (0.9σ above the mean) hit 11.5017 dB on attempt 8 in 251 s. Both passed validation (the second with only `papr-target` set aside, as intended; a mean request with that failure is still rejected), regenerated byte-identical from their sidecars and from their records, and gave records `pasig-wifi-006bdc8ccee9` and `pasig-wifi-52b251cfaac3` there (not registered).
   - **Run on GitHub 2026-12-24:** with the `wifi-request` label created, test issue [#38](https://github.com/noyades/PA-standard-sig/issues/38) (WiFi 6 MCS 5 20 MHz 4 MB at the mean, as tested locally) gave `pasig-wifi-f2004ee365d8`, registered by [#39](https://github.com/noyades/PA-standard-sig/pull/39). [Run 51687815486](https://github.com/noyades/PA-standard-sig/actions/runs/51687815486) took 4 min 47 s: search seed 38 found seed 736966 (scrambler init 12) on attempt 4, PAPR 11.4342 dB (target 11.4142 ± 0.05), `validate_wifi_file` passed (data EVM −84.3 dB, out-of-band −155 dB), the same-run regeneration passed, and the workflow commented on the issue and opened the registry pull request. The second run, from the `labeled` event, was skipped by the gate. *Cross-check on Windows:* the artifact's SHA-256 matched the record, the record in #39 matched the artifact, and the ID recomputed from its identity with `docs/recipe.js`; regenerating the file from its sidecar and from the registry record gave 175,740 of 1,048,576 values different, at most 2⁻⁴⁰ of full scale, PAPR difference −1.8×10⁻¹⁵ and 3.0×10⁻⁸ dB (the record's 6-decimal rounding): within tolerance, not byte-identical, as for NR. `validate_wifi_file` on the downloaded file passed locally with the same figures. The −67 dB of the local seed test was the generators' own receiver check, which adds −70 dBc of noise, not `validate_wifi_file`'s data EVM, so the two are not comparable. *Spread across seeds, measured 2026-12-28 (Windows, R2026a):* 33 files made as a request makes them (setup, candidate shaped, export) and run through `validate_wifi_file`; seed 736966 rebuilt this file (−84.29 dB). Data EVM, mean, std, range, and the perfect-packet floor (selfTestDataEvmDb): HE MCS 5 20 MHz, 9 seeds, −85.8 dB, 1.42 dB, −87.9 to −84.3, floor −86.9; HT MCS 4 20 MHz, 8 seeds, −72.9 dB, 0.19 dB, −73.2 to −72.7, floor −72.8; VHT MCS 9 80 MHz, 8 seeds, −88.3 dB, 0.16 dB, −88.6 to −88.1, floor −88.4; EHT MCS 0 20 MHz, 8 seeds, −87.4 dB, 0.42 dB, −88.2 to −86.9, floor −87.7. Every file passed the EVM check. HT sits at its pipeline floor whatever the seed. HE spreads most. Its nine seeds seemed to fall in two groups, but *40 more seeds (2026-12-29)* show one continuous spread: file data EVM (the worse of the two packets, as the check reports) −85.4 dB mean, 1.21 dB std, −87.6 to −82.7 dB; packet 1 −85.9 ± 1.43 dB, packet 2 −86.2 ± 1.16 dB, the two uncorrelated (0.10). This file, at −84.3 dB, is ordinary. *Cause:* the HE check divides every data symbol by a per-subcarrier channel estimate from the HE-LTF, so the shaping's fit error on the HE-LTF samples is repeated in every symbol. On protected samples that error varies by seed (−73.8 ± 1.46 dB, −76.8 to −70.9) and correlates with EVM at about 0.5, while the data-field fit error barely varies (−74.4 ± 0.19 dB) and does not correlate. The shaping's least squares is at its floor, not stopped early: on four seeds, 3,000 iterations instead of 300 moved the residual only from 3.0 to 2.8 × 10⁻⁴, improved the HE-LTF fit by up to 4 dB and narrowed packet-1 EVM from a 3.6 to a 1.9 dB range, at about ten times the shaping time. Not changed: every file passes, and a different iteration count would change every file a recorded seed rebuilds. *Margin:* the worst seed (−82.7 dB) is 4.2 dB above the floor; 4 of 40 are more than 3 dB above it and pass only by being below −80 dB.
   *Generate page request section, built 2026-12-25:* [docs/generate.html](docs/generate.html) gains "Request a file" for WiFi and 5G NR ([docs/generate-request.js](docs/generate-request.js)). It lists only the configurations the library has measured, read from the same target tables, shows each one's mean, std, loop count and requestable range, checks the target and tolerance, and opens the request issue form with every field filled in (GitHub fills issue form fields from query parameters named by field id; the public-record box is left to the requester). What may be requested (form labels and choices, tolerance, sizes, the 2.5σ limit, the table lookups) moved to [docs/request-rules.js](docs/request-rules.js), which the page and both request parsers use, so they cannot drift; the parsers give the same output as before on 22 good and bad requests. A WiFi or NR ID in the page's Regenerate box now points to its registry record and MATLAB regenerator instead of failing as "not an ID". [scripts/test_generate_page.py](scripts/test_generate_page.py) checks it in Edge: all 947 measured configurations (173 WiFi, 774 NR) are offered, every link they give is accepted by the workflows' own parsers, out-of-range targets and tolerances block the link, and the rest of the page's checks still pass. *Fixed 2026-12-27:* on the live page the form's dropdowns (standard or link, bandwidth, spacing, size) came up empty: GitHub fills only text fields from a link (its docs mention no dropdown prefill; a dropdown's `default` is fixed in the template). Those fields are now text inputs that list their choices; the parsers also accept short forms ("WiFi 6", "HE", "802.11ax", "DL", "UL DFT-s-OFDM"), matched with case, spaces and punctuation ignored, still only ever to one of the fixed choices, and give the same output as before on the 22 requests. The page test now also checks that every field a link fills is a text input (it fails on the old forms). Checked on the live page 2026-12-28: the button opens the form with every field filled.

**Done when.** A user can generate an SC file at a requested PAPR in the browser, register it, and receive a permanent ID whose recipe regenerates the same bytes in any browser and in the Action; WiFi and NR requests are served through the Action.
