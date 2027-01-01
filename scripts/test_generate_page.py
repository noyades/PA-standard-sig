"""End-to-end test of the Generate a Signal page (docs/generate.html).

    python scripts/test_generate_page.py [--node PATH] [--browser msedge|chrome|chromium|firefox|webkit] [--shots DIR]

Serves docs/ locally and drives the page in a headless browser with
Playwright (pip install playwright; with --browser chromium, firefox or webkit
also run `playwright install <that browser>`; webkit is Safari's engine, not
Safari). Requests the page makes to raw GitHub
(the target and tail tables, the registry) are answered from this working
tree, so the test checks the code as it is here, not what is on main. The
registry holds one record, built at start-up with scripts/pasig_recipe.js
(needs Node 18+: --node or $NODE, default `node`): the published 1k
64-QAM alpha 0.25 papr=avg file, pasig-sc-a73e18dbb31b.

Checks: the reference distribution and timing; the library seed and target
reproduce the published file byte for byte; download, registration link,
recipe link and ?id= round trips; the peak's sample index; the measuring
note shown for a rare-peak loop and not for a typical one; unknown IDs and tampered recipes are
rejected; measured tail levels offered as rarity targets, a 1-in-1,000
search and its record and link, the rarity following the configuration
(100 / 10k / 100k / 1M symbols, and an unmeasured roll-off); a dB target placed among the levels;
an unsupported length; Stop; the WiFi and 5G NR request links (every measured
configuration, checked by the request workflows' parsers; limits; a WiFi
ID in the Regenerate box); no page errors. Takes about a minute.
Exit status 0 when every check passes.
"""
import argparse, array, hashlib, json, os, re, shutil, subprocess, sys, tempfile, time, socket
from pathlib import Path
from playwright.sync_api import sync_playwright

ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
ap.add_argument("--node", default=os.environ.get("NODE", "node"), help="Node.js executable (default $NODE or node)")
ap.add_argument("--browser", default="msedge", help="msedge, chrome, chromium, firefox or webkit (default msedge)")
ap.add_argument("--shots", help="folder for screenshots of the result views")
args = ap.parse_args()

REPO = Path(__file__).resolve().parent.parent
TMP = Path(tempfile.mkdtemp(prefix="pasig_page_test_"))
SHOTS = Path(args.shots) if args.shots else None
if SHOTS: SHOTS.mkdir(parents=True, exist_ok=True)
RAW = "https://raw.githubusercontent.com/noyades/PA-standard-sig/main/"
REG = TMP / "registry" / "sc"
PUB = REPO / "Signals/Single Carrier/1k symbols/64QAM/alpha025/sc_64qam_rrc_alpha=0.25_sym=1k_osf=4_papr=avg.bin"

