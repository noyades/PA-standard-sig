/*
 * recipe.js: signal recipes and their permanent IDs (TODO item 14).
 *
 * The library does not store a generated signal, only its recipe: the
 * parameters and RNG state that regenerate it, plus the SHA-256 of the
 * bytes they produce. The ID is a hash of that identity, so anyone can
 * recompute it, it cannot be reassigned, and two people who generate the
 * same file get the same ID.
 *
 *   identity  what determines the file, and the file's hash:
 *             { schema, family, format, params, rng, sha256 }
 *   id        'pasig-' + family + '-' + the first 12 hex digits of
 *             SHA-256(JCS(identity)); JCS is the JSON Canonicalization
 *             Scheme, RFC 8785 (sorted keys, no whitespace, ECMAScript
 *             number formatting)
 *   record    { id, identity, target, measured, generator, verified? }:
 *             the identity plus what was asked for, what was measured, and
 *             which generator wrote it. Only the identity is hashed: the
 *             same file meets many targets, and a new generator version
 *             that writes the same bytes keeps the ID.
 *
 * A record is registered once a GitHub Action has regenerated the file
 * from the identity alone and matched the hash (scripts/pasig_recipe.js,
 * .github/workflows/register-recipe.yml). See registry/README.md.
 *
 * Works in the browser (window.PASigRecipe, needs window.PASigSC) and in
 * Node (require).
 */
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory(require('./sc-gen.js'));
  else root.PASigRecipe = factory(root.PASigSC);
})(typeof self !== 'undefined' ? self : this, function (SC) {
  'use strict';

  const SCHEMA = 1;
  const SC_FORMAT = 'f32le-iq-peak1';
  const ID_RE = /^pasig-sc-[0-9a-f]{12}$/;

  /* Limits on what may be generated or registered: they bound the work
   * a recipe can ask of a browser or of the Action. */
  const SC_LIMITS = {
    orders: [16, 64, 256, 1024, 4096],   // the orders checked against MATLAB's qammod
    osf: [2, 16],
    nsym: [16, 1e6],
    column: [1, 20000],
    skipBits: 2e8,          // (column - 1) * nsym * log2(order)
  };

  /* Percentile targets (TODO item 12): the PAPR level exceeded by 1 random
   * loop in oneIn, measured by pa_sc_loop('Stage', 'tails') into
   * Code/SC/sc_papr_tails.csv. A level is offered only where at least
   * TAIL_MIN_EXCEED loops of its pool exceed it: fewer leave its 95%
   * interval wider than the usual 0.02 dB tolerance. */
  const TAIL_ONE_IN = [100, 1000, 10000];
  const TAIL_COLUMNS = { 100: 'p99', 1000: 'p99_9', 10000: 'p99_99' };
  const TAIL_MIN_EXCEED = 100;
  const TAIL_TABLE = 'Code/SC/sc_papr_tails.csv';

  /* The tails table as a lookup: (params, oneIn) -> { value, lo, hi,
   * exceed, draws, drawsPerHit } or null where no usable level exists
   * (osf other than 4, a configuration not in the table, or too few
   * exceedances). */
  function parseTails(csvText) {
    const lines = String(csvText).trim().split(/\r?\n/), h = lines[0].split(','), m = new Map();
    for (const l of lines.slice(1)) {
      const v = l.split(','), o = {};
      h.forEach((k, i) => { o[k] = Number(v[i]); });
      m.set(`${o.order}/${o.alpha.toFixed(2)}/${o.nsym}`, o);
    }
    return function tailLevel(params, oneIn) {
      if (!params || params.osf !== 4 || !TAIL_COLUMNS[oneIn]) return null;
      const o = m.get(`${params.order}/${Number(params.alpha).toFixed(2)}/${params.nsym}`);
      if (!o || Math.abs(o.alpha - params.alpha) > 1e-9) return null;
      const c = TAIL_COLUMNS[oneIn], value = o[c + '_db'];
      if (!(value > 0) || !(o[c + '_exceed'] >= TAIL_MIN_EXCEED)) return null;
      return { value: value, lo: o[c + '_lo_db'], hi: o[c + '_hi_db'], exceed: o[c + '_exceed'],
        draws: o.draws, drawsPerHit: o[c + '_draws_per_hit'] };
    };
  }

  /* ---------------------------------------------------------------- */
  /* RFC 8785 canonical JSON for the values a recipe holds.            */

  function canonical(v) {
    if (v === null || typeof v === 'boolean') return JSON.stringify(v);
    if (typeof v === 'number') {
      if (!isFinite(v)) throw new Error('canonical: non-finite number');
      return JSON.stringify(v);           // ECMAScript Number::toString, as RFC 8785
    }
    if (typeof v === 'string') return JSON.stringify(v);
    if (Array.isArray(v)) return '[' + v.map(canonical).join(',') + ']';
    if (typeof v === 'object') {
      const keys = Object.keys(v).sort();  // UTF-16 code unit order, as RFC 8785
      return '{' + keys.map(k => {
        if (v[k] === undefined) throw new Error('canonical: undefined at ' + k);
        return JSON.stringify(k) + ':' + canonical(v[k]);
      }).join(',') + '}';
    }
    throw new Error('canonical: unsupported type ' + typeof v);
  }

  async function sha256Hex(data) {
    const bytes = typeof data === 'string' ? new TextEncoder().encode(data) : data;
    const d = await globalThis.crypto.subtle.digest('SHA-256', bytes);
    return Array.from(new Uint8Array(d), b => b.toString(16).padStart(2, '0')).join('');
  }

  async function recipeId(identity) {
    return 'pasig-' + identity.family + '-' + (await sha256Hex(canonical(identity))).slice(0, 12);
  }

  /* ---------------------------------------------------------------- */
  /* Parameter checks.                                                 */

  const isInt = x => typeof x === 'number' && Number.isInteger(x);

  function checkSC(params, rng) {
    const e = [], L = SC_LIMITS;
    if (!params || typeof params !== 'object') return ['params missing'];
    if (!rng || typeof rng !== 'object') return ['rng missing'];
    const { order, alpha, nsym, osf } = params;
    if (!L.orders.includes(order)) e.push('order must be one of ' + L.orders.join(', '));
    if (typeof alpha !== 'number' || !(alpha > 0 && alpha <= 1)) e.push('alpha must be in (0, 1]');
    if (!isInt(nsym) || nsym < L.nsym[0] || nsym > L.nsym[1]) e.push(`nsym must be an integer in [${L.nsym}]`);
    if (!isInt(osf) || osf < L.osf[0] || osf > L.osf[1]) e.push(`osf must be an integer in [${L.osf}]`);
    if (rng.algorithm !== 'mt19937ar') e.push("rng.algorithm must be 'mt19937ar'");
    if (!isInt(rng.seed) || rng.seed < 0 || rng.seed > 4294967295) e.push('rng.seed must be an integer in [0, 2^32 - 1]');
    if (!isInt(rng.column) || rng.column < L.column[0] || rng.column > L.column[1]) e.push(`rng.column must be an integer in [${L.column}]`);
    if (!e.length) {
      if (!SC.lengthSupported(nsym * osf)) e.push('nsym * osf must have no prime factor above 61');
      if ((rng.column - 1) * nsym * Math.log2(order) > L.skipBits) e.push('rng.column too large for this length');
      const extra = Object.keys(params).filter(k => !['order', 'alpha', 'nsym', 'osf'].includes(k));
      if (extra.length) e.push('unknown params: ' + extra.join(', '));
    }
    return e;
  }

  function checkTarget(t) {
    if (t === null || t === undefined) return [];
    const e = [];
    if (t.kind !== 'db' && t.kind !== 'percentile') e.push("target.kind must be 'db' or 'percentile'");
    if (t.kind === 'percentile' && !TAIL_ONE_IN.includes(t.oneIn)) e.push('target.oneIn must be one of ' + TAIL_ONE_IN.join(', '));
    const extra = Object.keys(t).filter(k => !['kind', 'value', 'tolDb'].concat(t.kind === 'percentile' ? ['oneIn'] : []).includes(k));
    if (extra.length) e.push('unknown target fields: ' + extra.join(', '));
    if (typeof t.value !== 'number' || !(t.value > 0 && t.value < 30)) e.push('target.value must be a PAPR in dB in (0, 30)');
    if (typeof t.tolDb !== 'number' || !(t.tolDb > 0 && t.tolDb <= 1)) e.push('target.tolDb must be in (0, 1]');
    return e;
  }

  const round = (x, d) => Number(x.toFixed(d));

  /* ---------------------------------------------------------------- */
  /* Build a record by generating the file.                            */

  /* spec: { params: {order, alpha, nsym, osf}, rng: {algorithm, seed,
   * column}, target: {kind:'db', value, tolDb} | {kind:'percentile',
   * oneIn, value, tolDb} | null, commit? }. A percentile target's value is
   * the measured level (dB) the search aimed at.
   * Returns { record, bytes, checks } or throws on bad input. */
  async function buildSC(spec) {
    const errs = checkSC(spec.params, spec.rng).concat(checkTarget(spec.target));
    if (errs.length) throw new Error(errs.join('; '));
    const p = spec.params, r = spec.rng;
    const y = SC.scLoop({ order: p.order, alpha: p.alpha, nsym: p.nsym, osf: p.osf, seed: r.seed, column: r.column });
    const bytes = SC.toFloat32IQ(y.re, y.im);
    const checks = SC.checkLoop(bytes, y.bits, p);
    const identity = {
      schema: SCHEMA,
      family: 'sc',
      format: SC_FORMAT,
      params: { order: p.order, alpha: p.alpha, nsym: p.nsym, osf: p.osf },
      rng: { algorithm: 'mt19937ar', seed: r.seed, column: r.column },
      sha256: await sha256Hex(bytes),
    };
    const t = spec.target;
    const target = !t ? null : t.kind === 'percentile'
      ? { kind: 'percentile', oneIn: t.oneIn, value: t.value, tolDb: t.tolDb }
      : { kind: 'db', value: t.value, tolDb: t.tolDb };
    const record = {
      id: await recipeId(identity),
      identity: identity,
      target: target,
      measured: {
        paprDb: round(checks.paprDb, 6),
        samples: checks.samples,
        peak: round(checks.peak, 9),
        oobDbc: round(checks.oobDbc, 1),
        evmDb: round(checks.evmDb, 1),
      },
      generator: { module: 'docs/sc-gen.js', version: SC.VERSION, commit: spec.commit || null },
    };
    return { record: record, bytes: bytes, checks: checks };
  }

  /* ---------------------------------------------------------------- */
  /* Verify a submitted record from its identity alone.                */

  /* Returns { ok, errors, record } where record is rebuilt here (the
   * submitted measurements are never trusted) and carries the
   * submitted target. opts.tailLevel (from parseTails) checks that a
   * percentile target's value is the table's level; without it a
   * percentile target is checked like a dB target. */
  async function verify(submitted, opts) {
    opts = opts || {};
    const errors = [];
    if (!submitted || typeof submitted !== 'object') return { ok: false, errors: ['not a JSON object'] };
    const id = submitted.identity;
    if (!id || typeof id !== 'object') return { ok: false, errors: ['identity missing'] };
    if (id.schema !== SCHEMA) errors.push('identity.schema must be ' + SCHEMA);
    if (id.family !== 'sc') errors.push("identity.family must be 'sc' (other families are not registrable yet)");
    if (id.format !== SC_FORMAT) errors.push("identity.format must be '" + SC_FORMAT + "'");
    if (typeof id.sha256 !== 'string' || !/^[0-9a-f]{64}$/.test(id.sha256)) errors.push('identity.sha256 must be 64 lowercase hex digits');
    const extra = Object.keys(id).filter(k => !['schema', 'family', 'format', 'params', 'rng', 'sha256'].includes(k));
    if (extra.length) errors.push('unknown identity fields: ' + extra.join(', '));
    errors.push(...checkSC(id.params, id.rng), ...checkTarget(submitted.target));
    if (errors.length) return { ok: false, errors: errors };

    const built = await buildSC({ params: id.params, rng: id.rng, target: submitted.target || null, commit: opts.commit });
    const rec = built.record, c = built.checks;
    if (rec.identity.sha256 !== id.sha256)
      errors.push(`regenerated file hash ${rec.identity.sha256} does not match identity.sha256 ${id.sha256}`);
    if (submitted.id !== undefined && submitted.id !== rec.id)
      errors.push(`id ${submitted.id} does not match the identity (expected ${rec.id})`);
    if (!c.lengthOK) errors.push('length check failed');
    if (!c.peakOK) errors.push(`peak ${c.peak} is not 1`);
    if (!c.oobOK) errors.push(`out-of-band power ${c.oobDbc.toFixed(1)} dBc is not below -100 dBc`);
    if (!c.evmOK) errors.push(`matched-filter EVM ${c.evmDb.toFixed(1)} dB is not below -100 dB`);
    if (rec.target && Math.abs(c.paprDb - rec.target.value) > rec.target.tolDb + 1e-3)
      errors.push(`PAPR ${c.paprDb.toFixed(4)} dB is not within ${rec.target.tolDb} dB of the target ${rec.target.value} dB`);
    if (rec.target && rec.target.kind === 'percentile' && opts.tailLevel) {
      const lv = opts.tailLevel(id.params, rec.target.oneIn);
      if (!lv) errors.push(`no measured 1-in-${rec.target.oneIn.toLocaleString("en-US")} level for this configuration in ${TAIL_TABLE}`);
      else if (Math.abs(lv.value - rec.target.value) > 1e-4)
        errors.push(`the target ${rec.target.value} dB is not the measured 1-in-${rec.target.oneIn.toLocaleString("en-US")} level, ${lv.value.toFixed(4)} dB (${TAIL_TABLE})`);
    }
    return { ok: errors.length === 0, errors: errors, record: rec, bytes: built.bytes };
  }

  return {
    SCHEMA: SCHEMA,
    SC_FORMAT: SC_FORMAT,
    SC_LIMITS: SC_LIMITS,
    ID_RE: ID_RE,
    canonical: canonical,
    sha256Hex: sha256Hex,
    recipeId: recipeId,
    checkSC: checkSC,
    checkTarget: checkTarget,
    TAIL_ONE_IN: TAIL_ONE_IN,
    TAIL_TABLE: TAIL_TABLE,
    TAIL_MIN_EXCEED: TAIL_MIN_EXCEED,
    parseTails: parseTails,
    buildSC: buildSC,
    verify: verify,
  };
});
