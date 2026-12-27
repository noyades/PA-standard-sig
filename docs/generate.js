/*
 * generate.js: the Generate a Signal page (TODO item 14, step 3).
 *
 * Generation runs in generate-worker.js; this file reads the form, shows
 * the library's reference distribution, its measured tail levels (stress
 * targets by rarity, TODO item 12) and a draw estimate, drives the
 * worker, and offers the file, its recipe, registration (a prefilled
 * GitHub issue) and links that regenerate the signal.
 */
'use strict';

const REPO = { owner: 'noyades', name: 'PA-standard-sig' };
const RAW = `https://raw.githubusercontent.com/${REPO.owner}/${REPO.name}/main/`;
const SC = window.PASigSC, R = window.PASigRecipe;
const $ = (id) => document.getElementById(id);

const state = {
  targets: null,        // Map 'order/alpha/nsym' -> {mean, std, trials}
  tails: null,          // R.parseTails lookup: (params, oneIn) -> level or null
  oneIn: null,          // the target is the level exceeded by 1 loop in oneIn
  msPerDraw: null,      // for the current configuration
  worker: null,
  timer: null,
  result: null,         // { record, bytes }
};

/* ------------------------------------------------------------------ */
/* Form                                                                 */

function readParams() {
  return {
    order: Number($('order').value),
    alpha: Number($('alpha').value),
    nsym: Number($('nsym').value),
    osf: Number($('osf').value),
  };
}
function readTarget() {
  const value = Number($('target').value), tolDb = Number($('tol').value);
  const lv = tailLevel(readParams(), state.oneIn);
  if (lv && Math.abs(Number(lv.value.toFixed(4)) - value) < 1e-9)
    return { kind: 'percentile', oneIn: state.oneIn, value: value, tolDb: tolDb };
  return { kind: 'db', value: value, tolDb: tolDb };
}
function tailLevel(p, oneIn) {
  return state.tails && oneIn ? state.tails(p, oneIn) : null;
}
const oneInText = (n) => `1 loop in ${n.toLocaleString('en-US')}`;
function paramErrors(p) {
  return R.checkSC(p, { algorithm: 'mt19937ar', seed: Number($('seed0').value) || 0, column: 1 });
}

function randomSeed() {
  const u = new Uint32Array(1);
  crypto.getRandomValues(u);
  return u[0] >>> 1;              // leaves room for seed0 + b below 2^32
}

/* ------------------------------------------------------------------ */
/* Reference distribution: the library's targets                       */

async function loadTargets() {
  try {
    const r = await fetch(RAW + 'Code/SC/sc_papr_targets.csv');
    if (!r.ok) throw new Error(r.status);
    const lines = (await r.text()).trim().split(/\r?\n/);
    const h = lines[0].split(','), m = new Map();
    for (const l of lines.slice(1)) {
      const v = l.split(','), o = {};
      h.forEach((k, i) => { o[k] = Number(v[i]); });
      m.set(key(o.order, o.alpha, o.nsym), { mean: o.mean_db, std: o.std_db, trials: o.trials });
    }
    state.targets = m;
  } catch (e) {
    state.targets = new Map();
  }
  refresh();
}
const key = (order, alpha, nsym) => `${order}/${Number(alpha).toFixed(2)}/${nsym}`;

/* Tail levels ("1 loop in N exceeds x dB") come only from the measured
 * table, never from a fit: an extreme-value (Gumbel) fit to the mean and
 * std overstates the 1-in-10,000 level by a median of 1 dB (TODO item 12). */
async function loadTails() {
  try {
    const r = await fetch(RAW + R.TAIL_TABLE);
    if (!r.ok) throw new Error(r.status);
    state.tails = R.parseTails(await r.text());
  } catch (e) {
    state.tails = () => null;
  }
  refresh();
}

function reference(p) {
  if (!state.targets || p.osf !== 4) return null;
  return state.targets.get(key(p.order, p.alpha, p.nsym)) || null;
}

