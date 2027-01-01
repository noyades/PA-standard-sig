/*
 * request_common.js: helpers shared by the signal request scripts
 * (nr_request.js, wifi_request.js; TODO item 14).
 */
'use strict';
const fs = require('fs'), path = require('path');
const Q = require(path.join(__dirname, '..', 'docs', 'request-rules.js'));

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

const csvRows = Q.csvRows;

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

/* The PAPR target field (docs/request-rules.js targetCheck); a bad field
 * adds its reason to e. range, when given, is a measured pool's. */
function targetField(s, lib, tol, maxSigma, e, range) {
  const r = Q.targetCheck(s, lib, tol, maxSigma, range);
  if (r.error) e.push(r.error);
  return r.target;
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
