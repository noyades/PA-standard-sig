/*
 * nr_request.js: the Node side of the 5G NR request path (TODO item 14).
 *
 * A "Request a 5G NR signal" issue asks for one library configuration at
 * a PAPR target. The request-nr workflow runs
 *
 *   node scripts/nr_request.js parse --issue-body-env ISSUE_BODY
 *        --search-seed N --out request.json [--comment comment.md]
 *     Parses the issue form, checks the configuration against
 *     Code/5G/papr_5g_targets.csv and the target against the library's
 *     measured mean and spread, and writes the request that
 *     Code/5G/papr_5g_request.m reads. Writes ok=true|false to
 *     $GITHUB_OUTPUT; on a bad request writes the reasons to --comment.
 *
 *   node scripts/nr_request.js record --request request.json --out-dir DIR
 *        --validation validation.csv --regen regen.csv --commit SHA
 *        --matlab R2026a [--run-url URL] [--issue N] [--registry registry]
 *        [--write] [--comment comment.md]
 *     Builds the recipe record from MATLAB's result.json and sidecar, the
 *     file's SHA-256, validate_5g_file's verdict and the same-run
 *     regeneration check; with --write a new record is written to
 *     <registry>/nr/<id>.json. Writes id= and status= (new | exists |
 *     failed) to $GITHUB_OUTPUT.
 *
 * NR identity and ID. NR files are not byte-reproducible across machines
 * (the last bits of MATLAB's double-precision FFTs differ between
 * operating systems and CPUs; TODO item 14, step 5), so unlike SC the
 * identity does not contain the file's hash. It pins what determines the
 * signal instead: the configuration, the seed, and the code (generator
 * commit and MATLAB release). The ID is 'pasig-nr-' + the first 12 hex
 * digits of SHA-256(JCS(identity)), as for SC (docs/recipe.js). The
 * file's SHA-256 is recorded under measured.sha256 as a checksum of the
 * file this run made; a regeneration elsewhere is checked by tolerance
 * (every value within 2^-24 of full scale, PAPR within 1e-6 dB:
 * Code/5G/check_5g_regen.m).
 *
 * The issue body is untrusted: it arrives in an environment variable, is
 * matched field by field against fixed choices and numeric limits, and
 * only numbers and fixed strings reach request.json.
 */
'use strict';
const fs = require('fs'), path = require('path'), crypto = require('crypto');
const R = require(path.join(__dirname, '..', 'docs', 'recipe.js'));
const C = require('./request_common.js');

const ROOT = path.join(__dirname, '..');
const TARGETS = path.join(ROOT, 'Code', '5G', 'papr_5g_targets.csv');
const NR_ID_RE = /^pasig-nr-[0-9a-f]{12}$/;
const FORMAT = 'f32le-iq-peak1';
const MAX_ATTEMPTS = 3000;
const MAX_SIGMA = 2.5;                 // a dB target within this many std of the mean
const TOL = { def: 0.05, min: 0.02, max: 0.2 };
const SIZES = [4, 8];
const LINKS = {
  'Downlink, CP-OFDM': { direction: 'dl', waveform: 'cp-ofdm' },
  'Uplink, CP-OFDM': { direction: 'ul', waveform: 'cp-ofdm' },
  'Uplink, DFT-s-OFDM': { direction: 'ul', waveform: 'dft-s-ofdm' },
};
/* Issue form labels (.github/ISSUE_TEMPLATE/request-nr.yml) -> fields. */
const LABELS = {
  'Link and waveform': 'link', 'Bandwidth (MHz)': 'bw', 'Subcarrier spacing (kHz)': 'scs',
  'MCS (64QAM table)': 'mcs', 'File size (MB)': 'mb', 'PAPR target': 'target', 'Tolerance (dB)': 'tol',
};

/* The library's measured target for a configuration (data-field PAPR,
 * as papr_5g_target reads it), or null. */
function libraryTarget(rows, c) {
  const r = rows.find(x => x.direction === c.direction && x.waveform === c.waveform && x.mcs_table === '64QAM' &&
    Number(x.mcs) === c.mcs && Number(x.bw) === c.bandwidthMHz && Number(x.scs) === c.scsKHz && x.mode === 'data');
  return r ? { mean: Number(r.mean_db), std: Number(r.std_db), n: Number(r.trials) } : null;
}

