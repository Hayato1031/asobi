// Ten minutes of a moving reel drawn by the browser painter
// (lib/asobi/web/paint.js) in Node, three ways: 1/60 second apart, at
// random steps of 1/240 to 1/30 second (seed fixed), and 1/60 apart from
// 10⁶ seconds on (DESIGN.md section 16, "② の確かめの細部": 飛ばない).
//
//   node test/web/clock-check.mjs lib/asobi/web/paint.js lib/asobi/web/check.js < input.json
//
// input.json: { reel, width, height, clicks: { first, every }, values:
// { from: seconds a turn }, toggles: { first, every }, whole, beat } (test/clock_test.rb).
// beat: a fourth way too, with a beat from outside (DESIGN.md section 19) that
// goes a fifth faster than the page's clock, and now faster, now slower: parts
// in beats go by it, and what reacts is over once its parts of both are.
// The reel goes through check.js first, and its copy is drawn, as the player
// draws. (whole: the same reel with every frame written out, read back from
// its items by tools/canvas/whole.rb; this file works from it.) Each react is driven as the player drives it: a click starts at first
// and every so often and rests after its length; a value goes 0 → 1 → 0
// smoothly in its seconds; a toggle (DESIGN.md section 16, "トグル") is
// pressed at toggles.first and every so often, each key's once and each
// click's toggle clicked, and goes on, off to the end of its loops (its halt)
// and on again by the player's own rules (lib/asobi/web/player.js: flip and
// settle; a value of a key's switch swings in half a second).
// For each frame, what the painter drew is compared with what this file
// works out on its own from the reel by the rules (the formulas written
// again here, a toggle's halt too): every shape's matrix within 1e-6, so
// the frame of each frames node is floor(p × count), a millionth of a frame
// early (a frame's own time shows that frame). Watched without the
// formulas: the most a shape moves in a frame for the time it took, over
// the ten minutes, at most 1.01 times that of the first 11 seconds; each
// shape inside the room of every part around it (1e-3). Prints a summary
// of each way, with how often the toggles were on, finishing their loops,
// pressed again while finishing, at rest, and swinging.
import fs from "node:fs";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const { load, Recorder } = require("./paint-check.js");
const page = load(process.argv[2], process.argv[3], () => Recorder(1, 1));
const input = JSON.parse(fs.readFileSync(0, "utf8"));
const { whole: reel = input.reel, width, height } = input;
const checked = page.AsobiCheck.reel(input.reel);

// ---- the clock again, from DESIGN.md: the rules and formulas of the parts

const mul = (m, n) => [m[0] * n[0] + m[2] * n[1], m[1] * n[0] + m[3] * n[1], m[0] * n[2] + m[2] * n[3], m[1] * n[2] + m[3] * n[3],
  m[0] * n[4] + m[2] * n[5] + m[4], m[1] * n[4] + m[3] * n[5] + m[5]];
const turn = (deg) => { const r = deg * Math.PI / 180; return [Math.cos(r), Math.sin(r), -Math.sin(r), Math.cos(r), 0, 0]; };
const swell = (p) => (1 - Math.cos(2 * Math.PI * p)) / 2;
const loop = (q) => { const f = q - Math.floor(q); return f < 1e-9 || f > 1 - 1e-9 ? 0 : f; };

// A way of going from 0 to 1 over x in [0, 1] (DESIGN.md section 16, "⑤ の細部", "ease:"),
// and out and back (round trip: p < 1/2 goes out by e(2p), the rest comes back by 1 - e(2p - 1)).
const EASE = {
  smooth: (x) => (1 - Math.cos(Math.PI * x)) / 2,
  linear: (x) => x,
  snap: (x) => 1 - (1 - Math.min(4 * x, 1)) ** 3,
  bounce: (x) => { // a ball dropped on the floor: 2.75 x on four parabolas
    const y = 2.75 * x, [c, h] = y < 1 ? [0, 0] : y < 2 ? [1.5, 0.75] : y < 2.5 ? [2.25, 0.9375] : [2.625, 0.984375];
    return (y - c) ** 2 + h;
  }
};
const roundTrip = (name, p) => (p < 0.5 ? EASE[name](2 * p) : 1 - EASE[name](2 * p - 1));
const shape = (o, p) => (o.ease ? roundTrip(o.ease, p) : swell(p)); // how far out a word that goes out and back is

