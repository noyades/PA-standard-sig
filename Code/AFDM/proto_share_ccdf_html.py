"""Build proto_results/proto_share_ccdf.html: AFDM and OTFS at equal pilot shares.

Reads the _share CSVs written by Code/AFDM/proto_afdm_papr.m and
Code/OTFS/proto_otfs_papr.m (pilot set by its share of total power:
off, 1%, 10%). Self-contained HTML with inline SVG, because MATLAB
graphics hang in -batch here and matplotlib is not installed.
Run:  python -I Code/AFDM/proto_share_ccdf_html.py
"""
import csv, json, os, sys

here = os.path.dirname(os.path.abspath(__file__))
res = os.path.join(here, "proto_results")
otfsRes = os.path.join(here, "..", "OTFS", "proto_results")

def load(d, stem):
    with open(os.path.join(d, stem + "_ccdf_share.csv"), newline="") as f:
        rows = list(csv.reader(f))
    with open(os.path.join(d, stem + "_papr_share.csv"), newline="") as f:
        papr = {r["label"]: r for r in csv.DictReader(f)}
    return rows, papr

src = {"afdm": load(res, "proto_afdm"), "otfs": load(otfsRes, "proto_otfs")}

def series(m):
    return [
        ("CP-OFDM", "afdm", f"CP-OFDM {m}", 0.0),
        ("DFT-s-OFDM", "afdm", f"DFT-s-OFDM {m}", 0.0),
        ("AFDM, no pilot", "afdm", f"AFDM q=3 {m} pilot off", 0.0),
        ("AFDM + 10% pilot", "afdm", f"AFDM q=3 {m} pilot 10%", 0.10),
        ("OTFS N=8, no pilot", "otfs", f"OTFS N=8 frame-CP {m} pilot off", 0.0),
        ("OTFS N=8 + 1% pilot", "otfs", f"OTFS N=8 frame-CP {m} pilot 1%", 0.01),
        ("OTFS N=8 + 10% pilot", "otfs", f"OTFS N=8 frame-CP {m} pilot 10%", 0.10),
    ]

def grid(m):
    """Burst PAPR (gen rate) for every waveform x pilot share."""
    rows = []
    for name, k, fmt in [("AFDM q=3", "afdm", "AFDM q=3 {m} pilot {p}")] +             [(f"OTFS N={n}", "otfs", f"OTFS N={n} frame-CP {{m}} pilot {{p}}") for n in (4, 8, 16, 32)]:
        papr = src[k][1]
        rows.append([name] + [float(papr[fmt.format(m=m, p=p)]["gen_mean_db"]) for p in ("off", "1%", "10%")])
    return rows

panels = []
for m in ["QPSK", "64QAM"]:
    ss = []
    for short, k, lab, pf in series(m):
        rows, papr = src[k]
        head, data = rows[0], rows[1:]
        if lab not in head:
            sys.exit(f"missing column {lab}")
        i = head.index(lab)
        pts = [[float(r[0]), float(r[i])] for r in data if float(r[i]) > 0]
        ss.append({"name": short, "label": lab, "pts": pts, "pf": pf,
                   "papr": float(papr[lab]["gen_mean_db"]), "std": float(papr[lab]["gen_std_db"])})
    panels.append({"mod": m, "series": ss, "grid": grid(m)})

