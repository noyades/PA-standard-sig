# scripts/build_manifest.py
import os
import csv
import json
import re

from signal_analysis import catalog_papr

MANIFEST_FILE = os.path.join("docs", "manifest.json")

# Define aliasing rules for multi-carrier standards
ALIAS_CONFIGS = [
    {
        "source_prefix": "wifi4",
        "alias_standard": "WiFi5",
        "max_mcs": 7,
        "allowed_bw": [20, 40],
        "note": "WiFi 5 at MCS 0–7 (20/40 MHz) shares identical waveforms with WiFi 4."
    },
    {
        "source_prefix": "wifi6",
        "alias_standard": "WiFi7",
        "max_mcs": 9,
        "allowed_bw": [20, 40, 80, 160],
        "note": "WiFi 7 configurations at these MCS/BW rates map directly to corresponding WiFi 6 waveforms."
    }
]


# PAPR is measured by scripts/signal_analysis.py, which is also what
# scripts/ingest_submission.py and the browser-side preview in
# docs/contribute.js implement. Keeping one definition is what makes a
# contributed signal comparable with a curated one.


def format_fig_name(filename):
    name = filename.replace(".png", "").replace(".jpg", "").replace("_", " ")
    if "constellation" in name.lower():
        return "Constellation Heatmap"
    elif "derivative envelop" in name.lower():
        return "Derivative Envelope Histogram"
    elif "derivative phase" in name.lower():
        return "Derivative Phase Histogram"
    elif "envelop" in name.lower():
        return "Envelope Histogram"
    elif "phase" in name.lower():
        return "Phase Histogram"
    return name.title()


# sc_4096qam_rrc_alpha=0.45_sym=1M_osf=4_papr=avg.bin
# Every field the catalog needs is in the name, mirroring the Wi-Fi and 5G NR
# convention, so a file that leaves its directory keeps its description.
# A single-carrier file has no sample rate of its own; osf is what lets the
# browser turn a user-chosen rate into a symbol rate and occupied bandwidth.
# papr=avg is the average PAPR for that length, papr=max matches a 1M-symbol
# waveform. Files renamed from the old layout are listed in
# Signals/Single Carrier/sc_rename_map.csv (written by scripts/rename_sc.py).
SC_SIGNAL_RE = re.compile(
    r"^sc_(?P<order>\d+)qam_(?P<filter>[a-z]+)_alpha=(?P<alpha>\d+(?:\.\d+)?)"
    r"_sym=(?P<sym>\d+[kM]?)_osf=(?P<osf>\d+(?:\.\d+)?)_papr=(?P<papr>avg|max)"
    r"\.(?:bin|csv)$", re.I)
SC_PAPR_VARIANT = {"avg": "Average PAPR", "max": "Max PAPR (1M-symbol)"}


# -----------------------------------------------------------------
# WiFi figure indexing
# -----------------------------------------------------------------
# Figures are indexed from the Figures/ tree in their own right rather than
# being guessed at from a signal filename. The previous MC branch built one
# hard-coded constellation path per signal and checked whether it existed;
# that path never matched (Wi-Fi 4 constellations carry a GI=Long field, and
# Wi-Fi 5 figures live under their own directory), so every WiFi figure in the
# repository was silently absent from the published site.
#
# Each pattern below is anchored and named, so a figure dropped into
# Figures/WiFi/<standard>/ is picked up on the next manifest build with no code
# change. .github/workflows/pages.yml runs this script on every push to main,
# so committing a figure is enough to publish it.

FIGURE_ROOT = os.path.join("Figures", "WiFi")
FIGURE_EXTENSIONS = (".png", ".jpg", ".jpeg", ".svg")

STANDARD_BY_PREFIX = {
    "wifi4": "WiFi4",
    "wifi5": "WiFi5",
    "wifi6": "WiFi6",
    "wifi7": "WiFi7",
}

STAT_LABELS = {
    "env": "Envelope PDF",
    "denv": "Envelope Derivative PDF",
    "pha": "Phase PDF",
    "dpha": "Phase Derivative PDF",
}

# Order used when a card lists several figures.
KIND_ORDER = [
    "Constellation",
    "PAPR PDF",
    "PAPR CCDF",
    "PAPR PDF sweep",
    "Envelope PDF",
    "Envelope Derivative PDF",
    "Phase PDF",
    "Phase Derivative PDF",
]

# Bandwidth is matched with an optional CBW prefix because the statistics
# figures embed the channel-bandwidth string ("bw=CBW160") while the PAPR
# figures embed the plain number ("bw=160"). The doubled underscore in
# "_pdf__mcs=" is a legacy filename quirk, tolerated by "_+".
FIGURE_PATTERNS = [
    (re.compile(
        r"^(?P<prefix>wifi\d)_Constellation_mcs=(?P<mcs>\d+)_bw=(?P<bw>\d+)"
        r"(?:_GI=(?P<gi>[A-Za-z]+))?_osf=(?P<osf>\d+)_(?P<mem>\d+MB)$", re.I), "Constellation"),
    (re.compile(
        r"^(?P<prefix>wifi\d)_PAPRPDF(?:_(?P<mode>data|full))?"
        r"_mcs=(?P<mcs>\d+)_bw=(?P<bw>\d+)$", re.I), "PAPR PDF"),
    (re.compile(
        r"^(?P<prefix>wifi\d)_PAPRCCDF(?:_(?P<mode>data|full))?"
        r"_mcs=(?P<mcs>\d+)_bw=(?P<bw>\d+)$", re.I), "PAPR CCDF"),
    (re.compile(
        r"^(?P<prefix>wifi\d)_(?P<stat>env|denv|pha|dpha)_pdf_+"
        r"mcs=(?P<mcs>\d+)_bw=(?:CBW)?(?P<bw>\d+)$", re.I), "STAT"),
    (re.compile(
        r"^(?P<prefix>wifi\d)_mcs=mcs=(?P<lo>\d+)(?:-(?P<hi>\d+))?_papr_pdf$", re.I), "PAPR PDF sweep"),
]


