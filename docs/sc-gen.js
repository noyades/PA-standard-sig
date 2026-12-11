/*
 * sc-gen.js: single-carrier QAM loops, generated in the browser.
 *
 * A JavaScript port of Code/SC/pa_sc_loop.m. Given (order, roll-off,
 * symbols, oversampling, seed, column) it writes the same waveform the
 * MATLAB generator writes: random bits from MT19937, Gray-coded square QAM
 * at unit average power, placed on an N*osf grid and shaped by the exact
 * root-raised-cosine spectrum of the loop, so the file is one period of a
 * seamless, exactly band-limited loop. Peak-normalized to 1.0, float32
 * interleaved I,Q, little-endian.
 *
 * Determinism. ECMAScript lets Math.sin, Math.cos, Math.exp, Math.log and
 * friends differ between engines; +, -, *, / and Math.sqrt are exactly
 * rounded everywhere. Everything on the signal path here uses only the
 * exact operations: the RNG is integer arithmetic, sine and cosine are
 * fixed polynomials on a reduced argument, the FFT has a fixed operation
 * order, and the PAPR logarithm is a fixed series. So every engine writes
 * the same bytes for the same recipe, which is what lets a recipe and its
 * hash stand in for the file (TODO item 14).
 *
 * Agreement with MATLAB is to float64 rounding, not to the bit: MATLAB's
 * FFT (FFTW) and cos round differently. After peak normalization and the
 * cast to float32, scripts/test_sc_gen.js found (2026-12-11) 212 of the 250
 * published files byte-identical and the rest within one float32 ulp at
 * full scale (2^-24) in at most 1 sample in 800,000; replaying the MATLAB
 * search from the config seed landed on the published seed and column for
 * all 250. The JavaScript output, not MATLAB's, is the reference for a
 * registered recipe's hash.
 */
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory();
  else root.PASigSC = factory();
})(typeof self !== 'undefined' ? self : this, function () {
  'use strict';

  const VERSION = '1.0.0';

  /* ------------------------------------------------------------------ */
  /* MT19937 (Matsumoto & Nishimura, mt19937ar.c), MATLAB 'mt19937ar'.  */

  function MT19937(seed) {
    const mt = new Uint32Array(624);
    mt[0] = seed >>> 0;
    for (let i = 1; i < 624; i++) {
      const x = mt[i - 1] ^ (mt[i - 1] >>> 30);
      mt[i] = (Math.imul(1812433253, x) + i) >>> 0;
    }
    this.mt = mt;
    this.mti = 624;
  }
  MT19937.prototype.nextU32 = function () {
    const mt = this.mt;
    if (this.mti >= 624) {
      for (let k = 0; k < 624; k++) {
        const y = (mt[k] & 0x80000000) | (mt[(k + 1) % 624] & 0x7fffffff);
        mt[k] = mt[(k + 397) % 624] ^ (y >>> 1) ^ ((y & 1) ? 0x9908b0df : 0);
      }
      this.mti = 0;
    }
    let y = mt[this.mti++];
    y ^= y >>> 11;
    y ^= (y << 7) & 0x9d2c5680;
    y ^= (y << 15) & 0xefc60000;
    y ^= y >>> 18;
    return y >>> 0;
  };
  /* genrand_res53: a double in (0,1) with 53-bit resolution. */
  MT19937.prototype.rand = function () {
    const a = this.nextU32() >>> 5, b = this.nextU32() >>> 6;
    return (a * 67108864 + b) / 9007199254740992;
  };

  /* Bits as MATLAB's randi(s, [0 1], n, cols) returns them, column-major.
   * Returns nBits bits starting after `skip` bits of the stream. */
  function randBits(seed, nBits, skip) {
    const g = new MT19937(seed);
    for (let i = 0; i < (skip || 0); i++) g.rand();
    const out = new Uint8Array(nBits);
    for (let i = 0; i < nBits; i++) out[i] = randiBit(g.rand());
    return out;
  }
  /* randi([0 1]) from one uniform draw; pinned against MATLAB by test. */
  function randiBit(u) { return u < 0.5 ? 0 : 1; }

  /* ------------------------------------------------------------------ */
  /* Gray-coded square QAM, MATLAB qammod(..., 'InputType','bit',       */
  /* 'UnitAveragePower', true). Bits are MSB first per symbol.          */

  function qamTable(M) {
    const k = Math.round(Math.log2(M));
    if ((1 << k) !== M || k % 2 !== 0) throw new Error('square QAM only: M = 4^n');
    const s = 1 << (k / 2);
    const scale = Math.sqrt(2 * (M - 1) / 3);
    const re = new Float64Array(M), im = new Float64Array(M);
    for (let v = 0; v < M; v++) {
      const iIdx = gray2bin(v >>> (k / 2)), qIdx = gray2bin(v & (s - 1));
      re[v] = (2 * iIdx - (s - 1)) / scale;
      im[v] = ((s - 1) - 2 * qIdx) / scale;
    }
    return { re: re, im: im, k: k };
  }
  function gray2bin(g) {
    let b = g;
    for (let sh = g >>> 1; sh; sh >>>= 1) b ^= sh;
    return b;
  }

  /* ------------------------------------------------------------------ */
  /* Deterministic trigonometry: polynomials on [0, pi/4].              */

  const HALF_PI = Math.PI / 2;
  const SIN_C = [], COS_C = [];
  (function () {
    // Taylor coefficients, Horner in x^2: sin to x^19, cos to x^20.
    let f = 1;
    for (let n = 1; n <= 20; n++) {
      f *= n;
      if (n % 2 === 1) SIN_C.push(((n - 1) / 2) % 2 ? -1 / f : 1 / f);
      else COS_C.push((n / 2) % 2 ? -1 / f : 1 / f);
    }
  })();
  function sinK(x) {          // |x| <= pi/4
    const x2 = x * x;
    let p = SIN_C[SIN_C.length - 1];
    for (let i = SIN_C.length - 2; i >= 0; i--) p = p * x2 + SIN_C[i];
    return x * p;
  }
  function cosK(x) {          // |x| <= pi/4
    const x2 = x * x;
    let p = COS_C[COS_C.length - 1];
    for (let i = COS_C.length - 2; i >= 0; i--) p = p * x2 + COS_C[i];
    return 1 + x2 * p;
  }
  /* cos(z) for z in [0, pi]. */
  function cosPi(z) {
    const Q = Math.PI / 4;
    if (z <= Q) return cosK(z);
    if (z <= 2 * Q) return sinK(HALF_PI - z);
    if (z <= 3 * Q) return -sinK(z - HALF_PI);
    return -cosK(Math.PI - z);
  }
  /* cos and sin of 2*pi*k/n, reduced with integer arithmetic. */
  function cisTable(n) {
    const c = new Float64Array(n), s = new Float64Array(n);
    for (let k = 0; k < n; k++) {
      const q = Math.floor(4 * k / n), r = 4 * k - q * n;   // exact integers
      let cr, sr;
      if (2 * r <= n) { const x = (HALF_PI * r) / n; cr = cosK(x); sr = sinK(x); }
      else { const x = (HALF_PI * (n - r)) / n; cr = sinK(x); sr = cosK(x); }
      switch (q) {
        case 0: c[k] = cr; s[k] = sr; break;
        case 1: c[k] = -sr; s[k] = cr; break;
        case 2: c[k] = -cr; s[k] = -sr; break;
        default: c[k] = sr; s[k] = -cr;
      }
    }
    return { c: c, s: s, n: n };
  }

  /* ------------------------------------------------------------------ */
  /* Mixed-radix Stockham FFT, fixed operation order.                   */

  function factorize(n) {
    const f = [];
    while (n % 4 === 0) { f.push(4); n /= 4; }
    while (n % 2 === 0) { f.push(2); n /= 2; }
    for (let p = 3; n > 1; p += 2) {
      while (n % p === 0) { f.push(p); n /= p; }
      if (p > 61 && n > 1) throw new Error('FFT length has a prime factor above 61');
    }
    return f;
  }

  /* In-place forward DFT (sign -1) of (re, im), length n. `tab` is a
   * cisTable of length T with n dividing T. Returns {re, im}, which may be
   * the work arrays rather than the inputs. */
  function fft(re, im, tab) {
    const n = re.length;
    if (tab.n % n !== 0) throw new Error('twiddle table does not fit');
    const tStep = tab.n / n;
    const C = tab.c, S = tab.s, T = tab.n;
    let xr = re, xi = im, yr = new Float64Array(n), yi = new Float64Array(n);
    let l = n, s = 1;
    const ar = new Float64Array(64), ai = new Float64Array(64);
    for (const p of factorize(n)) {
      const m = l / p, step = tStep * (n / l);   // exp(-2*pi*i*j*t/l) = tab[j*t*step]
      const wpStep = T / p;
      for (let j = 0; j < m; j++) {
        for (let k = 0; k < s; k++) {
          for (let r = 0; r < p; r++) {
            const idx = k + s * (j + r * m);
            ar[r] = xr[idx]; ai[r] = xi[idx];
          }
          for (let t = 0; t < p; t++) {
            let sr, si;
            if (p === 2) {
              if (t === 0) { sr = ar[0] + ar[1]; si = ai[0] + ai[1]; }
              else { sr = ar[0] - ar[1]; si = ai[0] - ai[1]; }
            } else if (p === 4) {
              if (t === 0) { sr = (ar[0] + ar[2]) + (ar[1] + ar[3]); si = (ai[0] + ai[2]) + (ai[1] + ai[3]); }
              else if (t === 1) { sr = (ar[0] - ar[2]) + (ai[1] - ai[3]); si = (ai[0] - ai[2]) - (ar[1] - ar[3]); }
              else if (t === 2) { sr = (ar[0] + ar[2]) - (ar[1] + ar[3]); si = (ai[0] + ai[2]) - (ai[1] + ai[3]); }
              else { sr = (ar[0] - ar[2]) - (ai[1] - ai[3]); si = (ai[0] - ai[2]) + (ar[1] - ar[3]); }
            } else {
              sr = ar[0]; si = ai[0];
              for (let r = 1; r < p; r++) {
                const w = ((r * t) % p) * wpStep, wc = C[w], ws = -S[w];
                sr += ar[r] * wc - ai[r] * ws;
                si += ar[r] * ws + ai[r] * wc;
              }
            }
            const out = k + s * (p * j + t);
            if (t === 0 || j === 0) { yr[out] = sr; yi[out] = si; }
            else {
              const w = (j * t * step) % T, wc = C[w], ws = -S[w];
              yr[out] = sr * wc - si * ws;
              yi[out] = sr * ws + si * wc;
            }
          }
        }
      }
      let tr = xr; xr = yr; yr = tr;
      tr = xi; xi = yi; yi = tr;
      l = m; s *= p;
    }
    return { re: xr, im: xi };
  }
  /* Inverse DFT with 1/n, via the swap identity ifft(x) = swap(fft(swap(x)))/n. */
  function ifft(re, im, tab) {
    const r = fft(im, re, tab), n = re.length;
    const outRe = r.im, outIm = r.re;
    for (let i = 0; i < n; i++) { outRe[i] /= n; outIm[i] /= n; }
    return { re: outRe, im: outIm };
  }

  /* ------------------------------------------------------------------ */
  /* Root-raised-cosine spectrum of an L-sample loop (rrc_spectrum).    */

  function rrcSpectrum(L, sps, a) {
    const H = new Float64Array(L);
    const lo = (1 - a) / 2, hi = (1 + a) / 2;
    for (let i = 0; i < L; i++) {
      let f = i / L;
      if (f >= 0.5) f = f - 1;
      const x = Math.abs(f) * sps;
      let rc = 0;
      if (x <= lo) rc = 1;
      else if (x <= hi) rc = 0.5 * (1 + cosPi(Math.PI / a * (x - lo)));
      H[i] = Math.sqrt(sps * rc);
    }
    return H;
  }

  /* ------------------------------------------------------------------ */
  /* Deterministic log10, for PAPR.                                      */

  function lnDet(x) {
    if (!(x > 0) || !isFinite(x)) return NaN;
    let e = 0, m = x;
    while (m >= 2) { m /= 2; e++; }
    while (m < 1) { m *= 2; e--; }
    if (m > Math.SQRT2) { m /= 2; e++; }
    const z = (m - 1) / (m + 1), z2 = z * z;
    let sum = 0;
    for (let j = 30; j >= 0; j--) sum = sum * z2 + 1 / (2 * j + 1);
    return 2 * z * sum + e * Math.LN2;
  }
  function log10Det(x) { return lnDet(x) / Math.LN10; }

  /* PAPR in dB: peak over mean of |y|^2, sequential sum. */
  function paprDb(re, im) {
    let pk = 0, sum = 0;
    for (let i = 0; i < re.length; i++) {
      const p = re[i] * re[i] + im[i] * im[i];
      if (p > pk) pk = p;
      sum += p;
    }
    return 10 * log10Det(pk / (sum / re.length));
  }

  /* ------------------------------------------------------------------ */
  /* The loop.                                                           */

  const tabCache = new Map();
  function tableFor(L) {
    if (!tabCache.has(L)) { tabCache.clear(); tabCache.set(L, cisTable(L)); }
    return tabCache.get(L);
  }
  const hCache = new Map();
  function spectrumFor(L, sps, a) {
    const key = L + '/' + sps + '/' + a;
    if (!hCache.has(key)) { hCache.clear(); hCache.set(key, rrcSpectrum(L, sps, a)); }
    return hCache.get(key);
  }

  /* Loop from bits (MSB first per symbol). Returns {re, im}, float64. */
  function loopFromBits(bits, M, sps, a) {
    const q = qamTable(M), k = q.k, N = bits.length / k, L = N * sps;
    const sr = new Float64Array(N), si = new Float64Array(N);
    for (let n = 0; n < N; n++) {
      let v = 0;
      for (let b = 0; b < k; b++) v = (v << 1) | bits[n * k + b];
      sr[n] = q.re[v]; si[n] = q.im[v];
    }
    const tab = tableFor(L);
    // DFT of the zero-stuffed grid = the N-point DFT of the symbols, tiled.
    const S = fft(sr, si, tab);
    const H = spectrumFor(L, sps, a);
    const Yr = new Float64Array(L), Yi = new Float64Array(L);
    for (let i = 0; i < L; i++) {
      const j = i % N;
      Yr[i] = S.re[j] * H[i]; Yi[i] = S.im[j] * H[i];
    }
    return ifft(Yr, Yi, tab);
  }

  /* One loop from its recipe parameters. column is 1-based, as MATLAB's. */
  function scLoop(p) {
    const k = Math.round(Math.log2(p.order)), nb = p.nsym * k;
    const bits = randBits(p.seed, nb, (p.column - 1) * nb);
    const y = loopFromBits(bits, p.order, p.osf, p.alpha);
    return { re: y.re, im: y.im, bits: bits };
  }

  /* Peak-normalized float32 interleaved I,Q, little-endian bytes. */
  function toFloat32IQ(re, im) {
    let pk = 0;
    for (let i = 0; i < re.length; i++) {
      const a = Math.sqrt(re[i] * re[i] + im[i] * im[i]);
      if (a > pk) pk = a;
    }
    const buf = new ArrayBuffer(8 * re.length), dv = new DataView(buf);
    for (let i = 0; i < re.length; i++) {
      dv.setFloat32(8 * i, re[i] / pk, true);
      dv.setFloat32(8 * i + 4, im[i] / pk, true);
    }
    return new Uint8Array(buf);
  }

  /* The deterministic per-configuration seed of pa_sc_loop.m (config_seed).
   * purpose: 0 targets, 1 papr=avg selection, 2 papr=max selection. */
  function configSeed(M, a, N, purpose) {
    const v = M * 1000003 + Math.round(a * 100) * 10007 +
      Math.round(Math.log10(N)) * 101 + purpose * 7919;
    const mod = 2147483648 - 1e6;
    return ((v % mod) + mod) % mod;
  }

  /* Draws per seed in pa_sc_loop.m's select_loop. */
  function batchSize(L) { return Math.max(1, Math.min(20000, Math.floor(4e6 / L))); }

  /* The first loop, in pa_sc_loop.m's order (seed0, seed0+1, ...; columns
   * 1..batch within a seed), whose PAPR is within tolDb of targetDb.
   * onProgress(draws, seed, paprDb) is called after every draw (throttle
   * in the callback); return false to stop. */
  function selectLoop(p) {
    const k = Math.round(Math.log2(p.order)), nb = p.nsym * k, L = p.nsym * p.osf;
    const batch = batchSize(L), maxDraws = p.maxDraws || 5e7;
    let draws = 0;
    for (let b = 0; ; b++) {
      const seed = p.seed0 + b;
      const g = new MT19937(seed);
      const bits = new Uint8Array(nb);
      for (let col = 1; col <= batch; col++) {
        for (let i = 0; i < nb; i++) bits[i] = randiBit(g.rand());
        const y = loopFromBits(bits, p.order, p.osf, p.alpha);
        const pd = paprDb(y.re, y.im);
        draws++;
        if (Math.abs(pd - p.targetDb) <= p.tolDb)
          return { seed: seed, column: col, paprDb: pd, draws: draws, re: y.re, im: y.im, bits: bits };
        if (draws >= maxDraws) return null;
        if (p.onProgress && p.onProgress(draws, seed, pd) === false) return null;
      }
    }
  }

  /* ------------------------------------------------------------------ */
  /* Self-checks on the bytes written (pa_sc_loop.m's check_file).      */

  /* bytes: float32 LE interleaved I,Q; bits: the loop's bits.
   * Returns the measurements and a pass flag. Thresholds as in MATLAB:
   * peak 1 within 1e-6, out-of-band power below -100 dBc, matched-filter
   * EVM below -100 dB. PAPR is checked against a target by the caller. */
  function checkLoop(bytes, bits, p) {
    const dv = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
    const L = bytes.byteLength / 8, sps = p.osf, a = p.alpha, M = p.order;
    const k = Math.round(Math.log2(M)), N = bits.length / k;
    const yr = new Float64Array(L), yi = new Float64Array(L);
    for (let i = 0; i < L; i++) { yr[i] = dv.getFloat32(8 * i, true); yi[i] = dv.getFloat32(8 * i + 4, true); }
    const c = { samples: L, lengthOK: L === N * sps };
    let pk = 0;
    for (let i = 0; i < L; i++) pk = Math.max(pk, Math.sqrt(yr[i] * yr[i] + yi[i] * yi[i]));
    c.peak = pk;
    c.peakOK = Math.abs(pk - 1) < 1e-6;
    c.paprDb = paprDb(yr, yi);
    if (!c.lengthOK) { c.pass = false; return c; }

    const tab = tableFor(L);
    const Y = fft(Float64Array.from(yr), Float64Array.from(yi), tab);
    let tot = 0, oob = 0;
    for (let i = 0; i < L; i++) {
      const pw = Y.re[i] * Y.re[i] + Y.im[i] * Y.im[i];
      const f = Math.abs((i - (i >= L / 2 ? L : 0)) / L) * sps;
      tot += pw;
      if (f > (1 + a) / 2 + 1e-9) oob += pw;
    }
    c.oobDbc = 10 * log10Det(oob / tot + 2.2250738585072014e-308);
    c.oobOK = c.oobDbc < -100;

    const H = spectrumFor(L, sps, a);
    const Rr = new Float64Array(L), Ri = new Float64Array(L);
    for (let i = 0; i < L; i++) { Rr[i] = Y.re[i] * H[i]; Ri[i] = Y.im[i] * H[i]; }
    const r = ifft(Rr, Ri, tab);
    const q = qamTable(M);
    let gnr = 0, gni = 0, gd = 0;
    const refR = new Float64Array(N), refI = new Float64Array(N);
    for (let n = 0; n < N; n++) {
      let v = 0;
      for (let b = 0; b < k; b++) v = (v << 1) | bits[n * k + b];
      refR[n] = q.re[v]; refI[n] = q.im[v];
      const xr = r.re[n * sps], xi = r.im[n * sps];
      gnr += refR[n] * xr + refI[n] * xi;        // conj(ref) * r
      gni += refR[n] * xi - refI[n] * xr;
      gd += refR[n] * refR[n] + refI[n] * refI[n];
    }
    const gr = gnr / gd, gi = gni / gd, gm = gr * gr + gi * gi;
    let e = 0;
    for (let n = 0; n < N; n++) {
      const xr = r.re[n * sps], xi = r.im[n * sps];
      const zr = (xr * gr + xi * gi) / gm, zi = (xi * gr - xr * gi) / gm;   // r / g
      e += (zr - refR[n]) * (zr - refR[n]) + (zi - refI[n]) * (zi - refI[n]);
    }
    c.evmDb = 10 * log10Det(e / gd + 2.2250738585072014e-308);
    c.evmOK = c.evmDb < -100;
    c.pass = c.lengthOK && c.peakOK && c.oobOK && c.evmOK;
    return c;
  }

  /* FFT lengths the generator accepts: prime factors up to 61. */
  function lengthSupported(L) {
    try { factorize(L); return true; } catch (e) { return false; }
  }

  return {
    VERSION: VERSION,
    checkLoop: checkLoop,
    lengthSupported: lengthSupported,
    MT19937: MT19937,
    randBits: randBits,
    qamTable: qamTable,
    cisTable: cisTable,
    cosPi: cosPi,
    fft: fft,
    ifft: ifft,
    rrcSpectrum: rrcSpectrum,
    log10Det: log10Det,
    paprDb: paprDb,
    loopFromBits: loopFromBits,
    scLoop: scLoop,
    toFloat32IQ: toFloat32IQ,
    configSeed: configSeed,
    batchSize: batchSize,
    selectLoop: selectLoop,
  };
});