html = r"""<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>AFDM and OTFS at Equal Pilot Shares</title>
<style>
:root{--surface-1:#fff;--text-primary:#1a1a1a;--text-secondary:#666;--grid:#e6e6e6;--axis:#bdbdbd;
--s1:#257de0;--s2:#f47230;--s3:#00b894;--s4:#f2a600;--s5:#ee7fac;--s6:#008a17;--s7:#6a4ce2}
@media (prefers-color-scheme:dark){:root:not([data-theme="light"]){--surface-1:#191919;--text-primary:#efefef;
--text-secondary:#9c9c9c;--grid:#2c2c2c;--axis:#4a4a4a;--s1:#338ced;--s2:#e76624;--s3:#00a888;--s4:#d28e05;--s5:#e24d8b;--s6:#0aac23;--s7:#9887ef}}
:root[data-theme="dark"]{--surface-1:#191919;--text-primary:#efefef;--text-secondary:#9c9c9c;--grid:#2c2c2c;--axis:#4a4a4a;
--s1:#338ced;--s2:#e76624;--s3:#00a888;--s4:#d28e05;--s5:#e24d8b;--s6:#0aac23;--s7:#9887ef}
body{margin:0;background:var(--surface-1);color:var(--text-primary);font:14px/1.45 system-ui,-apple-system,"Segoe UI",sans-serif}
main{max-width:1100px;margin:0 auto;padding:24px 16px}
h1{font-size:20px;margin:0 0 4px}p.sub{color:var(--text-secondary);margin:0 0 20px}
.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,480px),1fr));gap:24px}
h2{font-size:15px;margin:0 0 6px}
.legend{display:flex;flex-wrap:wrap;gap:6px 14px;margin:0 0 6px;font-size:12px;color:var(--text-primary)}
.legend span{display:inline-flex;align-items:center;gap:6px}.legend i{width:14px;height:3px;border-radius:2px;display:inline-block}
svg{width:100%;height:auto;display:block;overflow:visible}
.tick{fill:var(--text-secondary);font-size:11px}.gl{stroke:var(--grid);stroke-width:1}.ax{stroke:var(--axis)}
.tip{position:fixed;pointer-events:none;background:var(--surface-1);border:1px solid var(--axis);border-radius:6px;
padding:6px 8px;font-size:12px;box-shadow:0 2px 8px rgba(0,0,0,.15);display:none;z-index:5}
table{border-collapse:collapse;font-size:12px;margin-top:8px;width:100%}td,th{padding:3px 6px;text-align:right;border-bottom:1px solid var(--grid)}
td:first-child,th:first-child{text-align:left}
details{margin-top:6px;color:var(--text-secondary)}
</style></head><body><main>
<h1>AFDM and OTFS at equal pilot shares: 20 MHz / 15 kHz</h1>
<p class="sub">CCDF of instantaneous power over mean, pooled over NTRIALS bursts of 8 ms each, measured at the 4&times; generation rate after the 5G TX mask. The pilot is set by its share of transmitted power (pilot power over total power). AFDM: c1 = 3/(2N), irrational c2, one DAFT-domain pilot per symbol with 539 guard bins. OTFS: rectangular pulse, one prefix per frame, embedded DD pilot with a 905-bin guard (543 at N = 4). The grid table under each panel gives burst-PAPR means for every N.</p>
<div class="grid" id="g"></div></main><div class="tip" id="tip"></div>
<script>
const P=PANELS, W=520,H=340,ml=48,mr=12,mt=8,mb=38, x0=4,x1=24, ylo=-6, yhi=0;
const sx=x=>ml+(x-x0)/(x1-x0)*(W-ml-mr), sy=y=>mt+(yhi-Math.log10(y))/(yhi-ylo)*(H-mt-mb);
const tip=document.getElementById('tip');
P.forEach((p,pi)=>{
 const d=document.createElement('section');
 let s=`<h2>${p.mod}</h2><div class="legend">`+p.series.map((q,i)=>`<span><i style="background:var(--s${i+1})"></i>${q.name}</span>`).join('')+`</div>`;
 s+=`<svg viewBox="0 0 ${W} ${H}" role="img" aria-label="CCDF ${p.mod}">`;
 for(let e=ylo;e<=yhi;e++){s+=`<line class="gl" x1="${ml}" x2="${W-mr}" y1="${sy(10**e)}" y2="${sy(10**e)}"/><text class="tick" x="${ml-6}" y="${sy(10**e)+4}" text-anchor="end">1e${e}</text>`}
 for(let x=x0;x<=x1;x+=2){s+=`<text class="tick" x="${sx(x)}" y="${H-mb+16}" text-anchor="middle">${x}</text>`}
 s+=`<line class="ax" x1="${ml}" x2="${W-mr}" y1="${H-mb}" y2="${H-mb}"/>`;
 s+=`<text class="tick" x="${(ml+W-mr)/2}" y="${H-4}" text-anchor="middle">power / mean (dB)</text>`;
 p.series.forEach((q,i)=>{const pts=q.pts.filter(v=>v[0]>=x0&&v[0]<=x1&&v[1]>=10**ylo);
  s+=`<polyline fill="none" stroke="var(--s${i+1})" stroke-width="2" stroke-linejoin="round" points="${pts.map(v=>sx(v[0]).toFixed(1)+','+sy(v[1]).toFixed(1)).join(' ')}"/>`});
 s+=`<line id="ch${pi}" class="ax" y1="${mt}" y2="${H-mb}" style="display:none"/><rect x="${ml}" y="${mt}" width="${W-ml-mr}" height="${H-mt-mb}" fill="transparent" id="hit${pi}"/></svg>`;
 s+=`<table><tr><th>Waveform</th><th>Burst PAPR mean (dB)</th><th>std (dB)</th><th>Pilot share</th></tr>`+p.series.map(q=>`<tr><td>${q.name}</td><td>${q.papr.toFixed(2)}</td><td>${q.std.toFixed(2)}</td><td>${q.pf?Math.round(q.pf*100)+'%':'&mdash;'}</td></tr>`).join('')+`</table>`;
 s+=`<table><tr><th>Burst PAPR mean (dB)</th><th>no pilot</th><th>1% pilot</th><th>10% pilot</th></tr>`+p.grid.map(g=>`<tr><td>${g[0]}</td>`+g.slice(1).map(v=>`<td>${v.toFixed(2)}</td>`).join('')+`</tr>`).join('')+`</table>`;
 d.innerHTML=s; document.getElementById('g').appendChild(d);
 const svg=d.querySelector('svg'),hit=d.querySelector('#hit'+pi),ch=d.querySelector('#ch'+pi);
 hit.addEventListener('mousemove',ev=>{const r=svg.getBoundingClientRect(),k=W/r.width,x=x0+((ev.clientX-r.left)*k-ml)/(W-ml-mr)*(x1-x0);
  const xr=Math.round(x*10)/10; ch.setAttribute('x1',sx(xr));ch.setAttribute('x2',sx(xr));ch.style.display='';
  const rows=p.series.map((q,i)=>{const v=q.pts.find(t=>Math.abs(t[0]-xr)<0.05);return `<div><i style="display:inline-block;width:10px;height:3px;background:var(--s${i+1});margin-right:6px"></i>${q.name}: ${v?v[1].toExponential(1):'&lt;1e-7'}</div>`}).join('');
  tip.innerHTML=`<b>${xr.toFixed(1)} dB</b>${rows}`;tip.style.display='block';tip.style.left=Math.min(ev.clientX+14,innerWidth-230)+'px';tip.style.top=(ev.clientY+14)+'px'});
 hit.addEventListener('mouseleave',()=>{tip.style.display='none';ch.style.display='none'});
});
</script></body></html>"""
ntr = 60
html = html.replace("PANELS", json.dumps(panels)).replace("NTRIALS", str(ntr))
out = os.path.join(res, "proto_share_ccdf.html")
with open(out, "w", encoding="utf-8") as f:
    f.write(html)
print("wrote", out)