def describe_figure(kind, groups):
    """Human-readable label, including which PAPR definition was measured."""
    mode = groups.get("mode")
    if kind == "Constellation":
        return f"Constellation ({groups['mem'].replace('MB', ' MB')})"
    if kind in ("PAPR PDF", "PAPR CCDF"):
        if mode and mode.lower() == "data":
            return f"{kind} (data field)"
        if mode and mode.lower() == "full":
            return f"{kind} (full burst)"
        return kind
    if kind == "PAPR PDF sweep":
        span = groups["lo"] if not groups.get("hi") else f"{groups['lo']}-{groups['hi']}"
        return f"PAPR PDF sweep (MCS {span})"
    return kind


DIR_STANDARD_RE = re.compile(r"\(WiFi(\d)\)", re.I)


def standard_from_path(path):
    """Infer the standard from a directory like '802.11AC (WiFi5)'."""
    match = DIR_STANDARD_RE.search(path.replace("\\", "/"))
    return f"WiFi{match.group(1)}" if match else None


def index_figures():
    """Walk Figures/WiFi and return the figure indexes.

    Returns (by_combo, by_sweep, unmatched) where
      by_combo:  (standard, mcs, bw) -> [figure dicts]
      by_sweep:  (standard, mcs)     -> [figure dicts]   multi-MCS comparisons
      unmatched: repo paths no pattern recognised
    """
    by_combo = {}
    by_sweep = {}
    unmatched = []

    if not os.path.exists(FIGURE_ROOT):
        return by_combo, by_sweep, unmatched

    for root, _, files in os.walk(FIGURE_ROOT):
        for file in sorted(files):
            if not file.lower().endswith(FIGURE_EXTENSIONS) or file.startswith("."):
                continue
            stem = os.path.splitext(file)[0]
            repo_path = os.path.join(root, file).replace("\\", "/")

            for pattern, kind in FIGURE_PATTERNS:
                match = pattern.match(stem)
                if not match:
                    continue
                groups = match.groupdict()
                standard = STANDARD_BY_PREFIX.get(groups["prefix"].lower())
                if standard is None:
                    unmatched.append(repo_path)
                    break

                if kind == "STAT":
                    kind = STAT_LABELS[groups["stat"].lower()]

                entry = {"name": describe_figure(kind, groups), "path": repo_path, "kind": kind}

                if kind == "PAPR PDF sweep":
                    lo = int(groups["lo"])
                    hi = int(groups["hi"]) if groups.get("hi") else lo
                    for mcs in range(lo, hi + 1):
                        by_sweep.setdefault((standard, str(mcs)), []).append(entry)
                else:
                    by_combo.setdefault((standard, groups["mcs"], groups["bw"]), []).append(entry)
                break
            else:
                unmatched.append(repo_path)

    return by_combo, by_sweep, unmatched


def figures_for(by_combo, by_sweep, standard, mcs, bw):
    """Figures for one (standard, MCS, bandwidth), ordered for display."""
    combined = list(by_combo.get((standard, str(mcs), str(bw)), []))
    combined += by_sweep.get((standard, str(mcs)), [])
    order = {kind: i for i, kind in enumerate(KIND_ORDER)}
    combined.sort(key=lambda f: (order.get(f["kind"], len(KIND_ORDER)), f["name"]))
    return [{"name": f["name"], "path": f["path"]} for f in combined]


CONTRIB_ROOT = os.path.join("Signals", "Contributed")
SIDECAR_SUFFIX = ".contribution.json"


def index_contributed(root=CONTRIB_ROOT):
    """Catalog entries for signals accepted through the contribution portal.

    Contributed metadata cannot be inferred from a file path the way the
    curated tree's is, so scripts/ingest_submission.py writes a sidecar next
    to the waveform and this reads it back. A sidecar whose waveform is
    missing is skipped rather than published as a dead download link.
    """
    entries = []
    if not os.path.isdir(root):
        return entries

    for dirpath, _dirnames, filenames in os.walk(root):
        for filename in sorted(filenames):
            if not filename.endswith(SIDECAR_SUFFIX):
                continue
            sidecar = os.path.join(dirpath, filename)
            try:
                with open(sidecar, encoding="utf-8") as handle:
                    entry = json.load(handle)["entry"]
            except (OSError, ValueError, KeyError) as exc:
                print(f"Skipping malformed sidecar {sidecar}: {exc}")
                continue

            data_file = entry.get("data_file", "")
            if not data_file or not os.path.isfile(data_file):
                print(f"Skipping {sidecar}: data file {data_file!r} is not present.")
                continue
            entries.append(entry)

    return entries


NR_SIGNAL_ROOT = os.path.join("Signals", "Multi Carrier", "5G NR")
NR_FIGURE_ROOT = os.path.join("Figures", "5G NR")

# 5g_dl_mcs=20_bw=100_scs=30_osf=2_fs=245.76MSps_4MB.bin
# 5g_ul_dftsofdm_mcs=20_bw=100_scs=30_osf=2_fs=245.76MSps_4MB.bin
# The sample rate is in the name because for NR it is Nfft x SCS x osf, not
# bandwidth x osf as for Wi-Fi.
NR_SIGNAL_RE = re.compile(
    r"^5g_(?P<dir>dl|ul)_(?:(?P<wf>cpofdm|dftsofdm)_)?mcs=(?P<mcs>\d+)_bw=(?P<bw>\d+)"
    r"_scs=(?P<scs>\d+)_osf=(?P<osf>\d+(?:\.\d+)?)_fs=(?P<fs>\d+(?:\.\d+)?)MSps"
    r"_(?P<mem>\d+MB)\.bin$", re.I)
