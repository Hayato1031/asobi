// The word formulas of the browser painter (lib/asobi/web/paint.js) next to
// Ruby's: each group a reel of one word node (or of one frames node of 3,600
// frames, frame i moved i to the right) drawn at its times on a canvas that
// keeps what is drawn, and compared with what test/formula_test.rb wrote
// down from 0.3's at(t). Nothing in paint.js is there for this test.
//
//   node test/web/formula-check.mjs lib/asobi/web/paint.js lib/asobi/web/check.js < cases.json
//
// Each reel goes through check.js first, and its copy is drawn.
//
// cases.json: { frames, groups: [{ word, every, delay, params, colors, times,
// and for each time: matrix | alpha | color and raw | frame }] }. Prints
// { draws, matrix, alpha, colors, near, frames, failures }: the largest
// differences, how many colours and frames were compared (near: colours that
// differ where the unrounded number is within 1e-6 of a half), and the first
// differences past the criteria.
import fs from "node:fs";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const { load, Recorder } = require("./paint-check.js");
const page = load(process.argv[2], process.argv[3], () => Recorder(1, 1));
const { frames: count, groups } = JSON.parse(fs.readFileSync(0, "utf8"));
const table = [Array.from({ length: count }, (_, i) => [["move", i, 0, ["draw", 0, 0]]])];

function reel(g) {
  if (g.reel) return page.AsobiCheck.reel(g.reel); // a reel Ruby wrote (the word's ease, delay and point in it)
  const scene = g.word === "frames" ? ["frames", 0, g.every, g.delay, [0, 0, count, 1]]
    : ["word", { is: g.word, every: g.every, ...(g.delay ? { delay: g.delay } : {}), ...g.params }, ["draw", 0, 0], [-1, -1, 2, 2]];
  return page.AsobiCheck.reel({
    asobi: "canvas", v: 1, view: [0, 0, 100, 100], background: [255, 255, 255, 1], fps: 60, colors: g.colors || [[0, 0, 128, 1]], gradients: [],
    looks: [g.word === "shift_color" ? { fill_shift: true } : { fill: 0 }], shapes: [["ellipse", 1, 1]], fonts: [], shared: [],
    ...(g.word === "frames" ? { frames: table } : {}), scene, code: null, error: null,
  });
}

// Is v within 1e-6 of a half (k + 0.5) / scale, where rounding may go either way?
const near = (v, scale) => Math.abs(v * scale - Math.floor(v * scale) - 0.5) <= 1e-6 * scale;

const out = { draws: 0, matrix: 0, alpha: 0, colors: 0, near: 0, frames: 0, failures: [] };
const fail = (g, t, what) => { if (out.failures.length < 10) out.failures.push(`${g.word} ${JSON.stringify(g.params || {})} every ${g.every} delay ${g.delay} t ${t}: ${what}`); };
const canvas = Recorder(100, 100), ctx = canvas.getContext();
for (const g of groups) {
  const picture = page.AsobiPaint.prepare(reel(g));
  g.times.forEach((t, i) => {
    picture.draw(ctx, 100, 100, { t });
    out.draws++;
    const drawn = canvas.shapes[1]; // after the background; none at alpha 0
    if (g.frame) {
      out.frames++;
      if (!drawn || drawn.m[4] !== g.frame[i]) fail(g, t, `frame ${drawn && drawn.m[4]}, Ruby ${g.frame[i]}`);
    }
    if (g.matrix) { // a flat matrix draws nothing, as in SVG
      const want = g.matrix[i], flat = want[0] * want[3] - want[1] * want[2] === 0;
      const d = drawn ? Math.max(...drawn.m.map((v, j) => Math.abs(v - want[j]))) : flat ? 0 : Infinity;
      out.matrix = Math.max(out.matrix, d);
      if (!(d <= 1e-6)) fail(g, t, `matrix ${drawn && drawn.m}, Ruby ${g.matrix[i]}`);
    }
    if (g.alpha) {
      const d = Math.abs((drawn ? drawn.alpha : 0) - g.alpha[i]);
      out.alpha = Math.max(out.alpha, d);
      if (!(d <= 1e-6)) fail(g, t, `alpha ${drawn && drawn.alpha}, Ruby ${g.alpha[i]}`);
    }
    if (g.color) {
      out.colors++;
      const got = drawn ? drawn.style.match(/[\d.]+/g).map(Number) : [], want = g.color[i], raw = g.raw[i];
      const same = got.length === 4 && got.every((v, j) => v === want[j]);
      if (!same && got.length === 4 && got.every((v, j) => v === want[j] || near(raw[j] / (j < 3 ? 1 : 1), j < 3 ? 1 : 1000))) out.near++;
      else if (!same) fail(g, t, `colour ${drawn && drawn.style}, Ruby ${want} (unrounded ${raw})`);
    }
  });
}
process.stdout.write(JSON.stringify(out));
