/*
 * request_common.js: helpers shared by the signal request scripts
 * (nr_request.js, wifi_request.js; TODO item 14).
 */
'use strict';
const fs = require('fs');

const MAX_BODY = 20000;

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

function setOutput(kv) {
  const f = process.env.GITHUB_OUTPUT;
  if (f) fs.appendFileSync(f, Object.entries(kv).map(([k, v]) => `${k}=${v}`).join('\n') + '\n');
}

const csvRows = text => {
  const lines = String(text).trim().split(/\r?\n/), h = lines[0].split(',');
  return lines.slice(1).map(l => { const v = l.split(','), o = {}; h.forEach((k, i) => { o[k] = v[i]; }); return o; });
};

/* Issue forms render each field as "### <label>\n\n<value>"; LABELS maps
 * the labels to field names, and a field left empty reads "_No response_". */
function formFields(body, labels) {
  if (typeof body !== 'string' || !body.trim()) throw new Error('the issue body is empty');
  if (body.length > MAX_BODY) throw new Error(`the issue body is over ${MAX_BODY} characters`);
  const f = {}, parts = body.split(/^###\s+/m).slice(1);
  for (const p of parts) {
    const nl = p.indexOf('\n'), label = (nl < 0 ? p : p.slice(0, nl)).trim();
    const value = (nl < 0 ? '' : p.slice(nl + 1)).trim();
    if (labels[label]) f[labels[label]] = value === '_No response_' ? '' : value;
  }
  return f;
}

const intField = (s, name, e) => {
  if (!/^\d{1,4}$/.test(s || '')) { e.push(`${name} must be a whole number, got "${String(s || '').slice(0, 20)}"`); return NaN; }
  return Number(s);
};

/* The tolerance field: empty gives the default. */
function tolField(s, TOL, e) {
  if (!s) return TOL.def;
  const tol = Number(s);
  if (!/^\d*\.?\d+$/.test(s) || !(tol >= TOL.min && tol <= TOL.max)) e.push(`Tolerance must be between ${TOL.min} and ${TOL.max} dB`);
  return tol;
}

/* The PAPR target field against the library's measured mean and spread:
 * "mean" (or empty), or a dB value within maxSigma standard deviations. */
function targetField(s, lib, tol, maxSigma, e) {
  const t = (s || 'mean').trim().toLowerCase().replace(/\s*db$/, '');
  if (t === 'mean' || t === 'avg' || t === '') return { kind: 'mean', tolDb: tol };
  if (/^\d{1,2}(\.\d{1,4})?$/.test(t)) {
    const v = Number(t);
    if (Math.abs(v - lib.mean) > maxSigma * lib.std)
      e.push(`PAPR target ${v} dB is more than ${maxSigma} standard deviations from this configuration's mean ` +
        `(${lib.mean.toFixed(3)} ± ${lib.std.toFixed(3)} dB); request ${(lib.mean - maxSigma * lib.std).toFixed(2)} to ` +
        `${(lib.mean + maxSigma * lib.std).toFixed(2)} dB. Rarer levels need a measured pool (TODO item 12).`);
    return { kind: 'db', value: v, tolDb: tol };
  }
  e.push('PAPR target must be "mean" or a number in dB, such as 11.9');
  return null;
}

/* The parse command's tail: on errors, ok=false and a comment; otherwise
 * request.json and ok=true. */
function parseCommand(o, build) {
  const write = text => { if (o.comment) fs.writeFileSync(o.comment, text); console.log(text); };
  const seed = Number(o['search-seed']);
  if (!Number.isInteger(seed) || seed < 0 || seed > 4294967295) throw new Error('--search-seed must be an integer in [0, 2^32 - 1]');
  let res;
  try {
    const body = o['issue-body-env'] ? process.env[o['issue-body-env']] : fs.readFileSync(o._[1], 'utf8');
    res = build(body, seed);
  } catch (err) { res = { errors: [err.message] }; }
  if (res.errors.length) {
    setOutput({ ok: 'false' });
    write(['**Request not run.** The request did not pass its checks:', '']
      .concat(res.errors.map(x => '- ' + x), ['', 'Edit this issue to correct it; the check runs again.']).join('\n') + '\n');
    process.exit(1);
  }
  fs.writeFileSync(o.out, JSON.stringify(res.request, null, 2) + '\n');
  setOutput({ ok: 'true' });
  console.log(JSON.stringify(res.request));
}

/* One-row CSV from MATLAB's writetable. */
const oneRow = p => csvRows(fs.readFileSync(p, 'utf8'))[0];
const truthy = v => v === '1' || v === 'true' || v === 'True';

module.exports = { MAX_BODY, parseArgs, setOutput, csvRows, formFields, intField, tolField, targetField,
  parseCommand, oneRow, truthy };