NR_FIGURE_RE = re.compile(
    r"^5g_(?P<dir>dl|ul)_PAPR(?P<kind>PDF|CCDF)_(?P<mode>data|full)_"
    r"(?:(?P<wf>cpofdm|dftsofdm)_)?mcs=(?P<mcs>\d+)_bw=(?P<bw>\d+)_scs=(?P<scs>\d+)$", re.I)
NR_WAVEFORM_LABEL = {"cpofdm": "CP-OFDM", "dftsofdm": "DFT-s-OFDM"}


def nr_standard(direction, waveform):
    """Standard facet value: downlink is always CP-OFDM, uplink is either."""
    if direction.lower() == "dl":
        return "5G NR Downlink"
    return f"5G NR Uplink {NR_WAVEFORM_LABEL[(waveform or 'cpofdm').lower()]}"


def nr_bandwidth(bw, scs):
    """Bandwidth facet value. 100 MHz exists at both 30 and 120 kHz SCS, so
    the spacing is part of the label or the two would collapse into one."""
    return f"{bw} MHz / {scs} kHz SCS"


# Known characteristics of the 5G NR files, found by Code/5G/validate_5g.m and
# shown to anyone selecting an affected file. They do not change PAPR or PA
# behaviour; they matter to someone who puts the file on a signal analyzer.
NR_FIRST_TX_RATE_CSV = os.path.join("Validation", "5g_first_tx_rate.csv")

NR_NOTE_LBRM = (
    "Each transport block is sent four times (redundancy versions 0, 2, 3, 1), "
    "using limited-buffer rate matching as MATLAB's 5G Toolbox computes it. "
    "Analyzers that size that buffer differently can fail to decode the "
    "retransmission slots; the first transmission is unaffected.")
NR_NOTE_HIGH_RATE = (
    "In the SS-block slot the first transmission of the transport block runs "
    "above code rate 0.95, which UEs are not required to decode. Analyzers "
    "that decode slot by slot report a CRC failure there; a HARQ-combining "
    "receiver decodes it from the retransmissions. PAPR is unaffected.")


def nr_high_rate_configs(path=NR_FIRST_TX_RATE_CSV):
    """(bw, scs, mcs) downlink configurations whose first transmission
    exceeds R = 0.95, from Code/5G/scan_5g_first_tx_rate.m."""
    configs = set()
    try:
        with open(path, encoding="utf-8") as handle:
            for row in csv.DictReader(handle):
                if str(row.get("above095", "")).strip().lower() in ("1", "true"):
                    configs.add((str(int(float(row["bw"]))), str(int(float(row["scs"]))),
                                 str(int(float(row["mcs"])))))
    except OSError:
        print(f"Warning: {path} not found; 5G high-code-rate notes omitted.")
    return configs


WRAP_NOTE_MIN_DB = 0.1


def papr_fields(repo_path):
    """PAPR fields of one catalog entry, and any note they call for.

    papr is what the PA sees: peak over mean of the whole file as a generator
    plays it, interpolated so peaks between samples count (see
    signal_analysis.interpolated_papr). paprSampled is the same ratio on the
    stored samples, the figure docs/contribute.js reproduces in the browser.
    dataPapr / dataPaprTarget come from the file's .json sidecar where the
    generator (5G NR) or validate_wifi (WiFi) wrote one: the data-field PAPR
    each file was matched on, and the mean it was matched to. They differ from
    papr where the preamble sets the peak (WiFi 7) or near-empty control
    symbols lower the mean power (5G NR downlink).
    """
    m = catalog_papr(repo_path)

    def db(value):
        return f"{value} dB" if value is not None else "N/A"

    fields = {
        "papr": db(m["paprDb"]),
        "paprSampled": db(m["sampledPaprDb"]),
        "meanPacketPapr": db(m["meanPacketPaprDb"]),
    }
    try:
        with open(os.path.splitext(repo_path)[0] + ".json", encoding="utf-8") as handle:
            side = json.load(handle)
    except (OSError, ValueError):
        side = {}
    if side.get("measureMode") == "data" and side.get("paprDb") is not None:
        fields["dataPapr"] = db(round(float(side["paprDb"]), 2))
        if side.get("targetMeanDb") is not None:
            fields["dataPaprTarget"] = db(round(float(side["targetMeanDb"]), 2))

    notes = []
    wrap = m.get("wrapExcessDb")
    if wrap is not None and wrap >= WRAP_NOTE_MIN_DB:
        notes.append(
            f"The end of this file does not join its start. Played as a loop, the "
            f"jump at the wrap rings and sets the peak, {wrap:.2f} dB above any "
            f"other sample ({m['paprDb'] - wrap:.2f} dB without the wrap).")
    return fields, notes