function refresh() {
  const p = readParams(), errs = paramErrors(p);
  const note = $('paramNote');
  note.textContent = errs.length ? errs.join('. ') + '.' :
    (p.osf < 4 ? 'PAPR is measured on the stored samples. Below 4 samples per symbol they miss peaks between samples, so the file\'s analog PAPR can be several tenths of a dB higher.' : '');
  note.classList.toggle('field-error', errs.length > 0);
  $('goBtn').disabled = errs.length > 0;

  // A rarity target follows the configuration: the same rarity, this
  // configuration's level; dropped where no level is measured.
  if (state.oneIn) {
    const lv = tailLevel(p, state.oneIn);
    if (lv) $('target').value = lv.value.toFixed(4);
    else if (state.tails) state.oneIn = null;
  }

  const ref = reference(p), block = $('refBlock');
  if (!ref) {
    block.hidden = false;
    block.innerHTML = state.targets === null ? '<p class="analysis-busy">Loading the library\'s reference distribution&hellip;</p>' :
      '<p class="analysis-note">No reference distribution for this configuration. The library\'s are at 4 samples per symbol, ' +
      '&alpha; 0.05 to 0.45 in steps of 0.10, and 100, 1k, 10k, 100k or 1M symbols. The search still works; it reports as it goes.</p>';
  } else {
    const refMax = state.targets.get(key(p.order, p.alpha, 1e6));
    const btn = (label, v) => `<button class="chip chip-button" type="button" data-target="${v.toFixed(2)}">${label} ${v.toFixed(2)} dB</button>`;
    block.hidden = false;
    block.innerHTML =
      `<h3>Random loops of ${p.nsym.toLocaleString()} symbols</h3>` +
      `<dl class="analysis-grid"><div><dt>Mean PAPR</dt><dd>${ref.mean.toFixed(2)} dB</dd></div>` +
      `<div><dt>Std</dt><dd>${ref.std.toFixed(2)} dB</dd></div><div><dt>Loops measured</dt><dd>${ref.trials.toLocaleString()}</dd></div></dl>` +
      `<div class="chip-row">${btn('Library papr=avg', ref.mean)}${refMax ? btn('Library papr=max', refMax.mean) : ''}</div>` +
      tailsHtml(p);
    block.querySelectorAll('[data-target]').forEach(b => b.addEventListener('click', () => {
      $('target').value = b.dataset.target; state.oneIn = null; updateEstimate();
    }));
    block.querySelectorAll('[data-one-in]').forEach(b => b.addEventListener('click', () => {
      state.oneIn = Number(b.dataset.oneIn);
      $('target').value = tailLevel(p, state.oneIn).value.toFixed(4);
      if (!(Number($('tol').value) > 0)) $('tol').value = '0.02';
      updateEstimate();
    }));
  }
  scheduleTiming(p, errs.length === 0);
  updateEstimate();
}

/* Stress targets by rarity: the measured levels for this configuration,
 * as buttons, or why there are none. */
function tailsHtml(p) {
  if (state.tails === null) return '<p class="analysis-busy">Loading the measured tail levels&hellip;</p>';
  const levels = R.TAIL_ONE_IN.map(n => [n, tailLevel(p, n)]);
  const have = levels.filter(([, lv]) => lv);
  let h = '<h3>Stress targets by rarity</h3>';
  if (!have.length) {
    return h + '<p class="analysis-note">No tail level is measured for this configuration. The table covers the ' +
      "library's orders and roll-offs (0.05 to 0.45 in steps of 0.1) at 100 to 1M symbols and 4 samples per symbol, " +
      `and states a level only where at least ${R.TAIL_MIN_EXCEED} loops of its pool exceed it. Set a dB target instead.</p>`;
  }
  h += '<div class="chip-row">' + have.map(([n, lv]) =>
    `<button class="chip chip-button" type="button" data-one-in="${n}" ` +
    `title="95% interval ${lv.lo.toFixed(3)} to ${lv.hi.toFixed(3)} dB, from ${lv.draws.toLocaleString('en-US')} random loops">` +
    `${oneInText(n)} ${lv.value.toFixed(2)} dB</button>`).join('') + '</div>';
  const missing = levels.filter(([, lv]) => !lv).map(([n]) => oneInText(n));
  h += '<p class="analysis-note">The PAPR exceeded by that fraction of random loops of this configuration, measured on ' +
    `${have[0][1].draws.toLocaleString('en-US')} loops (Code/SC/sc_papr_tails.csv), not fitted.` +
    (missing.length ? ` ${missing.join(' and ')}: too few loops of the pool exceed it to state it to the tolerance.` : '') + '</p>';
  return h;
}