/* Returns { request, errors, target } from the form fields. */
function buildRequest(f, searchSeed, rows) {
  const e = [];
  const link = LINKS[f.link];
  if (!link) e.push(`Link and waveform must be one of: ${Object.keys(LINKS).join('; ')}`);
  const bw = C.intField(f.bw, 'Bandwidth', e), scs = C.intField(f.scs, 'Subcarrier spacing', e);
  const mcs = C.intField(f.mcs, 'MCS', e), mb = C.intField(f.mb, 'File size', e);
  if (isFinite(mb) && !SIZES.includes(mb)) e.push(`File size must be ${SIZES.join(' or ')} MB`);
  const tol = C.tolField(f.tol, TOL, e);
  if (e.length) return { errors: e };

  const c = { direction: link.direction, waveform: link.waveform, bandwidthMHz: bw, scsKHz: scs, mcs: mcs };
  const lib = libraryTarget(rows, c);
  if (!lib) return { errors: [`The library has no measured target for ${f.link}, MCS ${mcs}, ${bw} MHz, ${scs} kHz ` +
    '(Code/5G/papr_5g_targets.csv), so this configuration cannot be requested.'] };

  const target = C.targetField(f.target, lib, tol, MAX_SIGMA, e);
  if (e.length) return { errors: e };

  return {
    errors: [],
    library: lib,
    request: Object.assign(c, { mb: mb, target: target, searchSeed: searchSeed, maxAttempts: MAX_ATTEMPTS }),
  };
}

function parse(o) {
  C.parseCommand(o, (body, seed) =>
    buildRequest(formFields(body), seed, C.csvRows(fs.readFileSync(TARGETS, 'utf8'))));
}

const formFields = body => C.formFields(body, LABELS);

async function record(o) {
  const errors = [];
  const req = JSON.parse(fs.readFileSync(o.request, 'utf8'));
  const result = JSON.parse(fs.readFileSync(path.join(o['out-dir'], 'result.json'), 'utf8'));
  if (!result.ok) errors.push(result.message || 'MATLAB found no seed for this target.');
  if (!/^[0-9a-f]{40}$/.test(o.commit || '')) errors.push('--commit must be a 40-digit git commit');
  if (!/^R20\d\d[ab]$/.test(o.matlab || '')) errors.push('--matlab must be a release such as R2026a');
  if (errors.length) return finish(o, { ok: false, errors: errors });

  const bin = path.join(o['out-dir'], result.file);
  const side = JSON.parse(fs.readFileSync(bin.replace(/\.bin$/, '.json'), 'utf8'));
  const bytes = fs.readFileSync(bin);
  const v = C.oneRow(o.validation), g = C.oneRow(o.regen);
  if (!C.truthy(v.pass)) errors.push(`validate_5g_file failed: ${v.failures}`);
  if (!C.truthy(g.identical)) errors.push('regenerating the file from its seed in the same run did not give the same bytes');
  if (Math.abs(result.paprDb - result.target.value) > result.target.tolDb + 1e-9)
    errors.push(`PAPR ${result.paprDb} dB is not within ${result.target.tolDb} dB of ${result.target.value} dB`);

  const identity = {
    schema: R.SCHEMA,
    family: 'nr',
    format: FORMAT,
    params: { direction: req.direction, waveform: req.waveform, bandwidthMHz: req.bandwidthMHz,
      scsKHz: req.scsKHz, mcs: req.mcs, mcsTable: '64QAM', sizeMB: req.mb },
    rng: { algorithm: 'mt19937ar', seed: result.seed },
    code: { commit: o.commit, matlab: o.matlab },
  };
  const rec = {
    id: await R.recipeId(identity),
    identity: identity,
    target: req.target.kind === 'mean'
      ? { kind: 'mean', value: Number(result.target.value.toFixed(6)), tolDb: result.target.tolDb }
      : { kind: 'db', value: req.target.value, tolDb: req.target.tolDb },
    measured: {
      paprDb: Number(result.paprDb.toFixed(6)),
      samples: side.exportSamples,
      sampleRateHz: side.sampleRateHz,
      numRB: side.numRB,
      sha256: crypto.createHash('sha256').update(bytes).digest('hex'),
      evmDb: Number(Number(v.evmEqDb).toFixed(1)),
      oobDb: Number(Number(v.outOfBandDb).toFixed(1)),
    },
    generator: { module: 'Code/5G/papr_5g_request.m', regenerate: 'Code/5G/papr_5g_regenerate.m',
      tolerance: 'every value within 2^-24 of full scale, PAPR within 1e-6 dB' },
    verified: { date: new Date().toISOString().slice(0, 10), run: o['run-url'] || null,
      issue: o.issue ? Number(o.issue) : null, searchSeed: req.searchSeed, attempts: result.attempts },
  };
  if (!NR_ID_RE.test(rec.id)) errors.push('internal: bad id ' + rec.id);
  if (errors.length) return finish(o, { ok: false, errors: errors, record: rec });

  // The record also goes beside the file, for the run's artifact.
  fs.writeFileSync(path.join(o['out-dir'], rec.id + '.record.json'), JSON.stringify(rec, null, 2) + '\n');
  const dir = path.join(o.registry || path.join(ROOT, 'registry'), 'nr'), file = path.join(dir, rec.id + '.json');
  if (fs.existsSync(file)) return finish(o, { ok: true, status: 'exists', record: rec });
  if (o.write) {
    fs.mkdirSync(dir, { recursive: true });
    fs.writeFileSync(file, JSON.stringify(rec, null, 2) + '\n');
  }
  return finish(o, { ok: true, status: 'new', record: rec });
}