def index_nr():
    """Catalog entries for the 5G NR waveforms written by Code/5G/pa_5G_*.m.

    Each .bin has a .json sidecar from the generator; when present it supplies
    the modulation and code rate, and the sample rate in exact form.
    """
    figures = {}
    if os.path.isdir(NR_FIGURE_ROOT):
        for root, _, files in os.walk(NR_FIGURE_ROOT):
            for file in sorted(files):
                stem, ext = os.path.splitext(file)
                match = NR_FIGURE_RE.match(stem)
                if not match or ext.lower() not in FIGURE_EXTENSIONS:
                    continue
                g = match.groupdict()
                key = (nr_standard(g["dir"], g["wf"]), g["mcs"], nr_bandwidth(g["bw"], g["scs"]))
                figures.setdefault(key, []).append({
                    "name": f"PAPR {g['kind'].upper()} ({g['mode'].lower()} symbols)",
                    "path": os.path.join(root, file).replace("\\", "/"),
                })

    entries = []
    if not os.path.isdir(NR_SIGNAL_ROOT):
        return entries
    high_rate = nr_high_rate_configs()
    for root, _, files in os.walk(NR_SIGNAL_ROOT):
        for file in sorted(files):
            match = NR_SIGNAL_RE.match(file)
            if not match:
                continue
            g = match.groupdict()
            repo_path = os.path.join(root, file).replace("\\", "/")
            standard = nr_standard(g["dir"], g["wf"])
            bandwidth = nr_bandwidth(g["bw"], g["scs"])
            mem_label = g["mem"].replace("MB", " MB")

            side = {}
            try:
                with open(os.path.splitext(repo_path)[0] + ".json", encoding="utf-8") as handle:
                    side = json.load(handle)
            except (OSError, ValueError):
                pass
            sample_rate_hz = side.get("sampleRateHz") or float(g["fs"]) * 1e6

            papr_info, papr_notes = papr_fields(repo_path)
            wf_id = (g["wf"] or "cpofdm").lower()
            entry = {
                "id": f"mc-5g-{g['dir'].lower()}-{wf_id}-{g['mcs']}-{g['bw']}-{g['scs']}-{g['mem']}",
                "signalClass": "MC",
                "signalFamily": "5G NR",
                "standard": standard,
                "mcs": g["mcs"],
                "bandwidth": bandwidth,
                "memoryLength": mem_label,
                "oversampling": f"{g['osf']}x",
                "sampleRateHz": sample_rate_hz,
                **papr_info,
                "data_file": repo_path,
                "name": f"{standard} MCS{g['mcs']} {g['bw']}MHz {g['scs']}kHz {mem_label}",
                "figures": figures.get((standard, g["mcs"], bandwidth), []),
                "isAlias": False,
            }
            if side.get("modulation"):
                entry["modulation"] = side["modulation"]
                entry["codeRate"] = side.get("codeRate")
            notes = list(papr_notes)
            if g["dir"].lower() == "dl":
                if (g["bw"], g["scs"], g["mcs"]) in high_rate:
                    notes.append(NR_NOTE_HIGH_RATE)
                notes.append(NR_NOTE_LBRM)
            if notes:
                entry["notes"] = notes
            entries.append(entry)
    return entries


OTFS_SIGNAL_ROOT = os.path.join("Signals", "Speculative", "OTFS")
OTFS_FIGURE_ROOT = os.path.join("Figures", "Speculative", "OTFS")

# otfs_N=8_mod=qpsk_pilot=10_bw=100_scs=30_osf=2_fs=245.76MSps_4MB.bin
# pilot is the pilot's share of transmitted power in percent.
OTFS_SIGNAL_RE = re.compile(
    r"^otfs_N=(?P<n>\d+)_mod=(?P<mod>qpsk|16qam|64qam)_pilot=(?P<pilot>\d+(?:\.\d+)?)"
    r"_bw=(?P<bw>\d+)_scs=(?P<scs>\d+)_osf=(?P<osf>\d+(?:\.\d+)?)"
    r"_fs=(?P<fs>\d+(?:\.\d+)?)MSps_(?P<mem>\d+MB)\.bin$", re.I)
OTFS_FIGURE_RE = re.compile(
    r"^otfs_PAPR_mod=(?P<mod>qpsk|16qam|64qam)_bw=(?P<bw>\d+)_scs=(?P<scs>\d+)$", re.I)
OTFS_README = "Signals/Speculative/OTFS/README.md"

OTFS_NOTE_NON_STANDARD = (
    "OTFS is not a standard. No 3GPP or IEEE specification defines it, so every "
    "parameter of this file (delay-Doppler grid on 5G NR numerology, rectangular "
    "pulse, one cyclic prefix per frame, embedded pilot and guard) is this "
    f"library's choice, stated in {OTFS_README}. Do not report it as a 3GPP or "
    "IEEE waveform.")
OTFS_NOTE_RECEIVER = (
    "No standard OTFS receiver exists. Demodulate with the definition in "
    f"{OTFS_README} (an SFFT of the NR OFDM grid, one cyclic prefix per frame) "
    "and the seed in the .json sidecar. The file carries no channel coding or "
    "CRC, so there is no checksum to confirm a decode.")


def otfs_pilot_label(share_pct):
    return "No pilot" if float(share_pct) == 0 else f"{float(share_pct):g} % pilot"


def otfs_pilot_note(share_pct, side):
    """What the embedded pilot does to this file's PAPR, from the sidecar's
    pilotPinned / pilotOnlyPeakDb (Code/OTFS/papr_otfs_pilot_pin.m)."""
    if float(share_pct) == 0:
        return ("This file has no pilot: its PAPR is that of OTFS data alone. "
                "Use the pilot-off files to characterize OTFS itself.")
    peak = side.get("pilotOnlyPeakDb")
    share = f"{float(share_pct):g} %"
    peak_txt = (f" The pilot pulse alone reaches {float(peak):.1f} dB above the "
                "file's mean power." if peak is not None else "")
    if side.get("pilotPinned"):
        return (f"The embedded pilot ({share} of transmitted power) sets this file's "
                f"PAPR: the peak falls on the pilot pulse, not on the OTFS data.{peak_txt} "
                "Report the pilot share with any result measured on this file.")
    return (f"The embedded pilot carries {share} of transmitted power, but this file's "
            f"peak falls on the OTFS data, not on the pilot.{peak_txt} Report the "
            "pilot share with any result measured on this file.")