/* Where a dB value sits among the measured levels. */
function rarityOf(p, v) {
  const lv = R.TAIL_ONE_IN.map(n => [n, tailLevel(p, n)]).filter(([, l]) => l);
  if (!lv.length) return '';
  const above = lv.filter(([, l]) => v >= l.value);
  if (!above.length) return `below the 1-in-${lv[0][0].toLocaleString('en-US')} level (${lv[0][1].value.toFixed(2)} dB)`;
  const [n, l] = above[above.length - 1];
  const next = lv[above.length];
  return `above the 1-in-${n.toLocaleString('en-US')} level (${l.value.toFixed(2)} dB)` +
    (next ? `, below 1 in ${next[0].toLocaleString('en-US')} (${next[1].value.toFixed(2)} dB)` : '');
}

function updateEstimate() {
  const p = readParams(), t = readTarget(), ref = reference(p), el = $('estimate');
  document.querySelectorAll('#refBlock [data-one-in]').forEach(b => b.setAttribute('aria-pressed',
    String(t.kind === 'percentile' && Number(b.dataset.oneIn) === t.oneIn)));
  const parts = [];
  if (state.msPerDraw !== null) parts.push(`One draw takes about ${fmtTime(state.msPerDraw)} in this browser`);
  else if (p.nsym > 200000) parts.push('One draw of this length takes seconds');
  if (t.kind === 'percentile' && t.tolDb > 0) {
    const lv = tailLevel(p, t.oneIn);
    // Draws per loop within ±0.02 dB of the level, counted in the pool;
    // the window's width scales it for other tolerances.
    const draws = lv.drawsPerHit * 0.02 / t.tolDb;
    parts.push(`Target: the level exceeded by ${oneInText(t.oneIn)}, ${lv.value.toFixed(4)} dB ` +
      `(95% interval ${lv.lo.toFixed(3)} to ${lv.hi.toFixed(3)} dB). Expect about ${Math.round(draws).toLocaleString('en-US')} draws` +
      (state.msPerDraw !== null ? ` (${fmtTime(draws * state.msPerDraw)})` : '') +
      ' on average; 1 search in 20 takes over three times that');
    if (Number($('maxDraws').value) < 3 * draws) parts.push('raise the draw limit, or the search may give up first');
  } else if (t.value > 0) {
    const r = rarityOf(p, t.value);
    if (r) parts.push(`${t.value} dB is ${r}`);
    else if (ref && t.value > ref.mean + 3 * ref.std)
      parts.push(`${t.value} dB is ${((t.value - ref.mean) / ref.std).toFixed(1)} std above the mean, so expect a long search`);
  }
  el.textContent = parts.length ? parts.join('. ') + '.' : '';
}

let timingWorker = null, timingKey = '', timingTimer = null;
function scheduleTiming(p, ok) {
  const k = JSON.stringify(p);
  if (!ok || k === timingKey) return;
  timingKey = k; state.msPerDraw = null;
  clearTimeout(timingTimer);
  if (p.nsym > 200000) {
    state.msPerDraw = null;
    return;
  }
  timingTimer = setTimeout(() => {
    if (timingWorker) timingWorker.terminate();
    timingWorker = new Worker('generate-worker.js');
    timingWorker.onmessage = (ev) => {
      if (ev.data.type === 'timed' && k === timingKey) { state.msPerDraw = ev.data.msPerDraw; updateEstimate(); }
      timingWorker.terminate(); timingWorker = null;
    };
    timingWorker.postMessage({ type: 'time', params: p });
  }, 400);
}

/* ------------------------------------------------------------------ */
/* Running the worker                                                   */

