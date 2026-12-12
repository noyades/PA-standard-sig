/*
 * pasig_recipe.js: make and verify signal recipes (TODO item 14).
 *
 *   node scripts/pasig_recipe.js make --order 64 --alpha 0.25 --nsym 1000
 *        --osf 4 --seed 64258589 --column 17 [--target-db 6.3182 --tol 0.02]
 *        [--bin out.bin] [--out record.json]
 *     Generates the loop, prints its record (with ID) and optionally
 *     writes the file.
 *
 *   node scripts/pasig_recipe.js make --search --order 64 --alpha 0.25
 *        --nsym 1000 --osf 4 --seed 1234 --target-db 7.5 --tol 0.02
 *     Searches seeds from --seed, as pa_sc_loop.m does, for a loop within
 *     --tol of --target-db, then prints its record. --target-percentile N
 *     (100, 1000 or 10000) instead aims at the measured level exceeded by
 *     1 loop in N (Code/SC/sc_papr_tails.csv).
 *
 *   node scripts/pasig_recipe.js verify record.json [--registry registry]
 *        [--write] [--commit SHA] [--run-url URL] [--issue N]
 *        [--comment comment.md]
 *   node scripts/pasig_recipe.js verify --issue-body-env ISSUE_BODY ...
 *     Regenerates the file from the record's identity alone, checks the
 *     hash, the ID, the target and the signal checks (a percentile
 *     target against Code/SC/sc_papr_tails.csv). With --write a
 *     passing record is written to <registry>/sc/<id>.json. Writes
 *     id= and status= (new | exists | failed) to $GITHUB_OUTPUT when set.
 *
 * Exit status: 0 when the record verifies (new or already registered),
 * 1 when it does not, 2 on usage errors.
 */
'use strict';
const fs = require('fs'), path = require('path');
const R = require(path.join(__dirname, '..', 'docs', 'recipe.js'));
const SC = require(path.join(__dirname, '..', 'docs', 'sc-gen.js'));

const MAX_BODY = 20000;
const TAILS = path.join(__dirname, '..', R.TAIL_TABLE);
const tailLevel = () => R.parseTails(fs.readFileSync(TAILS, 'utf8'));

function parseArgs(argv) {
  const o = { _: [] };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a.startsWith('--')) {
      const k = a.slice(2), nxt = argv[i + 1];
      if (nxt === undefined || nxt.startsWith('--')) o[k] = true;
      else { o[k] = nxt; i++; }
    } else o._.push(a);
  }
  return o;
}
const num = (o, k) => (o[k] === undefined ? undefined : Number(o[k]));
function usage(msg) { console.error(msg); process.exit(2); }

function setOutput(kv) {
  const f = process.env.GITHUB_OUTPUT;
  if (!f) return;
  fs.appendFileSync(f, Object.entries(kv).map(([k, v]) => `${k}=${v}`).join('\n') + '\n');
}

/* The first ```json fenced block of an issue body (issue forms render a
 * textarea with render: json that way), else the whole body. */
function recordFromIssueBody(body) {
  if (typeof body !== 'string' || !body.trim()) throw new Error('the issue body is empty');
  if (body.length > MAX_BODY) throw new Error(`the issue body is over ${MAX_BODY} characters`);
  const m = body.match(/```(?:json)?\s*\n([\s\S]*?)\n\s*```/);
  return JSON.parse(m ? m[1] : body);
}

async function make(o) {
  const params = { order: num(o, 'order'), alpha: num(o, 'alpha'), nsym: num(o, 'nsym'), osf: num(o, 'osf') };
  let target = o['target-db'] !== undefined ? { kind: 'db', value: num(o, 'target-db'), tolDb: num(o, 'tol') || 0.02 } : null;
  if (o['target-percentile'] !== undefined) {
    if (target) usage('give --target-db or --target-percentile, not both');
    const oneIn = num(o, 'target-percentile'), lv = tailLevel()(params, oneIn);
    if (!lv) usage(`no measured 1-in-${oneIn} level for this configuration (${R.TAIL_TABLE}; osf 4, levels with at least ${R.TAIL_MIN_EXCEED} exceedances)`);
    target = { kind: 'percentile', oneIn: oneIn, value: Number(lv.value.toFixed(4)), tolDb: num(o, 'tol') || 0.02 };
  }
  let rng;
  if (o.search) {
    if (!target) usage('make --search needs --target-db or --target-percentile');
    const pre = R.checkSC(params, { algorithm: 'mt19937ar', seed: num(o, 'seed') || 0, column: 1 });
    if (pre.length) usage(pre.join('; '));
    const t0 = Date.now();
    const s = SC.selectLoop({ ...params, targetDb: target.value, tolDb: target.tolDb, seed0: num(o, 'seed') || 0,
      maxDraws: num(o, 'max-draws') || 1e6 });
    if (!s) { console.error('no loop found within the draw limit'); process.exit(1); }
    console.error(`found after ${s.draws} draws in ${((Date.now() - t0) / 1000).toFixed(1)} s`);
    rng = { algorithm: 'mt19937ar', seed: s.seed, column: s.column };
  } else {
    rng = { algorithm: 'mt19937ar', seed: num(o, 'seed'), column: num(o, 'column') || 1 };
  }
  const b = await R.buildSC({ params, rng, target, commit: o.commit || null });
  const txt = JSON.stringify(b.record, null, 2) + '\n';
  if (o.out) fs.writeFileSync(o.out, txt); else process.stdout.write(txt);
  if (o.bin) fs.writeFileSync(o.bin, b.bytes);
  if (!b.checks.pass) { console.error('signal checks failed'); process.exit(1); }
}