def node(*a):
    r = subprocess.run([args.node, str(REPO / "scripts" / "pasig_recipe.js"), *a], capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit(f"pasig_recipe.js {a[0]} failed: {r.stdout}{r.stderr}")

# The registry fixture: the published file's recipe, verified and written as the Action would.
node("make", "--order", "64", "--alpha", "0.25", "--nsym", "1000", "--osf", "4", "--seed", "64258589",
     "--column", "17", "--target-db", "6.3182", "--out", str(TMP / "rec.json"))
node("verify", str(TMP / "rec.json"), "--registry", str(TMP / "registry"), "--write", "--issue", "1")
assert (REG / "pasig-sc-a73e18dbb31b.json").exists()

def free_port():
    s = socket.socket(); s.bind(("127.0.0.1", 0)); p = s.getsockname()[1]; s.close(); return p

port = free_port()
srv = subprocess.Popen([sys.executable, "-m", "http.server", str(port), "--bind", "127.0.0.1"], cwd=REPO / "docs",
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
time.sleep(1.5)
BASE = f"http://127.0.0.1:{port}/generate.html"
fails = []
def check(name, cond, extra=""):
    print(("PASS " if cond else "FAIL ") + name + (f"  ({extra})" if extra else ""))
    if not cond: fails.append(name)

CLIP_HOOK = """window.__clip = null; window.__prompted = [];
window.prompt = (m, t) => { window.__prompted.push(t); return null; };
if (navigator.clipboard) { const w = navigator.clipboard.writeText.bind(navigator.clipboard);
  navigator.clipboard.writeText = (t) => { window.__clip = t; return w(t); }; }"""
def copied(pg):
    """The text the last copy button put on the clipboard."""
    pg.wait_for_function("window.__clip !== null || window.__prompted.length > 0")
    return pg.evaluate("navigator.clipboard.readText()") if CHROMIUM else pg.evaluate("window.__clip")

def route_raw(route):
    rel = route.request.url[len(RAW):]
    if rel.startswith("registry/sc/"):
        f = REG / rel.split("/")[-1]
    else:
        f = REPO / rel
    if f.exists():
        route.fulfill(status=200, body=f.read_bytes(), headers={"Access-Control-Allow-Origin": "*"})
    else:
        route.fulfill(status=404, body="404", headers={"Access-Control-Allow-Origin": "*"})

try:
    with sync_playwright() as p:
        if args.browser in ("firefox", "webkit"):
            b = getattr(p, args.browser).launch(headless=True)
        else:
            b = p.chromium.launch(channel=None if args.browser == "chromium" else args.browser, headless=True)
        ctx = b.new_context(accept_downloads=True, viewport={"width": 1300, "height": 1600})
        # Chromium can grant clipboard access and read it back; Firefox and WebKit
        # cannot in Playwright, so there the text the page hands to writeText is
        # recorded (the real call still runs). The page falls back to
        # window.prompt when writeText fails; every browser must not need it.
        CHROMIUM = args.browser not in ("firefox", "webkit")
        if CHROMIUM:
            ctx.grant_permissions(["clipboard-read", "clipboard-write"], origin=f"http://127.0.0.1:{port}")
        ctx.route(RAW + "**", route_raw)
        errors = []
        pg = ctx.new_page()
        pg.on("pageerror", lambda e: errors.append(str(e)))
        pg.on("console", lambda m: errors.append(m.text) if m.type == "error" else None)
        pg.add_init_script("window.__opened = []; window.open = (u) => { window.__opened.push(u); return null; };")
        pg.add_init_script(CLIP_HOOK)
        pg.goto(BASE)

        # Reference block
        pg.wait_for_selector("#refBlock h3", timeout=10000)
        txt = pg.inner_text("#refBlock")
        check("reference distribution shown", "6.32" in txt and "Library papr=avg" in txt, txt.replace("\n", " ")[:120])
        pg.wait_for_function("document.getElementById('estimate').textContent.includes('browser')", timeout=10000)
        check("estimate with timing", True, pg.inner_text("#estimate"))

        # Library seed + library avg target -> the published file
        pg.click("#libSeed")
        pg.fill("#target", "6.318177"); pg.fill("#tol", "0.02")
        pg.click("#goBtn")
        pg.wait_for_selector("#result:not([hidden])", timeout=60000)
        title = pg.inner_text("#resultTitle")
        check("library search reproduces the published file's ID", title == "pasig-sc-a73e18dbb31b", title)
        check("seed/column 64258589 / 17", "64258589 / 17" in pg.inner_text("#resultGrid"))
        check("checks pass", "Passes the signal checks" in pg.inner_text("#resultChecks"))
        with pg.expect_download() as d:
            pg.click("#dlBin")
        data = Path(d.value.path()).read_bytes()
        check("downloaded bytes == published file", hashlib.sha256(data).hexdigest() == hashlib.sha256(PUB.read_bytes()).hexdigest(),
              d.value.suggested_filename)
        iq = array.array("f", data)
        k = max(range(len(iq) // 2), key=lambda i: iq[2 * i] ** 2 + iq[2 * i + 1] ** 2)
        check("peak row names the file's largest sample", f"sample {k:,} (symbol {k // 4:,})" in pg.inner_text("#resultGrid"), f"sample {k}")
        check("no measuring note for a typical loop", pg.is_hidden("#measureNote"))
        pg.click("#register")
        url = pg.evaluate("window.__opened[0]")
        check("register URL uses the issue form", "template=register-recipe.yml" in url and "record=" in url and "pasig-sc-a73e18dbb31b" in url,
              f"{len(url)} chars")
        pg.click("#copyLink")
        link = copied(pg)
        check("recipe link copied", "?recipe=" in link, f"{len(link)} chars")
        if SHOTS: pg.screenshot(path=str(SHOTS / "gen_result.png"), full_page=True)

        # Recipe link regenerates in a fresh page
        p2 = ctx.new_page(); p2.on("pageerror", lambda e: errors.append(str(e)))
        p2.goto(link)
        p2.wait_for_selector("#result:not([hidden])", timeout=30000)
        check("recipe link regenerates and verifies",
              p2.inner_text("#resultTitle") == "pasig-sc-a73e18dbb31b" and "Matches its recorded SHA-256" in p2.inner_text("#resultChecks"))

        # ?id= for a registered ID (registry served from the local test registry)
        p3 = ctx.new_page(); p3.on("pageerror", lambda e: errors.append(str(e)))
        p3.goto(BASE + "?id=pasig-sc-a73e18dbb31b")
        p3.wait_for_selector("#result:not([hidden])", timeout=30000)
        check("?id= regenerates a registered ID", "Registered" in p3.inner_text("#resultBlurb")
              and "Matches its recorded SHA-256" in p3.inner_text("#resultChecks"), p3.inner_text("#resultBlurb"))

        # Unknown ID
        p4 = ctx.new_page(); p4.goto(BASE + "?id=pasig-sc-000000000000")
        p4.wait_for_function("document.getElementById('progress').textContent.includes('not in the registry')", timeout=15000)
        check("unknown ID reported", True)

        # Tampered recipe pasted
        rec = json.loads((REG / "pasig-sc-a73e18dbb31b.json").read_text())
        rec["identity"]["rng"]["column"] = 18
        p4.fill("#regenInput", json.dumps(rec)); p4.click("#regenBtn")
        p4.wait_for_selector("#result:not([hidden])", timeout=30000)
        check("tampered recipe rejected", "Did not verify" in p4.inner_text("#resultChecks"),
              p4.inner_text("#resultChecks").replace("\n", " ")[:140])
        check("download disabled after failure", p4.is_disabled("#dlBin"))

        # Stress target: 256-QAM, a manual target 2.5 std above the mean; and the > 3 std warning
        pg.select_option("#order", "256"); pg.click("#randSeed")
        pg.wait_for_selector("#refBlock [data-target]")
        check("measured tail chips shown (256-QAM 1k)", pg.locator("#refBlock [data-one-in]").count() == 3,
              pg.inner_text("#refBlock").replace("\n", " ")[-200:])
        pg.fill("#target", "7.80"); pg.dispatch_event("#target", "input")
        check("dB target placed by measured rarity", "above the 1-in-100 level" in pg.inner_text("#estimate"), pg.inner_text("#estimate"))
        tgt = 7.33
        pg.fill("#target", str(tgt)); pg.dispatch_event("#target", "input")
        pg.click("#goBtn")
        pg.wait_for_selector("#result:not([hidden])", timeout=120000)
        grid = pg.inner_text("#resultGrid")
        papr = float(grid.split("PAPR")[1].split("dB")[0].strip())
        check("high-PAPR loop found within tolerance", abs(papr - tgt) <= 0.021, f"target {tgt}, got {papr}")

        # Percentile targets: 64-QAM, 1k symbols, the 1-in-1,000 level (7.7148 dB)
        pg.select_option("#order", "64"); pg.dispatch_event("#order", "input"); pg.click("#randSeed")
        pg.wait_for_selector("#refBlock [data-one-in='1000']")
        chips = [pg.inner_text(f"#refBlock [data-one-in='{n}']") for n in (100, 1000, 10000)]
        check("1k chips: 7.35 / 7.71 / 7.99 dB", chips == ["1 loop in 100 7.35 dB", "1 loop in 1,000 7.71 dB", "1 loop in 10,000 7.99 dB"], str(chips))
        pg.fill("#maxDraws", "1000000")
        pg.click("#refBlock [data-one-in='1000']")
        check("chip sets the level", pg.input_value("#target") == "7.7148", pg.input_value("#target"))
        check("chosen chip marked", pg.get_attribute("#refBlock [data-one-in='1000']", "aria-pressed") == "true"
              and pg.get_attribute("#refBlock [data-one-in='100']", "aria-pressed") == "false")
        est = pg.inner_text("#estimate")
        check("estimate names the rarity and draws", "1 loop in 1,000" in est and "Expect about" in est, est)
        pg.click("#goBtn")
        pg.wait_for_selector("#result:not([hidden])", timeout=120000)
        grid = pg.inner_text("#resultGrid")
        papr = float(grid.split("PAPR")[1].split("dB")[0].strip())
        check("1-in-1,000 loop within tolerance", abs(papr - 7.7148) <= 0.021, f"got {papr}")
        check("result shows the rarity", "1 loop in 1,000 exceeds 7.7148 dB" in grid, grid.replace("\n", " ")[:200])
        note = pg.inner_text("#measureNote") if pg.is_visible("#measureNote") else ""
        peak_at = (re.search(r"sample [\d,]+ \(symbol [\d,]+\)", grid) or re.search("$", "")).group(0)
        check("measuring note shown for a rare-peak loop, at its peak",
              "Measuring it." in note and peak_at and peak_at in note and "without crest-factor reduction" in note
              and pg.get_attribute("#measureNote a", "href").endswith("#generate-a-signal"), peak_at)
        recj = json.loads(pg.text_content("#recipeJson"))
        check("record target is a percentile", recj["target"] == {"kind": "percentile", "oneIn": 1000, "value": 7.7148, "tolDb": 0.02}, str(recj["target"]))
        if SHOTS: pg.screenshot(path=str(SHOTS / "gen_percentile.png"), full_page=True)
        # The browser-made percentile record passes the Action's verifier.
        (TMP / "pct.json").write_text(json.dumps(recj))
        r = subprocess.run([args.node, str(REPO / "scripts" / "pasig_recipe.js"), "verify", str(TMP / "pct.json"),
                            "--registry", str(TMP / "reg_pct")], capture_output=True, text=True)
        check("browser percentile record passes the CLI verifier", r.returncode == 0, (r.stdout.strip().splitlines() or [""])[0][:100])
        pg.click("#copyLink")
        plink = copied(pg)
        p5 = ctx.new_page(); p5.on("pageerror", lambda e: errors.append(str(e)))
        p5.goto(plink)
        p5.wait_for_selector("#result:not([hidden])", timeout=30000)
        check("percentile recipe link regenerates", p5.inner_text("#resultTitle") == recj["id"]
              and "Matches its recorded SHA-256" in p5.inner_text("#resultChecks")
              and "1 loop in 1,000" in p5.inner_text("#resultGrid"))

        # The rarity follows the configuration
        pg.fill("#nsym", "100"); pg.dispatch_event("#nsym", "input")
        check("100 symbols: target moves to that level", pg.input_value("#target") == "7.3520" or "1 loop in 1,000" in pg.inner_text("#estimate"),
              pg.input_value("#target") + " | " + pg.inner_text("#estimate"))
        pg.fill("#nsym", "10000"); pg.dispatch_event("#nsym", "input")
        check("10k: two chips", pg.locator("#refBlock [data-one-in]").count() == 2)
        pg.fill("#nsym", "100000"); pg.dispatch_event("#nsym", "input")
        check("100k: two chips, 1 in 1,000 kept", pg.locator("#refBlock [data-one-in]").count() == 2
              and "1 loop in 1,000" in pg.inner_text("#estimate"), pg.inner_text("#estimate"))
        pg.fill("#nsym", "1000000"); pg.dispatch_event("#nsym", "input")
        check("1M: one chip; 1 in 1,000 dropped", pg.locator("#refBlock [data-one-in]").count() == 1
              and "1 loop in 1,000" not in pg.inner_text("#estimate"), pg.inner_text("#estimate"))
        pg.fill("#nsym", "1000"); pg.dispatch_event("#nsym", "input")
        pg.fill("#alpha", "0.3"); pg.dispatch_event("#alpha", "input")
        check("unmeasured roll-off: no chips, explained", pg.locator("#refBlock [data-one-in]").count() == 0
              and "No reference distribution for this configuration" in pg.inner_text("#refBlock"), pg.inner_text("#refBlock").replace("\n", " ")[:160])
        pg.fill("#alpha", "0.25"); pg.dispatch_event("#alpha", "input")
        pg.fill("#target", "7.5"); pg.dispatch_event("#target", "input")
        check("typing a dB value unmarks the chips", pg.locator("#refBlock [aria-pressed='true']").count() == 0)
        est = pg.inner_text("#estimate")
        check("dB target placed among the levels", "above the 1-in-100 level" in est and "below 1 in 1,000" in est, est)

        # Invalid length
        pg.fill("#nsym", str(1009 * 67)); pg.dispatch_event("#nsym", "input")
        check("unsupported length blocks Generate", pg.is_disabled("#goBtn") and "prime factor" in pg.inner_text("#paramNote"))

        # Stop button
        pg.fill("#nsym", "1000"); pg.dispatch_event("#nsym", "input")
        pg.fill("#target", "12"); pg.fill("#maxDraws", "50000000")
        pg.click("#goBtn"); pg.wait_for_selector("#stopBtn:not([hidden])"); time.sleep(1.0)
        pg.click("#stopBtn")
        check("Stop ends the search", pg.is_hidden("#stopBtn") and "Stopped" in pg.inner_text("#progress"))

        # WiFi and 5G NR requests: every measured configuration gives an
        # issue link that the request workflows' own parsers accept
        pg.wait_for_function("document.getElementById('reqMcs').options.length > 0 && !document.getElementById('reqOpen').disabled")
        url0 = pg.get_attribute("#reqOpen", "data-url") or ""
        check("request: WiFi 6 default links the WiFi form", "template=request-wifi.yml" in url0 and "std=WiFi+6" in url0, url0[:160])
        allreq = pg.evaluate("""() => {
          const out = [], fire = (el, t) => el.dispatchEvent(new Event(t));
          for (const k of [...reqKind.options]) {
            reqKind.value = k.value; fire(reqKind, 'change');
            for (const bw of [...reqBw.options].map(o => o.value)) {
              reqBw.value = bw; fire(reqBw, 'change');
              for (const m of [...reqMcs.options].map(o => o.value)) {
                reqMcs.value = m; fire(reqMcs, 'change');
                out.push({ disabled: reqOpen.disabled, url: reqOpen.dataset.url });
              }
            }
          }
          return out; }""")
        rows_w = len(re.findall(r"^\w+,\d+,\d+,data,", (REPO / "Code/WiFi/papr_targets.csv").read_text(), re.M))
        rows_n = len(re.findall(r"^\w+,[\w-]+,64QAM,\d+,[^,]*,[^,]*,\d+,\d+,data,", (REPO / "Code/5G/papr_5g_targets.csv").read_text(), re.M))
        check("request: every measured configuration offered", len(allreq) == rows_w + rows_n and not any(r["disabled"] for r in allreq),
              f"{len(allreq)} offered, {rows_w} + {rows_n} measured")
        # GitHub fills an issue form's text fields from the link, not its dropdowns
        from urllib.parse import urlsplit, parse_qsl
        notinput = set()
        for r in allreq:
            q = dict(parse_qsl(urlsplit(r["url"]).query))
            yml = (REPO / ".github/ISSUE_TEMPLATE" / q["template"]).read_text(encoding="utf-8").replace("\r", "")
            types = dict((i, t) for t, i in re.findall(r"- type: (\w+)\n\s+id: (\w+)", yml))
            notinput |= {f"{q['template']}:{k}={types.get(k)}" for k in q if k not in ("template", "title") and types.get(k) != "input"}
        check("request: every field a link fills is a text input", not notinput, ", ".join(sorted(notinput))[:200])
        (TMP / "req_urls.json").write_text(json.dumps([r["url"] for r in allreq]))
        (TMP / "req_parse.js").write_text(r"""
const path = require('path'), fs = require('fs'), repo = process.argv[2];
const P = { 'request-wifi.yml': require(path.join(repo, 'scripts/wifi_request.js')), 'request-nr.yml': require(path.join(repo, 'scripts/nr_request.js')) };
const Q = require(path.join(repo, 'docs/request-rules.js'));
const rows = { 'request-wifi.yml': Q.csvRows(fs.readFileSync(path.join(repo, Q.WIFI.targets), 'utf8')),
  'request-nr.yml': Q.csvRows(fs.readFileSync(path.join(repo, Q.NR.targets), 'utf8')) };
const tailsFile = path.join(repo, Q.WIFI.tails), tails = fs.existsSync(tailsFile) ? Q.csvRows(fs.readFileSync(tailsFile, 'utf8')) : [];
let bad = [];
for (const u of JSON.parse(fs.readFileSync(process.argv[3], 'utf8'))) {
  const q = new URL(u).searchParams, t = q.get('template'), form = t === 'request-nr.yml' ? Q.NR : Q.WIFI;
  const body = Object.entries(form.LABELS).map(([l, id]) => `### ${l}\n\n${q.get(id) || '_No response_'}`).join('\n\n');
  const r = P[t].buildRequest(P[t].formFields(body), 1, rows[t], tails);
  if (r.errors.length) bad.push(u + ': ' + r.errors.join('; '));
}
console.log(bad.length ? bad.slice(0, 3).join('\n') : 'ok');
""")
        r = subprocess.run([args.node, str(TMP / "req_parse.js"), str(REPO), str(TMP / "req_urls.json")], capture_output=True, text=True)
        check("request: the workflows' parsers accept every link", r.stdout.strip() == "ok", (r.stdout + r.stderr)[:300])
        pg.select_option("#reqKind", "wifi-ht"); pg.select_option("#reqBw", "20"); pg.select_option("#reqMcs", "4")
        pg.fill("#reqTarget", "20")
        check("request: a target beyond the allowed range blocks the link", pg.is_disabled("#reqOpen") and
              any(m in pg.inner_text("#reqNote") for m in ("standard deviations", "1 candidate in 50")))
        # With a measured WiFi pool (Code/WiFi/wifi_papr_tails.csv) the range is
        # the pool's p2..p98 at the chosen size, rounded inward, edges included
        tails = REPO / "Code/WiFi/wifi_papr_tails.csv"
        pool, pool8 = None, None
        if tails.exists():
            lines = tails.read_text().splitlines()
            for ln in lines[1:]:
                v = ln.split(",")
                if v[:4] == ["ht", "20", "4", "4"]:
                    pool = dict(zip(lines[0].split(","), v))
                pool8 = pool8 or v[:4] == ["ht", "20", "4", "8"]
        if pool:
            import math
            lo, hi = math.ceil(float(pool["p2_db"]) * 100 - 1e-6) / 100, math.floor(float(pool["p98_db"]) * 100 + 1e-6) / 100
            pg.select_option("#reqMb", "4")
            check("request: the pool's range is shown", f"{lo:.2f} to {hi:.2f} dB" in pg.inner_text("#reqRef") and
                  "1 candidate in 50" in pg.inner_text("#reqRef"), pg.inner_text("#reqRef")[:200])
            pg.fill("#reqTarget", f"{hi:.2f}")
            ok_hi = pg.is_enabled("#reqOpen")
            pg.fill("#reqTarget", f"{hi + 0.01:.2f}")
            check("request: the pool's upper edge is accepted, 0.01 dB above it is not", ok_hi and pg.is_disabled("#reqOpen"))
            if not pool8:
                pg.select_option("#reqMb", "8")
                check("request: a size with no pool falls back to the mean and spread", "σ of the mean" in pg.inner_text("#reqRef"))
                pg.select_option("#reqMb", "4")
            pg.fill("#reqTarget", "20")
        pg.fill("#reqTarget", "mean"); pg.fill("#reqTol", "0.5")
        check("request: a tolerance out of range blocks the link", pg.is_disabled("#reqOpen") and "Tolerance" in pg.inner_text("#reqNote"))
        pg.fill("#reqTol", "0.05")
        check("request: a good request is enabled again", pg.is_enabled("#reqOpen"))
        pg.fill("#regenInput", "pasig-wifi-f2004ee365d8"); pg.click("#regenBtn")
        check("request: a WiFi ID points to MATLAB regeneration", "papr_wifi_regenerate.m" in pg.inner_text("#progress"), pg.inner_text("#progress")[:120])

        prompted = pg.evaluate("window.__prompted")
        check("copy buttons wrote to the clipboard (no prompt fallback)", not prompted, f"{len(prompted)} fell back")
        check("no page errors", not errors, "; ".join(errors)[:300])
        b.close()
finally:
    srv.terminate()
    shutil.rmtree(TMP, ignore_errors=True)
print(f"\n{'ALL PASS' if not fails else str(len(fails)) + ' FAILED: ' + ', '.join(fails)}")
sys.exit(1 if fails else 0)