function startWorker(msg, title) {
  stopWorker();
  $('result').hidden = true;
  const prog = $('progress');
  prog.hidden = false;
  prog.innerHTML = `<p class="analysis-busy">${title}&hellip;</p>`;
  $('stopBtn').hidden = false;
  $('goBtn').disabled = true; $('regenBtn').disabled = true;
  const w = new Worker('generate-worker.js');
  state.worker = w;
  w.onmessage = (ev) => {
    const m = ev.data;
    if (m.type === 'progress') {
      const rate = m.draws / (m.ms / 1000);
      prog.innerHTML = `<h3>${title}</h3><dl class="analysis-grid">` +
        `<div><dt>Draws</dt><dd>${m.draws.toLocaleString()}</dd></div>` +
        `<div><dt>Elapsed</dt><dd>${fmtTime(m.ms)}</dd></div>` +
        `<div><dt>Rate</dt><dd>${rate >= 10 ? Math.round(rate).toLocaleString() : rate.toFixed(2)} /s</dd></div>` +
        `<div><dt>Last PAPR</dt><dd>${m.last.toFixed(2)} dB</dd></div></dl>`;
    } else if (m.type === 'done') {
      finishWorker();
      prog.hidden = true;
      showResult(m, msg);
    } else if (m.type === 'error') {
      finishWorker();
      prog.innerHTML = `<div class="validation-block validation-error"><h3>Stopped</h3><p>${escapeHtml(m.message)}</p></div>`;
    }
  };
  w.onerror = (e) => {
    finishWorker();
    prog.innerHTML = `<div class="validation-block validation-error"><h3>The generator failed</h3><p>${escapeHtml(e.message || 'unknown error')}</p></div>`;
  };
  w.postMessage(msg);
}
function finishWorker() {
  if (state.worker) state.worker.terminate();
  state.worker = null;
  $('stopBtn').hidden = true;
  $('regenBtn').disabled = false;
  refresh();
}
function stopWorker() {
  if (!state.worker) return;
  finishWorker();
  $('progress').innerHTML = '<p class="analysis-note">Stopped.</p>';
}

/* ------------------------------------------------------------------ */
/* Result                                                               */

function showResult(m, req) {
  const rec = m.record;
  if (!rec) {
    $('resultTitle').textContent = 'Not regenerated';
    $('resultBlurb').textContent = '';
    $('result').hidden = false;
    $('resultGrid').innerHTML = '';
    $('resultChecks').innerHTML = checksBlock(false, m.errors);
    setResultButtons(false);
    return;
  }
  if (req.type === 'verify' && req.record && req.record.verified && m.ok) rec.verified = req.record.verified;
  state.result = { record: rec, bytes: m.bytes };
  const id = rec.identity, p = id.params, me = rec.measured;
  $('resultTitle').textContent = rec.id;
  $('resultBlurb').textContent = req.type === 'verify'
    ? `Regenerated from the recipe alone: ${p.order}-QAM, roll-off ${p.alpha}, ${p.nsym.toLocaleString()} symbols, ${p.osf} samples per symbol.` +
      (rec.verified ? ` Registered ${rec.verified.date}.` : ' Not in the registry.')
    : `${p.order}-QAM, exact RRC loop, roll-off ${p.alpha}, ${p.nsym.toLocaleString()} symbols, ${p.osf} samples per symbol.`;
  const rows = [
    ['PAPR', `${me.paprDb.toFixed(3)} dB`],
    ['Target', !rec.target ? 'none' : rec.target.kind === 'percentile'
      ? `${oneInText(rec.target.oneIn)} exceeds ${rec.target.value} dB; ± ${rec.target.tolDb} dB`
      : `${rec.target.value} ± ${rec.target.tolDb} dB`],
    ['Samples', me.samples.toLocaleString()],
    ['Seed / column', `${id.rng.seed} / ${id.rng.column}`],
    ['Out-of-band', `${me.oobDbc} dBc`],
    ['Matched-filter EVM', `${me.evmDb} dB`],
  ];
  const peak = m.bytes ? peakSample(m.bytes) : -1;
  if (peak >= 0) rows.push(['Peak', `sample ${peak.toLocaleString()} (symbol ${Math.floor(peak / p.osf).toLocaleString()}), counting from 0`]);
  if (m.draws) rows.push(['Draws', `${m.draws.toLocaleString()} in ${fmtTime(m.ms)}`]);
  rows.push(['SHA-256', `<code title="${id.sha256}">${id.sha256.slice(0, 16)}&hellip;</code>`]);
  $('resultGrid').innerHTML = rows.map(([k, v]) => `<div><dt>${k}</dt><dd>${v}</dd></div>`).join('');
  $('resultChecks').innerHTML = checksBlock(m.ok, m.errors, req.type === 'verify');
  $('playbackNote').innerHTML =
    `<strong>Playing the file.</strong> float32 little-endian, interleaved I,Q, peak-normalized to 1.0; ` +
    `${me.samples.toLocaleString()} samples form one seamless loop. Play it at any sample rate f<sub>s</sub>: the symbol rate is ` +
    `f<sub>s</sub>/${p.osf} and the occupied bandwidth (1+&alpha;)&middot;f<sub>s</sub>/${p.osf}. ` +
    `<strong>Citing it.</strong> The ID follows from the recipe, so anyone regenerating it gets the same ID; ` +
    `it becomes permanent when the recipe is registered.`;
  const rare = isRarePeak(rec);
  $('measureNote').hidden = !rare;
  $('measureNote').innerHTML = rare ? measuringNote(peak, p.osf) : '';
  const pub = { id: rec.id, identity: rec.identity, target: rec.target, measured: rec.measured, generator: rec.generator };
  if (rec.verified) pub.verified = rec.verified;
  $('recipeJson').textContent = JSON.stringify(pub, null, 2);
  $('result').hidden = false;
  setResultButtons(m.ok);
}

