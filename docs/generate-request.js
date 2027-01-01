/*
 * generate-request.js: the Generate page's WiFi and 5G NR requests
 * (TODO item 14).
 *
 * These signals are made by the library's MATLAB generators, which a
 * browser cannot run, so the page does not generate them: it helps the
 * user choose a configuration the library has measured and a target the
 * workflow will accept, shows the library's mean and spread for it, and
 * opens the request issue form with every field filled in. The workflow
 * (request-wifi.yml, request-nr.yml) runs the search, validates the file
 * and replies on the issue with its ID and a download.
 *
 * What may be requested comes from docs/request-rules.js, which the
 * workflows' parsers use too, and from the same target tables.
 */
'use strict';
(function () {
  const Q = window.PASigRequest;
  const RAW = `https://raw.githubusercontent.com/${Q.REPO}/main/`;
  const $ = (id) => document.getElementById(id);

  /* One entry per choice of the Standard select: the issue form it opens,
   * the dropdown choice it fills in, and how a target-table row reads. */
  const KINDS = [];
  for (const [label, v] of Object.entries(Q.WIFI.PHYS)) {
    KINDS.push({
      key: 'wifi-' + v.phy, group: 'WiFi', label: label, form: Q.WIFI, field: { std: label },
      short: `WiFi ${v.gen} (${v.phy.toUpperCase()})`,
      match: (r) => r.standard === v.phy,
      settings: 'One spatial stream, single user, 16 µs between packets, as in the library.',
    });
  }
  for (const [label, v] of Object.entries(Q.NR.LINKS)) {
    KINDS.push({
      key: 'nr-' + v.direction + '-' + v.waveform, group: '5G NR', label: label, form: Q.NR, field: { link: label },
      short: `NR ${v.direction.toUpperCase()} ${v.waveform.toUpperCase()}`,
      match: (r) => r.direction === v.direction && r.waveform === v.waveform && r.mcs_table === '64QAM',
      settings: v.direction === 'dl' ?
        'MCS from the 64QAM table. SSB and PDCCH on and every slot allocated, as in the library.' :
        'MCS from the 64QAM table. Every slot allocated, as in the library.',
    });
  }

  const state = { rows: { wifi: null, nr: null }, tails: { wifi: [] }, failed: false };
  const kind = () => KINDS.find(k => k.key === $('reqKind').value);
  const isNr = (k) => k.form === Q.NR;
  const rowsOf = (k) => state.rows[isNr(k) ? 'nr' : 'wifi'];
  /* Measured configurations of this kind: the data-field rows, as the
   * parsers' libraryTarget reads them. */
  const measured = (k) => (rowsOf(k) || []).filter(r => r.mode === 'data' && k.match(r));
  const bwKey = (r) => (r.scs === undefined ? `${Number(r.bw)}` : `${Number(r.bw)}/${Number(r.scs)}`);

  async function loadTables() {
    try {
      const [w, n] = await Promise.all([Q.WIFI.targets, Q.NR.targets].map(async (p) => {
        const r = await fetch(RAW + p);
        if (!r.ok) throw new Error(`${p}: ${r.status}`);
        return Q.csvRows(await r.text());
      }));
      state.rows = { wifi: w, nr: n };
    } catch (e) {
      state.failed = true;
    }
    /* The WiFi pools are optional: without them the parser, and so the
     * page, fall back to the library's mean and spread. */
    try {
      const r = await fetch(RAW + Q.WIFI.tails);
      if (r.ok) state.tails.wifi = Q.csvRows(await r.text());
    } catch (e) { /* no pools */ }
    fillBandwidths();
  }

  /* Refill a select with [value, text] pairs, keeping the current value if
   * it is still offered. */
  function fill(sel, pairs) {
    const keep = sel.value;
    sel.innerHTML = '';
    for (const [v, t] of pairs) sel.add(new Option(t, v));
    if (pairs.some(([v]) => v === keep)) sel.value = keep;
  }

  function fillBandwidths() {
    const k = kind();
    const seen = new Map();
    for (const r of measured(k)) seen.set(bwKey(r), r);
    const pairs = [...seen.entries()]
      .sort((a, b) => Number(a[1].bw) - Number(b[1].bw) || Number(a[1].scs || 0) - Number(b[1].scs || 0))
      .map(([v, r]) => [v, r.scs === undefined ? `${Number(r.bw)} MHz` : `${Number(r.bw)} MHz, ${Number(r.scs)} kHz`]);
    $('reqBwLabel').textContent = isNr(k) ? 'Bandwidth and subcarrier spacing' : 'Bandwidth';
    fill($('reqBw'), pairs);
    fillMcs();
  }

  function fillMcs() {
    const k = kind(), b = $('reqBw').value;
    const mcs = [...new Set(measured(k).filter(r => bwKey(r) === b).map(r => Number(r.mcs)))].sort((x, y) => x - y);
    fill($('reqMcs'), mcs.map(m => [String(m), `MCS ${m}`]));
    refresh();
  }

  /* The configuration as the parser's libraryTarget takes it. */
  function config() {
    const k = kind(), [bw, scs] = $('reqBw').value.split('/').map(Number), mcs = Number($('reqMcs').value);
    if (isNr(k)) return Object.assign({}, Q.NR.LINKS[k.label], { bandwidthMHz: bw, scsKHz: scs, mcs: mcs });
    return { phy: Q.WIFI.PHYS[k.label].phy, bandwidthMHz: bw, mcs: mcs };
  }

  /* The tolerance field as the parser reads it: empty gives the default. */
  function tolerance() {
    const s = $('reqTol').value.trim();
    if (!s) return { tol: Q.TOL.def, error: null };
    const t = Number(s);
    return /^\d*\.?\d+$/.test(s) && t >= Q.TOL.min && t <= Q.TOL.max ? { tol: t, error: null } :
      { tol: t, error: `Tolerance must be between ${Q.TOL.min} and ${Q.TOL.max} dB` };
  }

  function refresh() {
    const k = kind(), ref = $('reqRef'), note = $('reqNote'), btn = $('reqOpen');
    $('reqSettings').textContent = k.settings;
    const ready = rowsOf(k) && $('reqBw').value && $('reqMcs').value !== '';
    if (!ready) {
      ref.innerHTML = state.failed ?
        '<p class="analysis-note">The library\'s target tables could not be loaded, so the configurations cannot be listed. ' +
        'The request forms on GitHub can still be filled in by hand.</p>' :
        '<p class="analysis-busy">Loading the library\'s measured configurations&hellip;</p>';
      btn.disabled = true; note.textContent = ''; return;
    }

    const c = config(), lib = k.form.libraryTarget(rowsOf(k), c);
    const range = isNr(k) ? null : Q.WIFI.poolRange(state.tails.wifi, c, Number($('reqMb').value));
    const tol = tolerance(), tgt = Q.targetCheck($('reqTarget').value, lib, tol.tol, null, range);
    const lo = range ? range.lo : lib.mean - Q.MAX_SIGMA * lib.std, hi = range ? range.hi : lib.mean + Q.MAX_SIGMA * lib.std;
    ref.innerHTML =
      `<h3>The library's ${escapeHtml(k.short)}, MCS ${c.mcs}, ${c.bandwidthMHz} MHz` +
      (isNr(k) ? `, ${c.scsKHz} kHz` : '') + '</h3>' +
      '<dl class="analysis-grid">' +
      `<div><dt>Mean PAPR</dt><dd>${lib.mean.toFixed(3)} dB</dd></div>` +
      `<div><dt>Std</dt><dd>${lib.std.toFixed(3)} dB</dd></div>` +
      `<div><dt>Loops measured</dt><dd>${lib.n}</dd></div>` +
      `<div><dt>Requestable</dt><dd>${lo.toFixed(2)} to ${hi.toFixed(2)} dB</dd></div>` +
      '</dl>' +
      '<p class="analysis-note">Data-field PAPR, 4× oversampled, as the library\'s files are measured. ' +
      (range ?
        `A dB target must lie between the levels 1 candidate in 50 falls below and above at this file size, measured on ` +
        `${range.n} candidates (mean ${range.mean.toFixed(3)} dB); the search cannot reliably reach a rarer level.</p>` :
        `A dB target must be within ${Q.MAX_SIGMA} σ of the mean; rarer levels need a measured pool (TODO item 12).</p>`);

    const errs = [tol.error, tgt.error].filter(Boolean);
    note.textContent = errs.map(x => (/[.!?]$/.test(x) ? x : x + '.')).join(' ');
    note.classList.toggle('field-error', errs.length > 0);
    btn.disabled = errs.length > 0;
    btn.dataset.url = errs.length ? '' : issueUrl(k, c, tgt.target, tol.tol);
  }

  function issueUrl(k, c, target, tol) {
    const values = Object.assign({}, k.field, {
      bw: String(c.bandwidthMHz), mcs: String(c.mcs), mb: $('reqMb').value,
      target: target.kind === 'mean' ? 'mean' : String(target.value), tol: String(tol),
    });
    if (isNr(k)) values.scs = String(c.scsKHz);
    const title = `${k.short} MCS ${c.mcs}, ${c.bandwidthMHz} MHz` + (isNr(k) ? ` ${c.scsKHz} kHz` : '') +
      `, ${values.mb} MB, ${target.kind === 'mean' ? 'mean' : target.value + ' dB'}`;
    return Q.issueUrl(k.form, values, title);
  }

  function escapeHtml(s) {
    return String(s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  }

  function init() {
    const sel = $('reqKind');
    for (const g of ['WiFi', '5G NR']) {
      const og = document.createElement('optgroup');
      og.label = g;
      for (const k of KINDS.filter(x => x.group === g)) og.appendChild(new Option(k.group === 'WiFi' ? k.label : `5G NR ${k.label.charAt(0).toLowerCase()}${k.label.slice(1)}`, k.key));
      sel.appendChild(og);
    }
    sel.value = 'wifi-he';
    fill($('reqMb'), Q.SIZES.map(s => [String(s), `${s} MB`]));
    $('reqTol').placeholder = String(Q.TOL.def);
    sel.addEventListener('change', fillBandwidths);
    $('reqBw').addEventListener('change', fillMcs);
    ['reqMcs', 'reqMb'].forEach(id => $(id).addEventListener('change', refresh));
    ['reqTarget', 'reqTol'].forEach(id => $(id).addEventListener('input', refresh));
    $('reqForm').addEventListener('submit', (ev) => {
      ev.preventDefault();
      const url = $('reqOpen').dataset.url;
      if (url) window.open(url, '_blank', 'noopener');
    });
    fillBandwidths();
    loadTables();
  }

  init();
})();