def index_otfs():
    """Catalog entries for the speculative OTFS files written by
    Code/OTFS/pa_otfs.m. They form their own signal class so the browser
    never lists them beside a 3GPP or IEEE waveform, and every entry carries
    nonStandard and a note saying so."""
    figures = {}
    if os.path.isdir(OTFS_FIGURE_ROOT):
        for file in sorted(os.listdir(OTFS_FIGURE_ROOT)):
            stem, ext = os.path.splitext(file)
            match = OTFS_FIGURE_RE.match(stem)
            if not match or ext.lower() not in FIGURE_EXTENSIONS:
                continue
            g = match.groupdict()
            figures[(g["mod"].lower(), g["bw"], g["scs"])] = {
                "name": "Power CCDF and burst-PAPR PDF against 5G NR uplink "
                        "(all N and pilot shares for this channel and modulation)",
                "path": os.path.join(OTFS_FIGURE_ROOT, file).replace("\\", "/"),
            }

    entries = []
    if not os.path.isdir(OTFS_SIGNAL_ROOT):
        return entries
    for file in sorted(os.listdir(OTFS_SIGNAL_ROOT)):
        match = OTFS_SIGNAL_RE.match(file)
        if not match:
            if file.endswith(".bin"):
                print(f"WARNING: {file} does not follow the OTFS naming convention; "
                      f"it will not be published.")
            continue
        g = match.groupdict()
        repo_path = os.path.join(OTFS_SIGNAL_ROOT, file).replace("\\", "/")
        try:
            with open(os.path.splitext(repo_path)[0] + ".json", encoding="utf-8") as handle:
                side = json.load(handle)
        except (OSError, ValueError):
            print(f"WARNING: {repo_path} has no readable sidecar; it will not be published.")
            continue
        if not side.get("nonStandard"):
            print(f"WARNING: {repo_path} sidecar is not marked nonStandard; it will not be published.")
            continue

        papr_info, papr_notes = papr_fields(repo_path)
        bandwidth = nr_bandwidth(g["bw"], g["scs"])
        mem_label = g["mem"].replace("MB", " MB")
        modulation = side.get("modulation") or g["mod"].upper()
        pilot_label = otfs_pilot_label(g["pilot"])
        entry = {
            "id": f"spec-otfs-n{g['n']}-{g['mod'].lower()}-p{g['pilot']}-{g['bw']}-{g['scs']}-{g['mem']}",
            "signalClass": "Speculative",
            "signalFamily": "OTFS (non-standard)",
            "standard": "OTFS (non-standard)",
            "nonStandard": True,
            "dopplerBins": f"N = {g['n']}",
            "modulation": modulation,
            "pilotShare": pilot_label,
            "pilotPinned": bool(side.get("pilotPinned")),
            "bandwidth": bandwidth,
            "memoryLength": mem_label,
            "oversampling": f"{g['osf']}x",
            "sampleRateHz": side.get("sampleRateHz") or float(g["fs"]) * 1e6,
            **papr_info,
            "data_file": repo_path,
            "name": f"OTFS (non-standard) N={g['n']} {modulation} {pilot_label} "
                    f"{g['bw']}MHz {g['scs']}kHz {mem_label}",
            "figures": [figures[k] for k in [(g["mod"].lower(), g["bw"], g["scs"])] if k in figures],
            "isAlias": False,
            "speculativeNotes": [OTFS_NOTE_NON_STANDARD, otfs_pilot_note(g["pilot"], side)],
            "speculativeReadme": OTFS_README,
            "notes": [OTFS_NOTE_RECEIVER, *papr_notes],
        }
        # The burst PAPR each file was matched on (at 4x, idle excluded) and
        # the median it was matched to.
        if side.get("paprDb") is not None:
            entry["burstPapr"] = f"{round(float(side['paprDb']), 2)} dB"
        if side.get("targetMedianDb") is not None:
            entry["burstPaprTarget"] = f"{round(float(side['targetMedianDb']), 2)} dB"
        entries.append(entry)
    return entries


AFDM_SIGNAL_ROOT = os.path.join("Signals", "Speculative", "AFDM")
AFDM_FIGURE_ROOT = os.path.join("Figures", "Speculative", "AFDM")

# afdm_mod=qpsk_pilot=10_bw=20_scs=15_osf=2_fs=61.44MSps_4MB.bin
# pilot is the pilot's share of transmitted power in percent.
AFDM_SIGNAL_RE = re.compile(
    r"^afdm_mod=(?P<mod>qpsk|16qam|64qam)_pilot=(?P<pilot>\d+(?:\.\d+)?)"
    r"_bw=(?P<bw>\d+)_scs=(?P<scs>\d+)_osf=(?P<osf>\d+(?:\.\d+)?)"
    r"_fs=(?P<fs>\d+(?:\.\d+)?)MSps_(?P<mem>\d+MB)\.bin$", re.I)
AFDM_FIGURE_RE = re.compile(
    r"^afdm_PAPR_mod=(?P<mod>qpsk|16qam|64qam)_bw=(?P<bw>\d+)_scs=(?P<scs>\d+)$", re.I)
AFDM_README = "Signals/Speculative/AFDM/README.md"

AFDM_NOTE_NON_STANDARD = (
    "AFDM is not a standard. No 3GPP or IEEE specification defines it, so every "
    "parameter of this file (chirp subcarriers on 5G NR numerology, c1 = 3/(2N), "
    "c2 = sqrt(2)/N, the NR cyclic prefix as chirp-periodic prefix, embedded pilot "
    f"and guard) is this library's choice, stated in {AFDM_README}. Do not report "
    "it as a 3GPP or IEEE waveform.")
AFDM_NOTE_RECEIVER = (
    "No standard AFDM receiver exists. Demodulate with the definition in "
    f"{AFDM_README} (cyclic-prefix removal, FFT, then the DAFT with the sidecar's "
    "c1 and c2) and the seed in the .json sidecar. The file carries no channel "
    "coding or CRC, so there is no checksum to confirm a decode.")