/* Index of the sample with the largest magnitude (the one at 1.0). */
function peakSample(bytes) {
  const dv = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  let best = -1, at = -1;
  for (let i = 0, n = bytes.byteLength >> 3; i < n; i++) {
    const re = dv.getFloat32(8 * i, true), im = dv.getFloat32(8 * i + 4, true);
    const m2 = re * re + im * im;
    if (m2 > best) { best = m2; at = i; }
  }
  return at;
}

/* A rarity target, or a PAPR at or above the measured 1-in-100 level. */
function isRarePeak(rec) {
  if (rec.target && rec.target.kind === 'percentile') return true;
  const lv = tailLevel(rec.identity.params, R.TAIL_ONE_IN[0]);
  return Boolean(lv) && rec.measured.paprDb >= lv.value - (rec.target ? rec.target.tolDb : 0);
}

function measuringNote(peak, osf) {
  const where = peak >= 0 ? `sample ${peak.toLocaleString()} (symbol ${Math.floor(peak / osf).toLocaleString()})` : 'its largest sample';
  return `<strong>Measuring it.</strong> This is a rare-peak loop: it differs from a typical loop only near its peak, at ${where}. ` +
    'EVM or ACLR averaged over the whole loop dilutes the error there among all the other symbols. ' +
    'Align the captured output with the file, then report, beside the whole-loop figures: the EVM of the few symbols either side of the peak, ' +
    'the gain compression at the peak itself, and the error of the symbols just after it compared with symbols far from it, which shows memory effects. ' +
    'The loop is meant for a PA, or a PA with DPD, measured without crest-factor reduction. ' +
    `<a href="https://github.com/${REPO.owner}/${REPO.name}#generate-a-signal">More in the README</a>.`;
}

function checksBlock(ok, errors, isVerify) {
  if (ok) return `<div class="validation-block validation-ok"><h3>${isVerify ? 'Matches its recorded SHA-256' : 'Passes the signal checks'}</h3>` +
    '<p>Peak 1.0, out-of-band power below −100 dBc, matched-filter EVM below −100 dB' +
    (isVerify ? ', and the regenerated bytes hash to the recorded SHA-256.' : '.') + '</p></div>';
  return '<div class="validation-block validation-error"><h3>Did not verify</h3><ul>' +
    (errors || []).map(e => `<li>${escapeHtml(e)}</li>`).join('') + '</ul></div>';
}

