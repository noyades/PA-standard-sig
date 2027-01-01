# Signal recipe registry

Every file here is a **recipe**: everything needed to regenerate one signal byte for byte, plus the SHA-256 of those bytes. The signals themselves are not stored. Each recipe has a permanent ID, such as `pasig-sc-a73e18dbb31b`, that a paper can cite and anyone can check.

The registry is archived with every Zenodo release of the library, so an ID stays resolvable without GitHub. Cite it as:

> Signal `pasig-sc-a73e18dbb31b`, PA Standard Signal Library recipe registry, doi:[10.5281/zenodo.24826973](https://doi.org/10.5281/zenodo.24826973).

## Record format

```json
{
  "id": "pasig-sc-a73e18dbb31b",
  "identity": {
    "schema": 1,
    "family": "sc",
    "format": "f32le-iq-peak1",
    "params": { "order": 64, "alpha": 0.25, "nsym": 1000, "osf": 4 },
    "rng": { "algorithm": "mt19937ar", "seed": 64258589, "column": 17 },
    "sha256": "8d8bfd9d769cb916fb724f4bd283e79f25215dffa5378dc004a33aa0aabf6d16"
  },
  "target": { "kind": "db", "value": 6.3182, "tolDb": 0.02 },
  "measured": { "paprDb": 6.320382, "samples": 4000, "peak": 0.999999994, "oobDbc": -153.2, "evmDb": -157.6 },
  "generator": { "module": "docs/sc-gen.js", "version": "1.0.0", "commit": "<git commit>" },
  "verified": { "date": "2026-12-11", "run": "<workflow run URL>", "issue": 0 }
}
```

- **`identity`** is what determines the file: the signal family and its parameters, the random-number generator state, the output format, and the hash of the output. For `sc` the signal is a Gray-coded square QAM loop of `nsym` symbols at `osf` samples per symbol, shaped by the exact root-raised-cosine spectrum of the loop with roll-off `alpha` (as [Code/SC/pa_sc_loop.m](../Code/SC/pa_sc_loop.m)); the bits are MATLAB's `randi(RandStream('mt19937ar','Seed',seed), [0 1], nsym*log2(order), column)`, last column. The format `f32le-iq-peak1` is float32 little-endian interleaved I,Q, peak-normalized to 1.0. The symbol rate is the playback sample rate divided by `osf`.
- **`id`** is `pasig-<family>-` followed by the first 12 hex digits of the SHA-256 of the identity serialized with the JSON Canonicalization Scheme ([RFC 8785](https://www.rfc-editor.org/rfc/rfc8785)). Only the identity is hashed. The same file has the same ID whoever generates it, whatever target they asked for and whichever generator version wrote it.
- **`target`**, **`measured`**, **`generator`** and **`verified`** record what was asked for, what the verifying run measured, which code wrote the file and when and where it was verified. The measurements are recomputed by the verifier; a submitter's own numbers are never copied in.
- **`target`** has one of two kinds. `{"kind": "db", "value", "tolDb"}` asks for a PAPR in dB. `{"kind": "percentile", "oneIn", "value", "tolDb"}` asks for the level exceeded by 1 random loop in `oneIn` (100, 1,000 or 10,000) of the same configuration; `value` is that level as measured in [Code/SC/sc_papr_tails.csv](../Code/SC/sc_papr_tails.csv), and the verifier checks it against the table. Levels are offered only at 4 samples per symbol and where at least 100 loops of the measured pool exceed them.

## How a recipe is registered

1. Generate a signal on the [Generate a Signal](https://noyades.github.io/PA-standard-sig/generate.html) page or with `node scripts/pasig_recipe.js make ...`, which prints the record.
2. Open a [Register a signal recipe](https://github.com/noyades/PA-standard-sig/issues/new?template=register-recipe.yml) issue with the record.
3. The [register-recipe workflow](../.github/workflows/register-recipe.yml) regenerates the file from the identity alone with [docs/sc-gen.js](../docs/sc-gen.js) and checks: the SHA-256, the ID, the PAPR against the target (and a percentile target's level against the tails table), the peak, out-of-band power below −100 dBc and matched-filter EVM below −100 dB. It replies on the issue and opens a pull request adding the record here.
4. A maintainer merges the pull request; the ID is then permanent.

## How to regenerate a signal from its ID

In a browser, open `https://noyades.github.io/PA-standard-sig/generate.html?id=<ID>`: the [Generate a Signal](https://noyades.github.io/PA-standard-sig/generate.html) page fetches the record, regenerates the file, checks its SHA-256 and offers it for download. A paper can link a signal this way. From the command line:

```sh
node scripts/pasig_recipe.js verify registry/sc/pasig-sc-a73e18dbb31b.json
node scripts/pasig_recipe.js make --order 64 --alpha 0.25 --nsym 1000 --osf 4 \
     --seed 64258589 --column 17 --bin signal.bin
```

`verify` regenerates the file and checks it against the record; `make --bin` writes it. The generator is built so that any JavaScript engine writes the same bytes: it uses only exactly rounded arithmetic on the signal path (see the header of [docs/sc-gen.js](../docs/sc-gen.js)). This is tested in Node.js and in Microsoft Edge (V8), Firefox (SpiderMonkey) and WebKit (JavaScriptCore) by [scripts/test_generate_page.py](../scripts/test_generate_page.py): in each, the library's seed regenerates a published SC file byte for byte, and a 1M-symbol search gives the same ID. Safari itself is not yet tested; WebKit was tested on Windows. A mismatch cannot pass unnoticed: regeneration checks the recorded SHA-256, and registration regenerates the file in Node.js. The JavaScript generator is the reference for a recipe's hash; MATLAB's `pa_sc_loop.m` agrees to within one float32 step at full scale (byte-identical for 212 of the 250 published SC files; [Validation/sc_js_port.csv](../Validation/sc_js_port.csv)).

## 5G NR recipes (`registry/nr/`)

NR signals are made by MATLAB's 5G Toolbox, which cannot run in a browser. They are requested instead, from the [Generate a Signal](https://noyades.github.io/PA-standard-sig/generate.html#request) page (which lists the measured configurations and fills in the form) or directly: open a [Request a 5G NR signal](https://github.com/noyades/PA-standard-sig/issues/new?template=request-nr.yml) issue with a configuration the library has measured ([Code/5G/papr_5g_targets.csv](../Code/5G/papr_5g_targets.csv)) and a PAPR target: the library's mean for that configuration, or a value within 2.5 standard deviations of it. The [request-nr workflow](../.github/workflows/request-nr.yml) then does the following:

- runs [Code/5G/papr_5g_request.m](../Code/5G/papr_5g_request.m) on an Ubuntu 24.04 runner with a pinned MATLAB release;
- searches seeds, from a stream seeded by the issue number, with the same steps as the library's generators;
- validates the file with [validate_5g_file](../Code/5G/validate_5g_file.m) and regenerates it from its seed in the same run;
- replies on the issue with the ID, attaches the file, its sidecar and the record as the run's artifact (kept for 90 days), and opens a pull request adding the record here.

Requests from people outside the project run once a maintainer adds the `approved` label. One request runs at a time.

An NR record differs from an SC record in one way. NR files are not byte-identical across machines: the last bits of MATLAB's double-precision FFTs differ between operating systems and CPUs, even between two GitHub runners, by at most 2⁻²⁸ of full scale (TODO item 14, step 5). The identity therefore contains no file hash. It pins what determines the signal instead:

```json
"identity": {
  "schema": 1, "family": "nr", "format": "f32le-iq-peak1",
  "params": { "direction": "dl", "waveform": "cp-ofdm", "bandwidthMHz": 20, "scsKHz": 30,
              "mcs": 2, "mcsTable": "64QAM", "sizeMB": 4 },
  "rng": { "algorithm": "mt19937ar", "seed": 192853 },
  "code": { "commit": "<git commit>", "matlab": "R2026a" }
}
```

The ID is `pasig-nr-` followed by 12 hex digits, computed as for SC. Other fields of the record:

- **`measured.sha256`** is the checksum of the file that run made, not part of the identity.
- **`target`** has kind `mean`, which records the library mean it resolved to, or `db`.
- **`verified`** records the search seed and how many attempts the search took.

To regenerate from the record, check out its `code.commit` and run, in the same MATLAB release:

```matlab
addpath('Code/5G'); [data, info] = papr_5g_regenerate('registry/nr/<id>.json');
```

`data` is the file's float32 column. On another machine it agrees with the original to within the tolerance that [check_5g_regen.m](../Code/5G/check_5g_regen.m) applies: every value within 2⁻²⁴ of full scale, and PAPR within 10⁻⁶ dB. The SHA-256 may differ.

## WiFi recipes (`registry/wifi/`)

WiFi signals are requested the same way as NR, from the [Generate a Signal](https://noyades.github.io/PA-standard-sig/generate.html#request) page or directly. Open a [Request a WiFi signal](https://github.com/noyades/PA-standard-sig/issues/new?template=request-wifi.yml) issue with a standard (WiFi 4 to 7), bandwidth, MCS and size the library has measured ([Code/WiFi/papr_targets.csv](../Code/WiFi/papr_targets.csv)) and a PAPR target: the library's mean, or a value in dB between the levels that 1 candidate in 50 falls below and above for that configuration and file size. Those levels come from 1,000 measured candidates per configuration and size ([Code/WiFi/wifi_papr_tails.csv](../Code/WiFi/wifi_papr_tails.csv), pools in [Code/WiFi/tail_pools](../Code/WiFi/tail_pools), made by [pa_wifi_tails.m](../Code/WiFi/pa_wifi_tails.m)); the search cannot reliably reach a rarer level. The [request-wifi workflow](../.github/workflows/request-wifi.yml) runs [Code/WiFi/papr_wifi_request.m](../Code/WiFi/papr_wifi_request.m) with MATLAB's WLAN Toolbox, validates the file with [validate_wifi_file](../Code/WiFi/validate_wifi_file.m), regenerates it from its seed in the same run, and replies as the NR workflow does. The file is made as the library's are: one spatial stream, single user, 16 µs between packets, and each standard's payload rule.

The identity follows the NR one:

```json
"identity": {
  "schema": 1, "family": "wifi", "format": "f32le-iq-peak1",
  "params": { "phy": "he", "bandwidthMHz": 20, "mcs": 5, "sizeMB": 4 },
  "rng": { "algorithm": "mt19937ar", "seed": 897770 },
  "code": { "commit": "<git commit>", "matlab": "R2026a" }
}
```

`phy` is `ht`, `vht`, `he` or `eht`. The seed fixes the payload bits and then the scrambler initialisation, both drawn from one Mersenne Twister stream ([papr_wifi_candidate.m](../Code/WiFi/papr_wifi_candidate.m)). The ID is `pasig-wifi-` followed by 12 hex digits. `measured` also records the packet layout (packets, data symbols, payload octets) and the scrambler initialisation, as checks.

`validate_wifi_file` checks a file's PAPR against the library mean. For a request with a dB target, the workflow sets that one check aside and checks the PAPR against the requested target instead.

To regenerate from the record, check out its `code.commit` and run, in the same MATLAB release:

```matlab
addpath('Code/WiFi'); [data, info] = papr_wifi_regenerate('registry/wifi/<id>.json');
```

The tolerance on another machine is the same as for NR.