async function verify(o) {
  let submitted;
  try {
    if (o['issue-body-env']) submitted = recordFromIssueBody(process.env[o['issue-body-env']]);
    else if (o._[1]) submitted = JSON.parse(fs.readFileSync(o._[1], 'utf8'));
    else usage('verify needs a record file or --issue-body-env VAR');
  } catch (e) {
    return finish(o, { ok: false, errors: ['could not read a JSON record: ' + e.message] });
  }
  const v = await R.verify(submitted, { commit: o.commit || null, tailLevel: tailLevel() });
  if (!v.ok) return finish(o, v);

  const rec = v.record;
  const dir = path.join(o.registry || 'registry', 'sc');
  const file = path.join(dir, rec.id + '.json');
  if (fs.existsSync(file)) {
    const old = JSON.parse(fs.readFileSync(file, 'utf8'));
    if (R.canonical(old.identity) !== R.canonical(rec.identity))
      return finish(o, { ok: false, errors: [`ID collision: ${rec.id} is registered with a different identity`] });
    return finish(o, { ok: true, status: 'exists', record: old });
  }
  rec.verified = {
    date: new Date().toISOString().slice(0, 10),
    run: o['run-url'] || null,
    issue: o.issue ? Number(o.issue) : null,
  };
  if (o.write) {
    fs.mkdirSync(dir, { recursive: true });
    fs.writeFileSync(file, JSON.stringify(rec, null, 2) + '\n');
  }
  return finish(o, { ok: true, status: 'new', record: rec, file: file });
}

function finish(o, res) {
  const status = res.ok ? res.status : 'failed';
  const id = res.record && R.ID_RE.test(res.record.id) ? res.record.id : '';
  setOutput({ id: id, status: status });
  const lines = [];
  if (status === 'failed') {
    lines.push('**Recipe not registered.** Regenerating the file from this recipe did not verify:', '');
    for (const e of res.errors) lines.push('- ' + e);
    lines.push('', 'Fix the recipe and edit this issue to run the check again.');
  } else {
    const r = res.record, p = r.identity.params, m = r.measured;
    lines.push(status === 'exists'
      ? `**Already registered** as \`${r.id}\`. The same file was registered before; no new record is needed.`
      : `**Verified.** The file regenerates from this recipe and passes the signal checks. ID: \`${r.id}\`. ` +
        'The ID becomes permanent when the registry pull request is merged.', '',
      '| | |', '| --- | --- |',
      `| Signal | ${p.order}-QAM, exact RRC loop, roll-off ${p.alpha}, ${p.nsym} symbols, ${p.osf} samples per symbol |`,
      `| RNG | mt19937ar, seed ${r.identity.rng.seed}, column ${r.identity.rng.column} |`,
      `| PAPR | ${m.paprDb.toFixed(4)} dB${!r.target ? '' : r.target.kind === 'percentile'
        ? ` (target: the level exceeded by 1 loop in ${r.target.oneIn.toLocaleString('en-US')}, ${r.target.value} ± ${r.target.tolDb} dB)`
        : ` (target ${r.target.value} ± ${r.target.tolDb} dB)`} |`,
      `| Out-of-band power | ${m.oobDbc} dBc |`, `| Matched-filter EVM | ${m.evmDb} dB |`,
      `| SHA-256 | \`${r.identity.sha256}\` |`);
  }
  const text = lines.join('\n') + '\n';
  if (o.comment) fs.writeFileSync(o.comment, text);
  console.log(text);
  process.exit(res.ok ? 0 : 1);
}

const o = parseArgs(process.argv.slice(2));
const cmd = o._[0];
(cmd === 'make' ? make(o) : cmd === 'verify' ? verify(o) : Promise.resolve(usage('usage: pasig_recipe.js make|verify ...')))
  .catch(e => { console.error(e.message); process.exit(2); });