function setResultButtons(on) {
  ['dlBin', 'dlJson', 'copyJson', 'register', 'copyLink'].forEach(id => { $(id).disabled = !on; });
}

function fileBase(rec) {
  const p = rec.identity.params;
  return `sc_${p.order}qam_rrc_alpha=${p.alpha}_sym=${p.nsym}_osf=${p.osf}_${rec.id}`;
}
function download(name, data, type) {
  const url = URL.createObjectURL(new Blob([data], { type: type }));
  const a = document.createElement('a');
  a.href = url; a.download = name;
  document.body.appendChild(a); a.click(); a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 10000);
}

function registerUrl(rec) {
  const u = new URL(`https://github.com/${REPO.owner}/${REPO.name}/issues/new`);
  u.searchParams.set('template', 'register-recipe.yml');
  u.searchParams.set('title', `[recipe] ${rec.id}`);
  u.searchParams.set('record', JSON.stringify({ id: rec.id, identity: rec.identity, target: rec.target,
    measured: rec.measured, generator: rec.generator }, null, 2));
  return u.toString();
}
function recipeLink(rec) {
  const json = JSON.stringify({ id: rec.id, identity: rec.identity, target: rec.target });
  const b64 = btoa(json).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  return `${location.origin}${location.pathname}?recipe=${b64}`;
}
function decodeRecipeParam(s) {
  const b64 = s.replace(/-/g, '+').replace(/_/g, '/');
  return JSON.parse(atob(b64 + '==='.slice((b64.length + 3) % 4)));
}

/* ------------------------------------------------------------------ */
/* Regenerate                                                           */

/* WiFi and NR recipes come from the request workflows and are regenerated
 * with MATLAB (papr_wifi_regenerate.m, papr_5g_regenerate.m), not here. */
const MATLAB_ID_RE = /^pasig-(wifi|nr)-[0-9a-f]{12}$/;
function matlabRecipe(id, family) {
  const dir = family === 'nr' ? 'nr' : 'wifi';
  const regen = family === 'nr' ? 'Code/5G/papr_5g_regenerate.m' : 'Code/WiFi/papr_wifi_regenerate.m';
  const url = `https://github.com/${REPO.owner}/${REPO.name}/blob/main/registry/${dir}/${encodeURIComponent(id)}.json`;
  $('progress').hidden = false;
  $('progress').innerHTML = `<div class="validation-block"><h3>A ${family === 'nr' ? '5G NR' : 'WiFi'} recipe</h3>` +
    `<p>${escapeHtml(id)} was made by the library's MATLAB generator, which does not run in a browser. ` +
    `Its <a href="${url}" target="_blank" rel="noreferrer">registry record</a> links the run that made the file; ` +
    `regenerate it with <code>${regen}</code> at the record's commit and MATLAB release.</p></div>`;
}

async function regenerate(text) {
  text = text.trim();
  let record;
  const m = MATLAB_ID_RE.exec(text);
  if (m) { matlabRecipe(text, m[1]); return; }
  if (R.ID_RE.test(text)) {
    $('progress').hidden = false;
    $('progress').innerHTML = '<p class="analysis-busy">Looking up the registry&hellip;</p>';
    try {
      const r = await fetch(`${RAW}registry/sc/${text}.json`);
      if (r.status === 404) throw new Error(`${text} is not in the registry (yet). If it was registered recently, its pull request may not be merged.`);
      if (!r.ok) throw new Error(`the registry answered ${r.status}`);
      record = await r.json();
    } catch (e) {
      $('progress').innerHTML = `<div class="validation-block validation-error"><h3>Not found</h3><p>${escapeHtml(e.message)}</p></div>`;
      return;
    }
  } else {
    try { record = JSON.parse(text); } catch (e) {
      $('progress').hidden = false;
      $('progress').innerHTML = '<div class="validation-block validation-error"><h3>Not an ID or a recipe</h3>' +
        '<p>Enter an ID like pasig-sc-a73e18dbb31b, or paste a recipe record (JSON).</p></div>';
      return;
    }
  }
  const fam = record && record.identity && record.identity.family;
  if ((fam === 'wifi' || fam === 'nr') && MATLAB_ID_RE.test(String(record.id))) { matlabRecipe(record.id, fam); return; }
  startWorker({ type: 'verify', record: record }, 'Regenerating');
}

