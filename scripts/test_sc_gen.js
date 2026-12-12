/*
 * test_sc_gen.js: check the JavaScript SC generator (docs/sc-gen.js)
 * against every published single-carrier file.
 *
 * For each .bin under Signals/Single Carrier it regenerates the loop from
 * the seed and column recorded in the file's _properties.csv and compares
 * the float32 samples with the published bytes. With --search it also
 * replays pa_sc_loop.m's search (config seed, target from
 * Code/SC/sc_papr_targets.csv, tolerance 0.02 dB) for files whose search
 * costs at most --budget samples, and checks it lands on the same seed
 * and column.
 *
 * Usage (no Node on this machine: VS Code's Code.exe with
 * ELECTRON_RUN_AS_NODE=1 works as Node):
 *   node scripts/test_sc_gen.js [--search] [--budget 2e9] [--filter 1k]
 * Writes Validation/sc_js_port.csv and exits 1 if any file fails.
 */
'use strict';
const fs = require('fs'), path = require('path'), crypto = require('crypto');

const repo = path.resolve(__dirname, '..');
const G = require(path.join(repo, 'docs', 'sc-gen.js'));
const args = process.argv.slice(2);
const opt = {
  search: args.includes('--search'),
  budget: args.includes('--budget') ? Number(args[args.indexOf('--budget') + 1]) : 2e9,
  filter: args.includes('--filter') ? args[args.indexOf('--filter') + 1] : null,
};

const SYM = { '100': 100, '1k': 1e3, '10k': 1e4, '100k': 1e5, '1M': 1e6 };
const TOL = 0.02;

function walk(d, out) {
  for (const e of fs.readdirSync(d, { withFileTypes: true })) {
    const p = path.join(d, e.name);
    if (e.isDirectory()) walk(p, out);
    else if (e.name.endsWith('.bin')) out.push(p);
  }
  return out;
}
function readCsvKV(p) {
  const kv = {};
  for (const line of fs.readFileSync(p, 'utf8').split(/\r?\n/)) {
    const i = line.indexOf(',');
    if (i > 0) kv[line.slice(0, i)] = line.slice(i + 1);
  }
  return kv;
}
function readTargets() {
  const lines = fs.readFileSync(path.join(repo, 'Code', 'SC', 'sc_papr_targets.csv'), 'utf8').trim().split(/\r?\n/);
  const h = lines[0].split(','), t = new Map();
  for (const l of lines.slice(1)) {
    const v = l.split(','), r = {};
    h.forEach((k, i) => { r[k] = Number(v[i]); });
    t.set(r.order + '/' + r.alpha.toFixed(2) + '/' + r.nsym, r.mean_db);
  }
  return t;
}
function readDraws() {
  const lines = fs.readFileSync(path.join(repo, 'Validation', 'sc_validation.csv'), 'utf8').trim().split(/\r?\n/);
  const h = lines[0].split(','), fi = h.indexOf('file'), di = h.indexOf('draws'), m = new Map();
  for (const l of lines.slice(1)) { const v = l.split(','); m.set(v[fi], Number(v[di])); }
  return m;
}

const targets = readTargets(), drawsPublished = readDraws();
let files = walk(path.join(repo, 'Signals', 'Single Carrier'), []).sort();
if (opt.filter) files = files.filter(f => f.includes(opt.filter));