def afdm_pilot_note(share_pct, side):
    """What the embedded pilot does to this file's PAPR. A DAFT-domain pilot is
    a constant-envelope chirp in time, so unlike an OTFS pilot it does not set
    the peak (pilotPinned / pilotOnlyPeakDb from Code/AFDM/papr_afdm_pilot_pin.m)."""
    if float(share_pct) == 0:
        return ("This file has no pilot: its PAPR is that of AFDM data alone, "
                "which matches 5G NR CP-OFDM.")
    share = f"{float(share_pct):g} %"
    peak = side.get("pilotOnlyPeakDb")
    peak_txt = ""
    if peak is not None:
        peak = float(peak)
        where = "below" if peak < 0 else "above"
        peak_txt = (f" Alone, the pilot would peak {abs(peak):.1f} dB {where} the "
                    "file's mean power.")
    guard_txt = ""
    if side.get("guardBins") and side.get("chirpSubcarriersN"):
        guard_txt = (f" The pilot and its guard take {side['guardBins']} of the "
                     f"{side['chirpSubcarriersN']} bins "
                     f"({100 * side['guardBins'] / side['chirpSubcarriersN']:.0f} %).")
    if side.get("pilotPinned"):
        return (f"The embedded pilot ({share} of transmitted power) sets this file's "
                f"PAPR: the peak falls on the pilot.{peak_txt}{guard_txt} Report the "
                "pilot share with any result measured on this file.")
    # Median burst PAPR against the pilot-off median of the same configuration
    # (Code/AFDM/papr_afdm_targets.csv): 1 %: -0.11 to +0.01 dB; 10 %: -0.19
    # to -0.03 dB.
    effect = ("lowers the median burst PAPR by 0.03-0.19 dB" if float(share_pct) >= 10
              else "changes the median burst PAPR by less than 0.12 dB")
    return (f"The embedded pilot carries {share} of transmitted power. It is a "
            f"constant-envelope chirp in time, not a pulse, so it does not set the "
            f"peak; across the channels it {effect}.{peak_txt}{guard_txt} Report "
            "the pilot share with any result measured on this file.")


def index_afdm():
    """Catalog entries for the speculative AFDM files written by
    Code/AFDM/pa_afdm.m: the Speculative class, beside OTFS, with the same
    non-standard marking."""
    figures = {}
    if os.path.isdir(AFDM_FIGURE_ROOT):
        for file in sorted(os.listdir(AFDM_FIGURE_ROOT)):
            stem, ext = os.path.splitext(file)
            match = AFDM_FIGURE_RE.match(stem)
            if not match or ext.lower() not in FIGURE_EXTENSIONS:
                continue
            g = match.groupdict()
            figures[(g["mod"].lower(), g["bw"], g["scs"])] = {
                "name": "Power CCDF and burst-PAPR PDF against 5G NR uplink and OTFS "
                        "(all pilot shares for this channel and modulation)",
                "path": os.path.join(AFDM_FIGURE_ROOT, file).replace("\\", "/"),
            }

    entries = []
    if not os.path.isdir(AFDM_SIGNAL_ROOT):
        return entries
    for file in sorted(os.listdir(AFDM_SIGNAL_ROOT)):
        match = AFDM_SIGNAL_RE.match(file)
        if not match:
            if file.endswith(".bin"):
                print(f"WARNING: {file} does not follow the AFDM naming convention; "
                      f"it will not be published.")
            continue
        g = match.groupdict()
        repo_path = os.path.join(AFDM_SIGNAL_ROOT, file).replace("\\", "/")
        try:
            with open(os.path.splitext(repo_path)[0] + ".json", encoding="utf-8") as handle:
                side = json.load(handle)
        except (OSError, ValueError):
            print(f"WARNING: {repo_path} has no readable sidecar; it will not be published.")
            continue
        if not side.get("nonStandard"):
            print(f"WARNING: {repo_path} sidecar is not marked nonStandard; it will not be published.")
            continue

        papr_info, papr_notes = papr_fields(repo_path)
        bandwidth = nr_bandwidth(g["bw"], g["scs"])
        mem_label = g["mem"].replace("MB", " MB")
        modulation = side.get("modulation") or g["mod"].upper()
        pilot_label = otfs_pilot_label(g["pilot"])
        entry = {
            "id": f"spec-afdm-{g['mod'].lower()}-p{g['pilot']}-{g['bw']}-{g['scs']}-{g['mem']}",
            "signalClass": "Speculative",
            "signalFamily": "AFDM (non-standard)",
            "standard": "AFDM (non-standard)",
            "nonStandard": True,
            "modulation": modulation,
            "pilotShare": pilot_label,
            "pilotPinned": bool(side.get("pilotPinned")),
            "bandwidth": bandwidth,
            "memoryLength": mem_label,
            "oversampling": f"{g['osf']}x",
            "sampleRateHz": side.get("sampleRateHz") or float(g["fs"]) * 1e6,
            **papr_info,
            "data_file": repo_path,
            "name": f"AFDM (non-standard) {modulation} {pilot_label} "
                    f"{g['bw']}MHz {g['scs']}kHz {mem_label}",
            "figures": [figures[k] for k in [(g["mod"].lower(), g["bw"], g["scs"])] if k in figures],
            "isAlias": False,
            "speculativeNotes": [AFDM_NOTE_NON_STANDARD, afdm_pilot_note(g["pilot"], side)],
            "speculativeReadme": AFDM_README,
            "notes": [AFDM_NOTE_RECEIVER, *papr_notes],
        }
        if side.get("paprDb") is not None:
            entry["burstPapr"] = f"{round(float(side['paprDb']), 2)} dB"
        if side.get("targetMedianDb") is not None:
            entry["burstPaprTarget"] = f"{round(float(side['targetMedianDb']), 2)} dB"
        entries.append(entry)
    return entries