function wordMatrix(o, p) {
  switch (o.is) {
    case "spin": return turn((o.clockwise === false ? -360 : 360) * (o.ease ? EASE[o.ease](p) : p));
    case "sway": return turn(o.by * (o.ease ? 2 * roundTrip(o.ease, p) - 1 : Math.sin(2 * Math.PI * p))); // the reel's delay has the start x*/2 early
    case "pulse": { const s = shape(o, p); return [1 + (o.to - 1) * s, 0, 0, 1 + ((o.height ?? o.to) - 1) * s, 0, 0]; }
    case "orbit": { const r = 360 * (o.ease ? EASE[o.ease](p) : p) * Math.PI / 180; return [1, 0, 0, 1, o.radius * Math.sin(r), -o.radius * Math.cos(r)]; }
    case "bounce": return [1, 0, 0, 1, 0, -o.height * (o.ease ? roundTrip(o.ease, p) : 4 * p * (1 - p))];
    case "drift": { const s = shape(o, p); return [1, 0, 0, 1, o.dx * s, o.dy * s]; }
    default: return [1, 0, 0, 1, 0, 0]; // fade, flash, shift_color: no move
  }
}

// The reacts numbered as DESIGN.md says: depth first, one for a shared part,
// one for each place in a frame.
const numbers = new Map(), parts = new Set(), tables = new Map();
let reacts = 0;
function number(n, frame) {
  switch (n[0]) {
    case "react":
      if (!frame) numbers.set(n, reacts++);
      else { const order = tables.get(frame.table); numbers.set(n, order[frame.at] ?? (order[frame.at] = reacts++)); frame.at++; }
      return number(n[2], frame);
    case "group": case "tiles": return n[1].forEach((c) => number(c, frame));
    case "move": return number(n[3], frame);
    case "place": case "later": case "word": return number(n[2], frame);
    case "look": number(n[2], frame); return (n[1].effects || []).forEach((x) => Array.isArray(x[1]) && number(x[1], frame));
    case "use": if (!parts.has(n[1])) { parts.add(n[1]); number(reel.shared[n[1]], null); } return;
    case "frames":
      if (!tables.has(n[1])) { tables.set(n[1], []); reel.frames[n[1]].forEach((f) => { const at = { table: n[1], at: 0 }; f.forEach((c) => number(c, at)); }); }
      if (n[5]) number(n[5], frame);
  }
}
number(reel.scene, null);

// How long a loop is, in seconds of its own clock: [seconds a unit, the clock (0: the page's, 1: the beat's)].
const unit = (every) => (every.beats ? [60 / reel.tempo.bpm, 1] : [1, 0]);