const rows = [];
let fails = 0;
const t0 = Date.now();
for (const f of files) {
  const name = path.basename(f);
  const m = name.match(/^sc_(\d+)qam_rrc_alpha=([\d.]+)_sym=(\w+)_osf=(\d+)_papr=(avg|max)\.bin$/);
  if (!m) { console.log('skip (name)', name); continue; }
  const order = +m[1], alpha = +m[2], nsym = SYM[m[3]], osf = +m[4], variant = m[5];
  const props = readCsvKV(f.replace(/\.bin$/, '_properties.csv'));
  const seed = +props.rngSeed, column = +props.rngColumn;

  const ts = Date.now();
  const y = G.scLoop({ order, alpha, nsym, osf, seed, column });
  const mine = G.toFloat32IQ(y.re, y.im);
  const pub = fs.readFileSync(f);
  const a = new Float32Array(mine.buffer), b = new Float32Array(pub.buffer.slice(pub.byteOffset, pub.byteOffset + pub.length));
  let same = 0, maxDiff = 0, maxUlp = 0;
  const ai = new Int32Array(mine.buffer), bi = new Int32Array(b.buffer);
  const lenOK = a.length === b.length;
  if (lenOK) {
    for (let i = 0; i < a.length; i++) {
      if (ai[i] === bi[i]) same++;
      else {
        maxDiff = Math.max(maxDiff, Math.abs(a[i] - b[i]));
        maxUlp = Math.max(maxUlp, Math.abs(ai[i] - bi[i]));   // same sign near-equal floats
      }
    }
  }
  const paprJs = G.paprDb(y.re, y.im), paprPub = +props.PAPR_dB;
  const row = {
    file: name, samples: a.length / 2, lengthOK: lenOK ? 1 : 0,
    identicalFrac: lenOK ? same / a.length : 0, maxAbsDiff: maxDiff, maxUlp: maxUlp,
    paprJs: paprJs, paprPublished: paprPub, paprDiff: paprJs - paprPub,
    sha256Js: crypto.createHash('sha256').update(mine).digest('hex'),
    sha256Published: crypto.createHash('sha256').update(pub).digest('hex'),
    searchSeed: '', searchColumn: '', searchOK: '',
    ms: 0,
  };
  // Pass: same length; every sample within one float32 ulp at full scale
  // (2^-24; samples are peak-normalized to 1, so this is the cast's own
  // rounding step, and ulp counts near zero would overstate tiny gaps);
  // PAPR within 1e-4 dB (_properties.csv prints it to 4 decimals).
  row.pass = lenOK && maxDiff <= Math.pow(2, -24) && Math.abs(row.paprDiff) < 1e-4 ? 1 : 0;

  if (opt.search) {
    const L = nsym * osf, d = drawsPublished.get(name);
    if (d !== undefined && d * L <= opt.budget) {
      const tgt = targets.get(order + '/' + alpha.toFixed(2) + '/' + (variant === 'avg' ? nsym : 1e6));
      const purpose = variant === 'avg' ? 1 : 2;
      const s = G.selectLoop({ order, alpha, nsym, osf, targetDb: tgt, tolDb: TOL,
        seed0: G.configSeed(order, alpha, nsym, purpose), maxDraws: 2 * d + 10 });
      row.searchSeed = s ? s.seed : 'none';
      row.searchColumn = s ? s.column : 'none';
      row.searchOK = s && s.seed === seed && s.column === column ? 1 : 0;
      if (!row.searchOK) row.pass = 0;
    }
  }
  row.ms = Date.now() - ts;
  if (!row.pass) fails++;
  rows.push(row);
  console.log(`${row.pass ? 'PASS' : 'FAIL'} ${name}  identical ${(100 * row.identicalFrac).toFixed(4)}%  maxUlp ${maxUlp}  ` +
    `dPAPR ${row.paprDiff.toExponential(1)}${row.searchOK !== '' ? '  search ' + (row.searchOK ? 'same seed/col' : `-> ${row.searchSeed}/${row.searchColumn}`) : ''}  ${row.ms} ms`);
}

const cols = Object.keys(rows[0] || {});
const csv = [cols.join(',')].concat(rows.map(r => cols.map(c => r[c]).join(','))).join('\n') + '\n';
const out = path.join(repo, 'Validation', opt.filter ? 'sc_js_port_partial.csv' : 'sc_js_port.csv');
fs.writeFileSync(out, csv);
const byteIdentical = rows.filter(r => r.sha256Js === r.sha256Published).length;
console.log(`\n${rows.length - fails} of ${rows.length} pass; ${byteIdentical} byte-identical files; ` +
  `${rows.filter(r => r.searchOK === 1).length} searches replayed to the same seed/column. ` +
  `${((Date.now() - t0) / 1000).toFixed(0)} s. Report: ${out}`);
process.exit(fails ? 1 : 0);
