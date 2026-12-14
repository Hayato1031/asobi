// The ease formulas of the browser painter (lib/asobi/web/paint.js) against
// the numbers DESIGN.md section 16 ("⑤ の細部", "ease:") lists: e(x) for each
// of the four names at x = 0.05 .. 1, read back from reels of one word node
// drawn in Node (a pulse of to 2 swells by 1 + e(2p) going out and by
// 1 + 1 - e(2p - 1) coming back; a pulse's height; a spin's angle is
// 360 e(p); a flash is 1 - e(p); three colours go round, each to the next).
// Nothing in paint.js is there for this test.
//
//   node test/web/ease-check.mjs lib/asobi/web/paint.js lib/asobi/web/check.js
//
// Prints { checks, failures }: how many numbers were compared and the first
// ones that differ (1e-6).
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const { load, Recorder } = require("./paint-check.js");
const page = load(process.argv[2], process.argv[3], () => Recorder(1, 1));

const XS = [0.05, 0.125, 0.25, 0.5, 0.75, 1];
const TABLE = {
  smooth: [0.006156, 0.038060, 0.146447, 0.5, 0.853553, 1],
  linear: [0.05, 0.125, 0.25, 0.5, 0.75, 1],
  snap: [0.488, 0.875, 1, 1, 1, 1],
  bounce: [0.018906, 0.118164, 0.472656, 0.765625, 0.972656, 1]
};
const NAMES = Object.keys(TABLE);

const reel = (word, colors = [[0, 0, 128, 1]], look = { fill: 0 }) => page.AsobiCheck.reel({
  asobi: "canvas", v: 1, view: [0, 0, 100, 100], background: [255, 255, 255, 1], fps: 60, colors, gradients: [], looks: [look],
  shapes: [["ellipse", 1, 1]], fonts: [], shared: [], scene: ["word", word, ["draw", 0, 0], [-1, -1, 2, 2]], code: null, error: null
});
const canvas = Recorder(100, 100), ctx = canvas.getContext();
const drawn = (r, t) => { page.AsobiPaint.prepare(r).draw(ctx, 100, 100, { t }); return canvas.shapes[1]; };

const out = { checks: 0, failures: [] };
const same = (what, got, want, tol = 1e-6) => {
  out.checks++;
  if (!(Math.abs(got - want) <= tol) && out.failures.length < 10) out.failures.push(`${what}: ${got}, want ${want}`);
};

for (const k of NAMES) {
  const e = TABLE[k];
  // a pulse to 2 (height 5) every 1 s: out at p = x / 2, back at p = 1/2 + x / 2
  const pulse = reel({ is: "pulse", every: 1, to: 2, height: 5, ease: k });
  XS.forEach((x, i) => {
    let m = drawn(pulse, x / 2).m;
    same(`${k} pulse out at ${x} (wide)`, m[0] - 1, e[i]);
    same(`${k} pulse out at ${x} (high)`, (m[3] - 1) / 4, e[i]);
    m = drawn(pulse, 0.5 + x / 2).m;
    same(`${k} pulse back at ${x}`, m[0], 2 - e[i]);
    // a spin turns 360 e(p); a flash goes from 1 to 0.25 by 1 - e(p) (0.25 + 0.75 e)
    if (x < 1) {
      m = drawn(reel({ is: "spin", every: 1, ease: k }), x).m;
      const turn = (Math.atan2(m[1], m[0]) / (2 * Math.PI) + 1) % 1;
      same(`${k} spin at ${x}`, Math.min(Math.abs(turn - e[i] % 1), 1 - Math.abs(turn - e[i] % 1)), 0);
    }
    const flash = drawn(reel({ is: "flash", every: 1, from: 1, to: 0.25, ease: k }), x);
    same(`${k} flash at ${x}`, flash ? flash.alpha : 0, 0.25 + 0.75 * e[i], 1e-5);
  });
}

// three colours at 1 s: each third, from one to the next by the word's ease
const rgb = (c) => (c || { style: "" }).style.match(/[\d.]+/g).map(Number);
const colors = [[255, 0, 0, 1], [0, 255, 0, 1], [0, 0, 255, 1]];
const three = (ease) => reel({ is: "shift_color", every: 3, from: 0, to: 1, more: [2], ...(ease ? { ease } : {}) }, colors, { fill_shift: true });
const two = reel({ is: "shift_color", every: 4, from: 0, to: 1 }, colors, { fill_shift: true });
for (const [p, want] of [[0, colors[0]], [1, colors[1]], [2, colors[2]], [2.9999999, colors[0]]]) {
  const got = rgb(drawn(three("linear"), p));
  out.checks++;
  if (!got.slice(0, 3).every((v, j) => Math.abs(v - want[j]) <= 1) && out.failures.length < 10) out.failures.push(`three at ${p}: ${got}`);
}
// halfway through the first third, linear is the same colour as a two-colour swell at 1/4 of its loop
for (const [ease, p] of [["linear", 0.5], [undefined, 0.5], ["smooth", 0.5]]) {
  const got = rgb(drawn(three(ease), p)), want = rgb(drawn(two, 1));
  out.checks++;
  if (!got.every((v, j) => Math.abs(v - want[j]) <= 1) && out.failures.length < 10) out.failures.push(`three ${ease} at ${p}: ${got}, want ${want}`);
}
// snap waits at the next colour for the rest of its third
const snap = rgb(drawn(three("snap"), 0.5));
out.checks++;
if (!snap.slice(0, 3).every((v, j) => Math.abs(v - colors[1][j]) <= 1) && out.failures.length < 10) out.failures.push(`three snap at 0.5: ${snap}`);

process.stdout.write(JSON.stringify(out));