// What the reel draws at t with drive and halt (each for both clocks), in order: { m, look, shape, rooms }
// (rooms: [room, matrix to the canvas of where the part is put] of each part around it).
function expected(t, drive, halt, info) {
  const out = [], k = Math.min(width / reel.view[2], height / reel.view[3]);
  const fit = [k, 0, 0, k, (width - reel.view[2] * k) / 2 - reel.view[0] * k, (height - reel.view[3] * k) / 2 - reel.view[1] * k];
  // s: { lag, react, rlag, holes, rooms }
  const tau = (every, delay, peak, s, by) => {
    const L = s.lag - s.rlag;
    if (s.react < 0) return t[by] - s.lag;
    const v = drive[by][s.react], r = info[s.react];
    if (r.turn === "value") return { value: v * (peak || every) - L, open: !delay && !L };
    if (r.toggle) return (v >= Math.ceil(halt[by][s.react] / every - 1e-9) * every ? 0 : v) - L; // on, or off to its loop's end
    return (r.turn === "hover" && !r.once || v <= every ? v : 0) - L;
  };
  const where = (o, s) => {
    const [one, by] = unit(o.every), every = (o.every.beats || o.every) * one, delay = (o.delay || 0) * one;
    const q = tau(every, delay, o.peak && o.peak * one, s, by);
    if (typeof q === "object") return q.open ? q.value / every : loop((q.value - delay) / every);
    return loop((q - delay) / every);
  };
  const walk = (n, m, s) => {
    switch (n[0]) {
      case "draw": return out.push({ m, shape: n[1], look: n[2], rooms: s.rooms });
      case "group": case "tiles": return n[1].forEach((c) => walk(c, m, s));
      case "move": return walk(n[3], mul(m, [1, 0, 0, 1, n[1], n[2]]), s);
      case "place": return walk(n[2], mul(m, n[1]), s);
      case "look": return walk(n[2], m, s);
      case "use": return walk(reel.shared[n[1]], m, s);
      case "later": return walk(n[2], m, { ...s, lag: s.lag + n[1] });
      case "react": return walk(n[2], m, { ...s, react: numbers.get(n), rlag: s.lag });
      case "word": {
        const p = where(n[1], s), r = n[3];
        return walk(n[2], mul(m, wordMatrix(n[1], p)), { ...s, react: -1, rooms: [...s.rooms, [[r[0], r[1], r[0] + r[2], r[1] + r[3]], m]] });
      }
      case "frames": {
        const table = reel.frames[n[1]], count = table.length, o = { every: n[2], delay: n[3] };
        const value = s.react >= 0 && info[s.react].turn === "value";
        let i = value ? Math.round(drive[0][s.react] * (count - 1)) : Math.floor(where(o, s) * count + 1e-6);
        i = i > 0 ? Math.min(i, count - 1) : 0;
        const r = n[4], holes = [{ child: n[5], s }, ...s.holes];
        return table[i].forEach((c) => walk(c, m, { ...s, react: -1, holes, rooms: [...s.rooms, [[r[0], r[1], r[0] + r[2], r[1] + r[3]], m]] }));
      }
      case "hole": {
        const [h, ...rest] = s.holes;
        if (h && h.child) walk(h.child, m, { ...s, holes: rest });
      }
    }
  };
  walk(reel.scene, fit, { lag: 0, react: -1, rlag: 0, holes: [], rooms: [] });
  return out;
}

// ---- the player's toggles (lib/asobi/web/player.js, the same rules)

// For the reacts info: press(c), a press of every toggle's key and a click on
// every click's toggle at c; at(i, c, halt), toggle i's drive at c (its halt
// into halt[i]), on both clocks; count, the presses and how many came while a
// toggle finished. W: the beat's clock at a time on the page's.
function togglePlayer(info, W) {
  const playFrom = {}, halts = {}, switches = new Map(), count = { presses: 0, again: 0 };
  const clamp01 = (x) => Math.min(1, Math.max(0, x));
  const swing = (w, c) => (w ? clamp01(w[2] + (w[0] ? c - w[1] : w[1] - c) * 2) : 0);
  // A toggle switched off ends every word's round, then rests (on again: goes on). Its halt.
  const settle = (i, c) => {
    const d = info[i], x = halts[i], s = playFrom[i];
    if (!x) return Infinity;
    // the longest round of the parts in seconds, and of those in beats (below 0)
    const ends = [s, s], from = [s, W(s)], off = [x[0], W(x[0])];
    for (const every of d.everys || []) {
      const by = every < 0 ? 1 : 0, e = Math.abs(every), end = from[by] + Math.ceil((off[by] - from[by]) / e - 1e-9) * e;
      ends[by] = Math.max(ends[by], by ? back(end) : end);
    }
    if (c < Math.max(...ends)) return x[0];
    delete halts[i];
    if (x[1]) playFrom[i] = Math.max(...ends); else delete playFrom[i];
    return Infinity;
  };
  // When the beat's clock is at w.
  const back = (w) => {
    let lo = -1e7, hi = 1e7;
    if (W(1) === 1) return w;
    while (hi - lo > 1e-9 && (lo + hi) / 2 !== lo && (lo + hi) / 2 !== hi) W((lo + hi) / 2) < w ? lo = (lo + hi) / 2 : hi = (lo + hi) / 2;
    return hi;
  };
  // Switches toggle i on or off (undefined: the other way).
  const flip = (i, on, c) => {
    settle(i, c);
    const x = halts[i], p = playFrom[i] !== undefined;
    if (on === undefined) on = !(p && (!x || x[1]));
    if (x) count.again++; // pressed again while finishing
    if (!p) { if (on) playFrom[i] = c; } else if (x) x[1] = on; else if (!on) halts[i] = [c, false];
  };
  return {
    count,
    press(c) {
      const done = new Set();
      count.presses++;
      info.forEach((d, i) => {
        if (!d.toggle) return;
        if (d.turn === "click") return flip(i, undefined, c);
        if (!done.has(d.key)) {
          const w = switches.get(d.key);
          done.add(d.key);
          switches.set(d.key, [!(w && w[0]), c, swing(w, c)]);
        }
        if (d.turn !== "value") flip(i, switches.get(d.key)[0], c);
      });
    },
    at(i, c, halt) {
      const d = info[i];
      halt[0][i] = halt[1][i] = Infinity;
      if (d.turn === "value") return Array(2).fill((1 - Math.cos(Math.PI * swing(switches.get(d.key), c))) / 2);
      const x = settle(i, c), s = playFrom[i];
      if (s === undefined) return [0, 0];
      if (x < Infinity) halt[0][i] = x - s, halt[1][i] = W(x) - W(s);
      return [Math.max(0, c - s), Math.max(0, W(c) - W(s))];
    },
  };
}

