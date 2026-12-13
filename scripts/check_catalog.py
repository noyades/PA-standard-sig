"""Check that every signal browser entry is reachable and downloadable (TODO item 7).

    python scripts/check_catalog.py [--manifest docs/manifest.json]

Run from the repository root after scripts/build_manifest.py. It fails
(exit 1) when:

  1. a manifest path (data_file, a figure, speculativeReadme) is missing on
     disk, empty, or not in the committed tree under exactly that name. The
     browser downloads from raw.githubusercontent.com, which serves only
     committed files and is case-sensitive;
  2. a committed .bin under Signals/ is not the data_file of any entry: the
     manifest builder skipped it, usually because its name matches no
     pattern in build_manifest.py;
  3. an entry with a data_file has no PAPR (the builder could not read it);
  4. two entries of one signal class and family share every filter value
     the browser offers. docs/app.js shows only the first match, so the
     second could never be selected.

The committed tree comes from `git ls-files`; without git, check 1 checks
the disk only and check 2 is skipped, and the script says so.
"""
import argparse
import json
import os
import subprocess
import sys
from collections import defaultdict

# The browser's filters per signal class (fieldVisibility and refreshResults
# in docs/app.js), with the defaults processManifest applies to a missing
# field. Entries are matched within one (signalClass, signalFamily).
FILTERS = {
    "MC": [("standard", "WiFi4"), ("mcs", "0"), ("bandwidth", "20 MHz"),
           ("memoryLength", "4 MB")],
    "SC": [("modulation", "64-QAM"), ("rolloff", "0.25"), ("symbols", ""),
           ("paprVariant", "")],
    "Speculative": [("bandwidth", "20 MHz"), ("dopplerBins", ""),
                    ("modulation", "64-QAM"), ("pilotShare", ""),
                    ("memoryLength", "4 MB")],
}
# An SC entry without these fields matches any selection (matchesOptional),
# so it would shadow, or be shadowed by, every entry beside it.
SC_REQUIRED = ("symbols", "paprVariant")


def tracked_files():
    try:
        out = subprocess.run(["git", "ls-files", "-z"], check=True,
                             capture_output=True).stdout
    except (OSError, subprocess.CalledProcessError):
        return None
    return {p.decode("utf-8") for p in out.split(b"\0") if p}


def filter_key(entry):
    cls = entry.get("signalClass", "")
    values = []
    for field, default in FILTERS.get(cls, []):
        value = entry.get(field)
        if field == "mcs" and value is not None:
            value = str(value)
        if field == "bandwidth" and value and "MHz" not in value:
            value = f"{value} MHz"
        values.append(value or default)
    return (cls, entry.get("signalFamily", "")), tuple(values)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--manifest", default=os.path.join("docs", "manifest.json"))
    args = parser.parse_args()

    with open(args.manifest, encoding="utf-8") as handle:
        manifest = json.load(handle)
    tracked = tracked_files()
    failures = defaultdict(list)

    def check_path(entry_id, kind, path):
        if not os.path.isfile(path):
            failures[f"{kind} missing on disk"].append(f"{entry_id}: {path}")
        elif os.path.getsize(path) == 0:
            failures[f"{kind} is empty"].append(f"{entry_id}: {path}")
        if tracked is not None and path not in tracked:
            failures[f"{kind} not committed under this exact name"].append(f"{entry_id}: {path}")

    data_files = set()
    groups = defaultdict(list)
    n_figures = 0
    for entry in manifest:
        entry_id = entry.get("id", entry.get("name", "?"))
        data_file = entry.get("data_file")
        if data_file:
            data_files.add(data_file)
            check_path(entry_id, "data_file", data_file)
            if entry.get("papr") in (None, "", "N/A"):
                failures["data_file without a PAPR (unreadable?)"].append(f"{entry_id}: {data_file}")
        for figure in entry.get("figures") or []:
            if figure.get("path"):
                n_figures += 1
                check_path(entry_id, "figure", figure["path"])
        if entry.get("speculativeReadme"):
            check_path(entry_id, "speculativeReadme", entry["speculativeReadme"])

        if entry.get("signalClass") not in FILTERS:
            failures["unknown signalClass (no browser filters)"].append(
                f"{entry_id}: {entry.get('signalClass')!r}")
            continue
        if entry.get("signalClass") == "SC":
            for field in SC_REQUIRED:
                if not entry.get(field):
                    failures[f"SC entry without {field}"].append(entry_id)
        group, key = filter_key(entry)
        groups[(group, key)].append(entry_id)

    for (group, key), ids in sorted(groups.items()):
        if len(ids) > 1:
            failures["entries the browser cannot tell apart"].append(
                f"{'/'.join(group)} {' | '.join(key)}: {', '.join(ids)}")

    if tracked is None:
        print("NOTE: git is not available; committed-tree checks and the "
              "unpublished .bin check were skipped.")
    else:
        bins = sorted(p for p in tracked if p.startswith("Signals/") and p.endswith(".bin"))
        for path in bins:
            if path not in data_files:
                failures["committed .bin not in the manifest"].append(path)
        print(f"{len(bins)} committed .bin files under Signals/.")

    print(f"{len(manifest)} manifest entries, {len(data_files)} data files, "
          f"{n_figures} figure links, {len(groups)} distinct filter selections.")
    if not failures:
        print("Catalog check passed.")
        return 0
    for kind, items in failures.items():
        print(f"\nFAIL: {kind} ({len(items)}):")
        for item in items[:25]:
            print(f"  - {item}")
        if len(items) > 25:
            print(f"  ... and {len(items) - 25} more")
    return 1


if __name__ == "__main__":
    sys.exit(main())
