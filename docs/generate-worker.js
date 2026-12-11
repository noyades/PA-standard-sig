/*
 * generate-worker.js: runs the SC generator off the page's main thread.
 *
 * Messages in:
 *   { type: 'search', params, target, seed0, maxDraws }
 *       pa_sc_loop.m's search from seed0 for a loop within target.tolDb of
 *       target.value, then the record and file for the hit.
 *   { type: 'build', params, rng, target }
 *       the record and file for a known seed and column.
 *   { type: 'verify', record }
 *       regenerate a record from its identity alone and check it.
 *   { type: 'time', params }
 *       milliseconds per draw for this configuration (two draws).
 * Messages out:
 *   { type: 'progress', draws, ms, last }   at most every 200 ms
 *   { type: 'done', record, bytes, draws?, ms, ok?, errors? }
 *   { type: 'error', message }
 */
importScripts('sc-gen.js', 'recipe.js');
const SC = self.PASigSC, R = self.PASigRecipe;

self.onmessage = async (ev) => {
  const m = ev.data, t0 = performance.now();
  try {
    if (m.type === 'time') {
      const p = m.params, k = Math.log2(p.order);
      SC.loopFromBits(SC.randBits(1, p.nsym * k, 0), p.order, p.osf, p.alpha);   // tables
      const t1 = performance.now();
      SC.loopFromBits(SC.randBits(2, p.nsym * k, 0), p.order, p.osf, p.alpha);
      self.postMessage({ type: 'timed', msPerDraw: performance.now() - t1 });
      return;
    }
    if (m.type === 'verify') {
      const v = await R.verify(m.record);
      post({ type: 'done', ok: v.ok, errors: v.errors, record: v.record || null, bytes: v.bytes || null, ms: performance.now() - t0 });
      return;
    }
    let rng, draws = null;
    if (m.type === 'search') {
      const errs = R.checkSC(m.params, { algorithm: 'mt19937ar', seed: m.seed0, column: 1 });
      if (errs.length) throw new Error(errs.join('; '));
      let last = 0;
      const s = SC.selectLoop({
        order: m.params.order, alpha: m.params.alpha, nsym: m.params.nsym, osf: m.params.osf,
        targetDb: m.target.value, tolDb: m.target.tolDb, seed0: m.seed0, maxDraws: m.maxDraws,
        onProgress: (d, seed, pd) => {
          const now = performance.now();
          if (now - last > 200) { last = now; self.postMessage({ type: 'progress', draws: d, ms: now - t0, last: pd }); }
        },
      });
      if (!s) throw new Error(`No loop within ${m.target.tolDb} dB of ${m.target.value} dB in ${m.maxDraws.toLocaleString()} draws.`);
      rng = { algorithm: 'mt19937ar', seed: s.seed, column: s.column };
      draws = s.draws;
    } else if (m.type === 'build') {
      rng = m.rng;
    } else throw new Error('unknown message ' + m.type);
    const b = await R.buildSC({ params: m.params, rng: rng, target: m.target });
    post({ type: 'done', ok: b.checks.pass, errors: b.checks.pass ? [] : ['signal checks failed'],
      record: b.record, bytes: b.bytes, draws: draws, ms: performance.now() - t0 });
  } catch (e) {
    self.postMessage({ type: 'error', message: e.message });
  }
};

function post(msg) {
  self.postMessage(msg, msg.bytes ? [msg.bytes.buffer] : []);
}