function finish(o, res) {
  const status = res.ok ? res.status : 'failed';
  const id = res.record && NR_ID_RE.test(res.record.id) ? res.record.id : '';
  C.setOutput({ id: id, status: status });
  const lines = [];
  if (status === 'failed') {
    lines.push('**No signal registered.** The run did not produce a file that passes:', '');
    for (const e of res.errors) lines.push('- ' + e);
  } else {
    const r = res.record, p = r.identity.params, m = r.measured;
    const link = Object.keys(LINKS).find(k => LINKS[k].direction === p.direction && LINKS[k].waveform === p.waveform);
    lines.push(status === 'exists'
      ? `**Already registered** as \`${r.id}\`.`
      : `**Generated.** ID: \`${r.id}\`. It becomes permanent when the registry pull request is merged.`, '',
      '| | |', '| --- | --- |',
      `| Signal | 5G NR ${link}, MCS ${p.mcs} (64QAM table), ${p.bandwidthMHz} MHz, ${p.scsKHz} kHz, ${m.numRB} RB, ${p.sizeMB} MB |`,
      `| Sample rate | ${(m.sampleRateHz / 1e6).toFixed(2)} MS/s, ${m.samples.toLocaleString('en-US')} samples |`,
      `| PAPR | ${m.paprDb.toFixed(4)} dB (target ${r.target.kind === 'mean' ? 'the library mean, ' : ''}${r.target.value} ± ${r.target.tolDb} dB) |`,
      `| Seed | ${r.identity.rng.seed} (attempt ${r.verified.attempts} of the search) |`,
      `| EVM, out-of-band | ${m.evmDb} dB, ${m.oobDb} dB |`,
      `| Code | ${r.identity.code.commit.slice(0, 7)}, MATLAB ${r.identity.code.matlab} |`,
      `| SHA-256 of this file | \`${m.sha256}\` |`, '',
      'Download the file (`.bin`, float32 I,Q, peak 1.0), its sidecar and the record from the **Artifacts** of the workflow run' +
      (r.verified.run ? ` (${r.verified.run})` : '') + '; they are kept for 90 days. After that, regenerate the file from the ' +
      'record with `Code/5G/papr_5g_regenerate.m` at the recorded commit and MATLAB release. NR files agree across machines to ' +
      'within 2⁻²⁴ of full scale rather than byte for byte, so a regenerated file may have a different SHA-256.');
  }
  const text = lines.join('\n') + '\n';
  if (o.comment) fs.writeFileSync(o.comment, text);
  console.log(text);
  process.exit(res.ok ? 0 : 1);
}

if (require.main === module) {
  const o = C.parseArgs(process.argv.slice(2));
  const cmd = o._[0];
  Promise.resolve(cmd === 'parse' ? parse(o) : cmd === 'record' ? record(o)
    : (console.error('usage: nr_request.js parse|record ...'), process.exit(2)))
    .catch(e => { console.error(e.message); process.exit(2); });
}

module.exports = { formFields, buildRequest, libraryTarget, NR_ID_RE };
