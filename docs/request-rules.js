/*
 * request-rules.js: what may be requested through the WiFi and 5G NR
 * request paths (TODO item 14), shared by the Generate page and the
 * workflows' parsers (scripts/wifi_request.js, scripts/nr_request.js), so
 * the page offers exactly what the workflow will accept.
 *
 *   WIFI, NR   the issue form (template, field labels -> field ids, the
 *              dropdown choices), the library's target table, and the
 *              lookup of a configuration's measured data-field PAPR
 *   TOL, SIZES, MAX_SIGMA, MAX_ATTEMPTS
 *              limits on the tolerance, file size, a dB target's distance
 *              from the mean, and the search's attempts
 *   WIFI.tails, WIFI.poolRange
 *              the measured pools' table (Code/WiFi/pa_wifi_tails.m) and
 *              the dB range a configuration and file size may request
 *   targetCheck(text, lib, tol, maxSigma, range)
 *              the PAPR target field: "mean", or a dB value inside range
 *              when the configuration has a measured pool, else within
 *              MAX_SIGMA standard deviations of lib.mean
 *   issueUrl(form, values)
 *              a link to the prefilled issue form (field id -> value)
 *
 * The field ids are the issue forms' (.github/ISSUE_TEMPLATE/request-*.yml)
 * and the parsers' field names. Works in the browser (window.PASigRequest)
 * and in Node (require).
 */
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.PASigRequest = factory();
})(typeof self !== 'undefined' ? self : this, function () {
  'use strict';

  const REPO = 'noyades/PA-standard-sig';
  const MAX_ATTEMPTS = 3000;
  const MAX_SIGMA = 2.5;                 // a dB target within this many std of the mean
  const TOL = { def: 0.05, min: 0.02, max: 0.2 };
  const SIZES = [4, 8];

  const WIFI = {
    template: 'request-wifi.yml',
    titlePrefix: '[wifi-request] ',
    targets: 'Code/WiFi/papr_targets.csv',
    /* Issue form labels -> field ids. */
    LABELS: {
      'Standard': 'std', 'Bandwidth (MHz)': 'bw', 'MCS': 'mcs', 'File size (MB)': 'mb',
      'PAPR target': 'target', 'Tolerance (dB)': 'tol',
    },
    /* The Standard field's choices, and the short forms it also accepts. */
    PHYS: {
      'WiFi 4 (802.11n, HT)': { phy: 'ht', gen: 4, aliases: ['WiFi 4', 'HT', '802.11n', '11n'] },
      'WiFi 5 (802.11ac, VHT)': { phy: 'vht', gen: 5, aliases: ['WiFi 5', 'VHT', '802.11ac', '11ac'] },
      'WiFi 6 (802.11ax, HE)': { phy: 'he', gen: 6, aliases: ['WiFi 6', 'HE', '802.11ax', '11ax'] },
      'WiFi 7 (802.11be, EHT)': { phy: 'eht', gen: 7, aliases: ['WiFi 7', 'EHT', '802.11be', '11be'] },
    },
    /* The library's measured target for { phy, bandwidthMHz, mcs } (data-field
     * PAPR, as papr_target reads it), or null. */
    libraryTarget(rows, c) {
      const r = rows.find(x => x.standard === c.phy && Number(x.mcs) === c.mcs && Number(x.bw) === c.bandwidthMHz &&
        x.mode === 'data');
      return r ? { mean: Number(r.mean_db), std: Number(r.std_db), n: Number(r.trials) } : null;
    },
    /* Pools of candidates measured the way the request search measures
     * them, per configuration and file size (TODO item 12). */
    tails: 'Code/WiFi/wifi_papr_tails.csv',
    /* The dB range a request for { phy, bandwidthMHz, mcs } at mb MB may
     * ask for: from the level 1 pool draw in 50 falls below to the level
     * 1 in 50 rises above, rounded inward to 0.01 dB so that the range
     * shown is the range accepted. Null when there is no pool for it. The
     * table's mean +/- k std does not serve: the distributions are
     * right-skewed, and for wide channels the table's mean is not the
     * request path's. */
    poolRange(tailRows, c, mb) {
      const r = (tailRows || []).find(x => x.standard === c.phy && Number(x.bw) === c.bandwidthMHz &&
        Number(x.mcs) === c.mcs && Number(x.mb) === mb);
      return r ? { lo: Math.ceil(Number(r.p2_db) * 100 - 1e-6) / 100, hi: Math.floor(Number(r.p98_db) * 100 + 1e-6) / 100,
        n: Number(r.draws), mean: Number(r.mean_db) } : null;
    },
  };

  const NR = {
    template: 'request-nr.yml',
    titlePrefix: '[nr-request] ',
    targets: 'Code/5G/papr_5g_targets.csv',
    LABELS: {
      'Link and waveform': 'link', 'Bandwidth (MHz)': 'bw', 'Subcarrier spacing (kHz)': 'scs',
      'MCS (64QAM table)': 'mcs', 'File size (MB)': 'mb', 'PAPR target': 'target', 'Tolerance (dB)': 'tol',
    },
    /* The Link and waveform field's choices, and the short forms it also accepts. */
    LINKS: {
      'Downlink, CP-OFDM': { direction: 'dl', waveform: 'cp-ofdm', aliases: ['DL CP-OFDM', 'DL', 'Downlink'] },
      'Uplink, CP-OFDM': { direction: 'ul', waveform: 'cp-ofdm', aliases: ['UL CP-OFDM'] },
      'Uplink, DFT-s-OFDM': { direction: 'ul', waveform: 'dft-s-ofdm', aliases: ['UL DFT-s-OFDM', 'DFT-s-OFDM'] },
    },
    /* The library's measured target for { direction, waveform, bandwidthMHz,
     * scsKHz, mcs } (data-field PAPR, as papr_5g_target reads it), or null. */
    libraryTarget(rows, c) {
      const r = rows.find(x => x.direction === c.direction && x.waveform === c.waveform && x.mcs_table === '64QAM' &&
        Number(x.mcs) === c.mcs && Number(x.bw) === c.bandwidthMHz && Number(x.scs) === c.scsKHz && x.mode === 'data');
      return r ? { mean: Number(r.mean_db), std: Number(r.std_db), n: Number(r.trials) } : null;
    },
  };

  /* The choice a text field names: one of the keys of choices, matched
   * with case, spaces and punctuation ignored, or by one of its aliases;
   * null if none. Only a key of choices is ever returned. */
  const norm = (s) => String(s || '').toLowerCase().replace(/[^a-z0-9.]+/g, '');
  function choice(choices, text) {
    const t = norm(text);
    if (!t) return null;
    for (const [k, v] of Object.entries(choices))
      if (norm(k) === t || (v.aliases || []).some(a => norm(a) === t)) return k;
    return null;
  }

  /* A CSV with a header row and no quoted fields, as the target tables. */
  function csvRows(text) {
    const lines = String(text).trim().split(/\r?\n/), h = lines[0].split(',');
    return lines.slice(1).map(l => { const v = l.split(','), o = {}; h.forEach((k, i) => { o[k] = v[i]; }); return o; });
  }

  /* The PAPR target field: "mean" (or empty), or a dB value inside range
   * ({ lo, hi, n }, a measured pool's, see WIFI.poolRange) when given,
   * else within MAX_SIGMA standard deviations of the library's mean.
   * Returns { target, error }; error is null when the field is good. */
  function targetCheck(s, lib, tol, maxSigma, range) {
    const k = maxSigma === undefined || maxSigma === null ? MAX_SIGMA : maxSigma;
    const t = (s || 'mean').trim().toLowerCase().replace(/\s*db$/, '');
    if (t === 'mean' || t === 'avg' || t === '') return { target: { kind: 'mean', tolDb: tol }, error: null };
    if (/^\d{1,2}(\.\d{1,4})?$/.test(t)) {
      const v = Number(t);
      if (range) {
        const error = v < range.lo || v > range.hi ?
          `PAPR target ${v} dB is outside ${range.lo.toFixed(2)} to ${range.hi.toFixed(2)} dB, the levels 1 candidate ` +
          `in 50 falls below and above for this configuration and file size (measured on ${range.n} candidates); ` +
          'the search cannot reliably reach a rarer level.' : null;
        return { target: { kind: 'db', value: v, tolDb: tol }, error: error };
      }
      const error = Math.abs(v - lib.mean) > k * lib.std ?
        `PAPR target ${v} dB is more than ${k} standard deviations from this configuration's mean ` +
        `(${lib.mean.toFixed(3)} ± ${lib.std.toFixed(3)} dB); request ${(lib.mean - k * lib.std).toFixed(2)} to ` +
        `${(lib.mean + k * lib.std).toFixed(2)} dB. Rarer levels need a measured pool (TODO item 12).` : null;
      return { target: { kind: 'db', value: v, tolDb: tol }, error: error };
    }
    return { target: null, error: 'PAPR target must be "mean" or a number in dB, such as 11.9' };
  }

  /* A link to the issue form with its fields filled in. GitHub fills an
   * issue form's text fields from query parameters named by field id, but
   * not its dropdowns, so every field the link fills is a text input. The
   * Public record box is left for the requester to tick. */
  function issueUrl(form, values, title) {
    const q = new URLSearchParams();
    q.set('template', form.template);
    if (title) q.set('title', form.titlePrefix + title);
    for (const [k, v] of Object.entries(values)) if (v !== undefined && v !== '') q.set(k, String(v));
    return `https://github.com/${REPO}/issues/new?${q.toString()}`;
  }

  return { REPO, MAX_ATTEMPTS, MAX_SIGMA, TOL, SIZES, WIFI, NR, choice, csvRows, targetCheck, issueUrl };
});