def build_manifest():
    manifest = []
    os.makedirs("docs", exist_ok=True)

    by_combo, by_sweep, unmatched = index_figures()
    total_figs = sum(len(v) for v in by_combo.values()) + sum(len(v) for v in by_sweep.values())
    print(f"Indexed {total_figs} WiFi figure references across "
          f"{len(by_combo)} MCS/BW combinations.")
    # Anything the patterns did not recognise is still published, grouped by the
    # standard its directory names, rather than being dropped. A figure whose
    # filename drifts from the convention then shows up somewhere obvious
    # instead of disappearing without trace.
    unclassified = {}
    for path in unmatched:
        standard = standard_from_path(os.path.dirname(path))
        if standard is None:
            print(f"WARNING: cannot infer a standard for {path}; it will not be published. "
                  f"Place it under Figures/WiFi/<...(WiFiN)>/ to have it picked up.")
            continue
        unclassified.setdefault(standard, []).append(
            {"name": os.path.splitext(os.path.basename(path))[0], "path": path})

    if unmatched:
        print(f"NOTE: {len(unmatched)} figure(s) matched no naming pattern; "
              f"{sum(len(v) for v in unclassified.values())} published under "
              f"'Other figures' entries:")
        for path in unmatched[:20]:
            print(f"  - {path}")
        if len(unmatched) > 20:
            print(f"  ... and {len(unmatched) - 20} more")

    claimed_combos = set()   # (standard, mcs, bw) already covered by an entry
    real_keys = set()        # (standard, mcs, bw, mem) backed by a real signal
    alias_pending = []

    # -------------------------------------------------------------
    # 1. Multi-Carrier (MC) Scanning
    # -------------------------------------------------------------
    mc_dir = os.path.join("Signals", "Multi Carrier")
    if not os.path.exists(mc_dir):
        mc_dir = os.path.join("Signals", "Multi Carrier/WiFi")

    if os.path.exists(mc_dir):
        for root, _, files in os.walk(mc_dir):
            for file in sorted(files):
                if not file.endswith((".bin", ".csv")) or file.startswith("."):
                    continue
                repo_path = os.path.join(root, file).replace("\\", "/")
                # GI is optional: Wi-Fi 4 names carried GI=Long until 2026-11 (see
                # Signals/Multi Carrier/WiFi/wifi4_rename_map.csv); still accepted.
                # osf may be fractional: 320 MHz Wi-Fi 7 exports at 1.875x,
                # the ARB clock cap divided by the channel bandwidth.
                match = re.search(
                    r"(wifi\d+)_mcs=(\d+)_bw=(\d+)(?:_GI=[A-Za-z]+)?_osf=(\d+(?:\.\d+)?)_(\d+MB)\.bin$",
                    file, re.I)
                if not match:
                    continue

                prefix, mcs, bw, osf, mem = match.groups()
                prefix_lower = prefix.lower()
                mcs_int, bw_int = int(mcs), int(bw)
                mem_label = mem.replace("MB", " MB")

                # Was "WiFi4 if wifi4 else WiFi6", which labelled every Wi-Fi 5
                # signal as Wi-Fi 6 and had no mapping for Wi-Fi 7 at all.
                std_label = STANDARD_BY_PREFIX.get(prefix_lower)
                if std_label is None:
                    print(f"WARNING: unknown standard prefix '{prefix}' in {repo_path}; skipping.")
                    continue

                papr_info, papr_notes = papr_fields(repo_path)

                figures = figures_for(by_combo, by_sweep, std_label, mcs, bw)
                claimed_combos.add((std_label, mcs, bw))
                real_keys.add((std_label, mcs, bw, mem))

                entry = {
                    "id": f"mc-{prefix_lower}-{mcs}-{bw}-{mem}",
                    "signalClass": "MC",
                    "signalFamily": "WiFi",
                    "standard": std_label,
                    "mcs": mcs,
                    "bandwidth": f"{bw} MHz",
                    "memoryLength": mem_label,
                    "oversampling": f"{osf}x",
                    **papr_info,
                    "data_file": repo_path,
                    "name": f"{std_label} MCS{mcs} {bw}MHz {mem_label}",
                    "figures": figures,
                    "isAlias": False
                }
                if papr_notes:
                    entry["notes"] = papr_notes
                manifest.append(entry)

                for rule in ALIAS_CONFIGS:
                    if (prefix_lower == rule["source_prefix"]
                            and mcs_int <= rule["max_mcs"]
                            and bw_int in rule["allowed_bw"]):
                        alias_pending.append((rule, std_label, mcs, bw, mem, mem_label,
                                              osf, papr_info, repo_path))

    # Aliases are emitted only where no measured signal already covers that
    # combination, so real data always wins over a shared-waveform alias.
    for (rule, std_label, mcs, bw, mem, mem_label, osf,
         papr_info, repo_path) in alias_pending:
        alias_std = rule["alias_standard"]
        if (alias_std, mcs, bw, mem) in real_keys:
            print(f"Skipping {alias_std} alias for MCS{mcs} {bw}MHz {mem_label}: "
                  f"a measured {alias_std} signal exists.")
            continue
        figures = figures_for(by_combo, by_sweep, alias_std, mcs, bw)
        if not figures:
            figures = figures_for(by_combo, by_sweep, std_label, mcs, bw)
        claimed_combos.add((alias_std, mcs, bw))
        manifest.append({
            "id": f"mc-{alias_std.lower()}-alias-{mcs}-{bw}-{mem}",
            "signalClass": "MC",
            "signalFamily": "WiFi",
            "standard": alias_std,
            "mcs": mcs,
            "bandwidth": f"{bw} MHz",
            "memoryLength": mem_label,
            "oversampling": f"{osf}x",
            **papr_info,
            "data_file": repo_path,
            "name": f"{alias_std} (via {std_label}) MCS{mcs} {bw}MHz {mem_label}",
            "figures": figures,
            "isAlias": True,
            "aliasNote": rule["note"]
        })

    # -------------------------------------------------------------
    # 1b. Figure-only combinations
    # -------------------------------------------------------------
    # A PAPR PDF/CCDF has no waveform file behind it, so without this the
    # analysis figures would never reach the site at all. app.js already
    # renders "No signal file published yet" when signalFiles is empty.
    figure_only = 0
    for (standard, mcs, bw) in sorted(by_combo.keys()):
        if (standard, mcs, bw) in claimed_combos:
            continue
        figures = figures_for(by_combo, by_sweep, standard, mcs, bw)
        if not figures:
            continue
        figure_only += 1
        manifest.append({
            "id": f"mc-{standard.lower()}-figs-{mcs}-{bw}",
            "signalClass": "MC",
            "signalFamily": "WiFi",
            "standard": standard,
            "mcs": mcs,
            "bandwidth": f"{bw} MHz",
            "memoryLength": "Figures only",
            "oversampling": "4x",
            "papr": "N/A",
            "meanPacketPapr": "N/A",
            "name": f"{standard} MCS{mcs} {bw}MHz (analysis figures)",
            "figures": figures,
            "isAlias": False
        })
    print(f"Added {figure_only} figure-only MC entries (no waveform published yet).")

    # A multi-MCS sweep plot is attached to each MCS it covers, but if none of
    # those MCS values has any other figure there is nothing to attach it to.
    # Give those their own bandwidth-agnostic entry so the plot is still
    # reachable.
    covered_mcs = {(standard, mcs) for (standard, mcs, _) in claimed_combos}
    sweep_only = 0
    for (standard, mcs) in sorted(by_sweep.keys()):
        if (standard, mcs) in covered_mcs:
            continue
        sweep_only += 1
        manifest.append({
            "id": f"mc-{standard.lower()}-sweep-{mcs}",
            "signalClass": "MC",
            "signalFamily": "WiFi",
            "standard": standard,
            "mcs": mcs,
            "bandwidth": "All MHz",
            "memoryLength": "Figures only",
            "oversampling": "4x",
            "papr": "N/A",
            "meanPacketPapr": "N/A",
            "name": f"{standard} MCS{mcs} (PAPR sweep figures)",
            "figures": [{"name": f["name"], "path": f["path"]}
                        for f in by_sweep[(standard, mcs)]],
            "isAlias": False
        })
    print(f"Added {sweep_only} sweep-only MC entries.")

    for standard, figures in sorted(unclassified.items()):
        manifest.append({
            "id": f"mc-{standard.lower()}-other",
            "signalClass": "MC",
            "signalFamily": "WiFi",
            "standard": standard,
            "mcs": "n/a",
            "bandwidth": "All MHz",
            "memoryLength": "Figures only",
            "oversampling": "4x",
            "papr": "N/A",
            "meanPacketPapr": "N/A",
            "name": f"{standard} other figures",
            "figures": sorted(figures, key=lambda f: f["name"]),
            "isAlias": False
        })
    if unclassified:
        print(f"Added {len(unclassified)} 'other figures' entries for unrecognised filenames.")

    # -------------------------------------------------------------
    # 2. Single-Carrier (SC) Scanning. Metadata comes from the filename
    #    (see SC_SIGNAL_RE), not the directory, so a downloaded file and its
    #    catalog entry describe the same thing.
    # -------------------------------------------------------------
    sc_dir = os.path.join("Signals", "Single Carrier")
    if os.path.exists(sc_dir):
        for root, _, files in os.walk(sc_dir):
            for file in sorted(files):
                match = SC_SIGNAL_RE.match(file)
                if not match:
                    if file.endswith(".bin"):
                        print(f"WARNING: {os.path.join(root, file)} does not follow the SC "
                              f"naming convention; it will not be published.")
                    continue
                g = match.groupdict()
                repo_path = os.path.join(root, file).replace("\\", "/")
                qam_val = g["order"]
                mod_label = f"{qam_val}-QAM"
                sym_label = f"{g['sym']} symbols"
                rolloff_str = g["alpha"]

                papr_info, papr_notes = papr_fields(repo_path)

                # Link Figures from Figures/ directory matching roll-off
                figures = []
                formatted_alpha_dir = f"rolloff_{rolloff_str.replace('.', 'p')}"
                fig_search_dir = os.path.join("Figures", formatted_alpha_dir)
                if os.path.exists(fig_search_dir):
                    for fig_root, _, fig_files in os.walk(fig_search_dir):
                        if qam_val in fig_root or mod_label in fig_root:
                            for f_img in sorted(fig_files):
                                if f_img.endswith((".png", ".jpg", ".svg")):
                                    figures.append({
                                        "name": format_fig_name(f_img),
                                        "path": os.path.join(fig_root, f_img).replace("\\", "/")
                                    })

                entry = {
                    "id": os.path.splitext(file)[0],
                    "signalClass": "SC",
                    "signalFamily": "QAM",
                    "modulation": mod_label,
                    "rolloff": rolloff_str,
                    "symbols": sym_label,
                    "paprVariant": SC_PAPR_VARIANT[g["papr"].lower()],
                    "filterType": g["filter"].upper(),
                    "oversampling": f"{g['osf']}x",
                    **papr_info,
                    "data_file": repo_path,
                    "name": f"{mod_label} {sym_label} (Roll-off {rolloff_str}, "
                            f"{SC_PAPR_VARIANT[g['papr'].lower()]})",
                    "figures": figures
                }
                if papr_notes:
                    entry["notes"] = papr_notes
                manifest.append(entry)

    nr_entries = index_nr()
    print(f"Added {len(nr_entries)} 5G NR signal entries from {NR_SIGNAL_ROOT}.")
    manifest.extend(nr_entries)

    otfs_entries = index_otfs()
    print(f"Added {len(otfs_entries)} speculative OTFS entries from {OTFS_SIGNAL_ROOT}.")
    manifest.extend(otfs_entries)

    afdm_entries = index_afdm()
    print(f"Added {len(afdm_entries)} speculative AFDM entries from {AFDM_SIGNAL_ROOT}.")
    manifest.extend(afdm_entries)

    contributed = index_contributed()
    if contributed:
        print(f"Adding {len(contributed)} contributed signal(s) from {CONTRIB_ROOT}.")
        manifest.extend(contributed)

    with open(MANIFEST_FILE, "w") as f:
        json.dump(manifest, f, indent=2)

    print(f"Manifest generated successfully at {MANIFEST_FILE} with {len(manifest)} total items.")


if __name__ == "__main__":
    build_manifest()