/* ------------------------------------------------------------------ */
/* Helpers and wiring                                                   */

function fmtTime(ms) {
  if (ms < 1000) return `${Math.round(ms)} ms`;
  const s = ms / 1000;
  if (s < 90) return `${s.toFixed(s < 10 ? 1 : 0)} s`;
  if (s < 5400) return `${Math.round(s / 60)} min`;
  if (s < 172800) return `${(s / 3600).toFixed(1)} h`;
  return `${Math.round(s / 86400)} days`;
}
function escapeHtml(s) {
  return String(s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}
async function copy(text, btn) {
  try {
    await navigator.clipboard.writeText(text);
    const t = btn.textContent; btn.textContent = 'Copied'; setTimeout(() => { btn.textContent = t; }, 1500);
  } catch (e) { window.prompt('Copy this:', text); }
}

function init() {
  $('seed0').value = randomSeed();
  ['order', 'alpha', 'nsym', 'osf'].forEach(id => $(id).addEventListener('input', refresh));
  $('target').addEventListener('input', () => { state.oneIn = null; updateEstimate(); });
  ['tol', 'maxDraws'].forEach(id => $(id).addEventListener('input', updateEstimate));
  $('seed0').addEventListener('input', refresh);
  $('randSeed').addEventListener('click', () => { $('seed0').value = randomSeed(); refresh(); });
  $('libSeed').addEventListener('click', () => {
    const p = readParams();
    $('seed0').value = SC.configSeed(p.order, p.alpha, p.nsym, 1); refresh();
  });
  $('genForm').addEventListener('submit', (ev) => {
    ev.preventDefault();
    const p = readParams(), t = readTarget();
    const errs = paramErrors(p);
    if (!(t.value > 0 && t.value < 30)) errs.push('the target must be between 0 and 30 dB');
    if (!(t.tolDb > 0 && t.tolDb <= 1)) errs.push('the tolerance must be in (0, 1] dB');
    const maxDraws = Math.floor(Number($('maxDraws').value));
    if (!(maxDraws >= 1)) errs.push('the draw limit must be at least 1');
    if (errs.length) { $('paramNote').textContent = errs.join('. ') + '.'; $('paramNote').classList.add('field-error'); return; }
    startWorker({ type: 'search', params: p, target: t, seed0: Number($('seed0').value), maxDraws: maxDraws }, 'Searching');
  });
  $('stopBtn').addEventListener('click', stopWorker);
  $('dlBin').addEventListener('click', () => download(fileBase(state.result.record) + '.bin', state.result.bytes, 'application/octet-stream'));
  $('dlJson').addEventListener('click', () => download(fileBase(state.result.record) + '.json', $('recipeJson').textContent + '\n', 'application/json'));
  $('copyJson').addEventListener('click', (ev) => copy($('recipeJson').textContent, ev.target));
  $('register').addEventListener('click', () => window.open(registerUrl(state.result.record), '_blank', 'noopener'));
  $('copyLink').addEventListener('click', (ev) => copy(recipeLink(state.result.record), ev.target));
  $('regenForm').addEventListener('submit', (ev) => { ev.preventDefault(); regenerate($('regenInput').value); });

  const q = new URLSearchParams(location.search);
  if (q.get('id')) { $('regenInput').value = q.get('id'); regenerate(q.get('id')); }
  else if (q.get('recipe')) {
    try {
      const rec = decodeRecipeParam(q.get('recipe'));
      $('regenInput').value = JSON.stringify(rec);
      startWorker({ type: 'verify', record: rec }, 'Regenerating');
    } catch (e) { /* malformed link: leave the page as is */ }
  }
  refresh();
  loadTargets();
  loadTails();
}

init();