// ---- drawing and watching

const css = (c) => "rgba(" + c + ")";
const styleOf = (look) => { const l = reel.looks[look]; return l.fill >= 0 ? css(reel.colors[l.fill]) : css(reel.colors[l.stroke]); };
const size = (shape) => { const sh = reel.shapes[shape]; return sh[0] === "ellipse" ? [sh[1], sh[2]] : [sh[1], sh[1]]; };
const invert = (m) => { const det = m[0] * m[3] - m[1] * m[2]; return [m[3] / det, -m[1] / det, -m[2] / det, m[0] / det, (m[2] * m[5] - m[3] * m[4]) / det, (m[1] * m[4] - m[0] * m[5]) / det]; };

// The random steps: a fixed seed (mulberry32).
function steps(seed) {
  let a = seed;
  return () => { a |= 0; a = a + 0x6d2b79f5 | 0; let z = Math.imul(a ^ a >>> 15, 1 | a); z = z + Math.imul(z ^ z >>> 7, 61 | z) ^ z; return ((z ^ z >>> 14) >>> 0) / 4294967296; };
}

// next(k, t): the time of frame k, after frame k - 1 at t; W: the beat's clock, when it has one of its own.
function run(name, start, next, W) {
  const picture = page.AsobiPaint.prepare(checked), canvas = Recorder(width, height), ctx = canvas.getContext();
  const info = picture.reacts, two = (x) => [0, 1].map(() => new Float64Array(info.length).fill(x)), drive = two(0), halt = two(Infinity);
  const by = W || ((t) => t), toggles = togglePlayer(info, by), pressing = input.toggles || { first: Infinity, every: Infinity };
  const result = { name, frames: 0, matrix: 0, frameIndex: 0, room: 0, ratio: 0, worst: null, failures: [],
    toggles: { on: 0, finishing: 0, resting: 0, swinging: 0 } };
  let press = pressing.first;
  const fail = (t, what) => { if (result.failures.length < 5) result.failures.push(`${name} t ${t}: ${what}`); };
  const before = [], firstMost = [], most = [];
  const began = performance.now();
  for (let k = 0, t = start, last = null; t <= start + 600; k++, last = t, t = next(k, t)) {
    const since = t - start;
    for (; press <= since; press += pressing.every) toggles.press(start + press); // as each press comes, before the frame
    info.forEach((r, i) => {
      if (r.toggle) {
        [drive[0][i], drive[1][i]] = toggles.at(i, t, halt);
        const tally = result.toggles;
        if (r.turn === "value") { if (drive[0][i] > 0 && drive[0][i] < 1) tally.swinging++; } else if (drive[0][i] === 0) tally.resting++;
        else if (halt[0][i] === Infinity) tally.on++;
        else tally.finishing++;
      } else if (r.turn === "click") {
        const at = since - input.clicks.first, k = Math.floor(at / input.clicks.every), go = at - k * input.clicks.every;
        const turned = by(t) - by(t - go), on = at >= 0 && (go <= r.length || turned <= -r.beats);
        [drive[0][i], drive[1][i]] = on ? [go, turned] : [0, 0];
      } else if (r.turn === "value") drive[0][i] = drive[1][i] = swell(since / input.values[r.from]);
    });
    picture.draw(ctx, width, height, { t, drive: drive[0], halt: halt[0], beat: W && { t: W(t), drive: drive[1], halt: halt[1] } });
    result.frames++;
    const drawn = canvas.shapes.slice(1), want = expected([t, by(t)], drive, halt, info);
    if (drawn.length !== want.length) { fail(t, `${drawn.length} shapes drawn, ${want.length} expected`); continue; }
    drawn.forEach((d, k) => {
      const w = want[k], [rx, ry] = size(w.shape);
      if (d.style !== styleOf(w.look)) { result.frameIndex++; fail(t, `shape ${k}: ${d.style}, expected ${styleOf(w.look)}`); }
      // The arc of a circle only moved, sized and turned keeps its centre and radius.
      const m = d.path === "arc" ? [Math.sqrt(Math.abs(w.m[0] * w.m[3] - w.m[1] * w.m[2])) * rx, 0, 0, Math.sqrt(Math.abs(w.m[0] * w.m[3] - w.m[1] * w.m[2])) * rx, w.m[4], w.m[5]] : w.m;
      const diff = Math.max(...d.m.map((v, j) => Math.abs(v - m[j])));
      result.matrix = Math.max(result.matrix, diff);
      if (!(diff <= 1e-6)) fail(t, `shape ${k}: matrix ${d.m}, expected ${m}`);
      const [sx, sy] = d.path === "arc" ? [1, 1] : [rx, ry];
      for (const [room, at] of w.rooms) {
        const q = mul(invert(at), d.m), hx = Math.hypot(q[0] * sx, q[2] * sy), hy = Math.hypot(q[1] * sx, q[3] * sy);
        const out = Math.max(room[0] - (q[4] - hx), q[4] + hx - room[2], room[1] - (q[5] - hy), q[5] + hy - room[3]);
        result.room = Math.max(result.room, out);
        if (out > 1e-3) fail(t, `shape ${k} is ${out} out of its part's room ${room}`);
      }
      const points = [d.m[4], d.m[5], d.m[4] + d.m[0] * sx, d.m[5] + d.m[1] * sx, d.m[4] + d.m[2] * sy, d.m[5] + d.m[3] * sy];
      if (last !== null && before[k]) {
        let move = 0;
        for (let j = 0; j < 6; j += 2) move = Math.max(move, Math.hypot(points[j] - before[k][j], points[j + 1] - before[k][j + 1]));
        const speed = move / (t - last);
        most[k] = Math.max(most[k] || 0, speed);
        if (since <= 11) firstMost[k] = Math.max(firstMost[k] || 0, speed);
      }
      before[k] = points;
    });
  }
  result.seconds = (performance.now() - began) / 1000;
  Object.assign(result.toggles, toggles.count);
  most.forEach((v, k) => {
    const r = v ? v / (firstMost[k] || 0) : 0;
    if (r > result.ratio) { result.ratio = r; result.worst = k; }
  });
  result.shapes = before.length;
  return result;
}

const random = steps(7);
const out = [
  run("1/60", 0, (k) => k / 60),
  run("random", 0, (k, t) => t + 1 / 240 + random() * (1 / 30 - 1 / 240)),
  run("from 10^6", 1e6, (k) => 1e6 + k / 60),
];
if (input.beat) out.push(run("by a beat", 0, (k) => k / 60, (t) => 1.2 * t + 0.1 * Math.sin(t)));
process.stdout.write(JSON.stringify(out));
