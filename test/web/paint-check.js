// Draws Canvas reels with the browser painter (lib/asobi/web/paint.js) in
// plain Node, on fake canvases that write down what is asked of them.
//
//   node test/web/paint-check.js lib/asobi/web/paint.js cases.json [lib/asobi/web/check.js]
//
// cases.json: [{ name, reel, width, height, options, check, hits }]. A case
// with check goes through AsobiCheck.reel first, as the player's reels do.
// Each is drawn twice (ctx.filter blurs here); prints a JSON object with, for
// each name, what the second draw asked for (or the error), and with hits
// ([[x, y], ...]) what picture.hit answers there after it, picture.moving and
// picture.reacts. test/paint_test.rb checks it.
//
// As a module (test/web/clock-check.mjs, formula-check.mjs): load(paint,
// check) gives a page of these canvases with AsobiPaint in it, and
// Recorder() a quicker canvas that keeps each shape it is asked to draw;
// record(f) what f draws on these canvases (test/web/same-check.js).
"use strict";
const fs = require("fs");
const vm = require("vm");

let canvases = 0, log = [], drawn = null;
// What measureText says of words s in a font ("700 20px Menlo") with a letterSpacing after every letter: a letter is
// half its size wide, and the ink goes from the first one to the last, whichever way that is.
function measured(s, font, spacing) {
  const size = parseFloat(/\S+(?=px)/.exec(font)), gap = parseFloat(spacing) || 0, width = s.length * (size / 2 + gap);
  const first = -width / 2, last = first + (s.length - 1) * (size / 2 + gap);
  return { width, fontBoundingBoxAscent: 0.9 * size, fontBoundingBoxDescent: 0.25 * size,
    actualBoundingBoxLeft: -Math.min(first, last), actualBoundingBoxRight: Math.max(first, last) + size / 2, actualBoundingBoxAscent: 0.7 * size, actualBoundingBoxDescent: 0.2 * size };
}
const plain = (v) => (v && v.kind ? v.kind : v && v.id !== undefined ? `canvas${v.id}` : v); // (a photo has an id, too)

// Every call that draws or cuts, in order, with what it is drawn with: a path
// as its commands, a gradient with its stops, the transform and its fields.
function record(f) {
  drawn = [];
  f();
  const calls = drawn;
  drawn = null;
  return calls;
}
const whole = (v) => (v && v.kind ? [v.kind, ...(v.ops || v.stops || [])] : v && v.id !== undefined ? { canvas: v.id } : v);
const FIELDS = [[/^fill/, ["fillStyle", "globalAlpha", "globalCompositeOperation"]], [/^stroke/, ["strokeStyle", "lineWidth", "globalAlpha", "globalCompositeOperation"]],
  [/Text$/, ["font", "textAlign", "letterSpacing"]], [/^drawImage$/, ["globalAlpha", "globalCompositeOperation", "filter"]]];
const SHADOW = ["shadowColor", "shadowBlur", "shadowOffsetX", "shadowOffsetY"]; // (what is left of the last one says nothing)

// A path that keeps what it is made of; as points, each part a list of
// [x, y] (curves and arcs in short lines) and whether it was closed.
class Path2D {
  constructor() { this.kind = "path"; this.ops = []; }
  points() {
    const parts = [];
    let part = null, pen = [0, 0];
    const begin = (x, y) => { parts.push((part = { list: [[x, y]], closed: false })); pen = [x, y]; };
    const to = (x, y) => { if (!part) begin(...pen); part.list.push([x, y]); pen = [x, y]; };
    const close = () => { if (part) { part.closed = true; pen = part.list[0]; part = null; } };
    const round = (x, y, rx, ry, turn, a0, a1, back) => {
      let sweep = back ? a0 - a1 : a1 - a0;
      if (sweep < 0 || sweep >= 2 * Math.PI) sweep = Math.min(Math.abs(sweep), 2 * Math.PI);
      const c = Math.cos(turn), s = Math.sin(turn);
      for (let i = 0; i <= 64; i++) {
        const a = a0 + (back ? -1 : 1) * sweep * i / 64, u = rx * Math.cos(a), v = ry * Math.sin(a);
        if (i || part) to(x + c * u - s * v, y + s * u + c * v); else begin(x + c * u - s * v, y + s * u + c * v);
      }
    };
    for (const [op, ...a] of this.ops) {
      const [x0, y0] = pen;
      if (op === "moveTo") begin(a[0], a[1]);
      else if (op === "lineTo") to(a[0], a[1]);
      else if (op === "bezierCurveTo") for (let i = 1; i <= 16; i++) to(...bezier(i / 16, x0, y0, ...a));
      else if (op === "quadraticCurveTo") {
        for (let i = 1; i <= 16; i++) to(...bezier(i / 16, x0, y0, x0 + 2 / 3 * (a[0] - x0), y0 + 2 / 3 * (a[1] - y0), a[2] + 2 / 3 * (a[0] - a[2]), a[3] + 2 / 3 * (a[1] - a[3]), a[2], a[3]));
      } else if (op === "closePath") close();
      else if (op === "arc") round(a[0], a[1], a[2], a[2], 0, a[3], a[4], a[5]);
      else if (op === "ellipse") round(a[0], a[1], a[2], a[3], a[4], a[5], a[6], a[7]);
      else if (op === "rect") { begin(a[0], a[1]); to(a[0] + a[2], a[1]); to(a[0] + a[2], a[1] + a[3]); to(a[0], a[1] + a[3]); close(); }
    }
    return parts;
  }
}
for (const op of ["arc", "ellipse", "rect", "moveTo", "lineTo", "bezierCurveTo", "quadraticCurveTo", "closePath"]) {
  Path2D.prototype[op] = function (...args) { this.ops.push([op, ...args]); };
}

function bezier(t, x0, y0, x1, y1, x2, y2, x3, y3) {
  const u = 1 - t;
  return [u * u * u * x0 + 3 * u * u * t * x1 + 3 * u * t * t * x2 + t * t * t * x3, u * u * u * y0 + 3 * u * u * t * y1 + 3 * u * t * t * y2 + t * t * t * y3];
}

// Is x, y inside the path's parts (each closed for filling), by its rule?
function inside(path, x, y, rule) {
  let winding = 0, crossings = 0;
  for (const { list } of path.points()) {
    for (let i = 0; i < list.length; i++) {
      const [x0, y0] = list[i], [x1, y1] = list[(i + 1) % list.length];
      if ((y0 <= y) !== (y1 <= y)) {
        const cx = x0 + (y - y0) * (x1 - x0) / (y1 - y0);
        if (cx > x) { crossings++; winding += y1 > y0 ? 1 : -1; }
      }
    }
  }
  return rule === "evenodd" ? crossings % 2 === 1 : winding !== 0;
}

// Is x, y within half the width of the path's line?
function onLine(path, x, y, width) {
  for (const { list, closed } of path.points()) {
    const n = closed ? list.length : list.length - 1;
    if (list.length === 1 && Math.hypot(x - list[0][0], y - list[0][1]) <= width / 2) return true;
    for (let i = 0; i < n; i++) {
      const [x0, y0] = list[i], [x1, y1] = list[(i + 1) % list.length], dx = x1 - x0, dy = y1 - y0;
      const t = dx || dy ? Math.max(0, Math.min(1, ((x - x0) * dx + (y - y0) * dy) / (dx * dx + dy * dy))) : 0;
      if (Math.hypot(x - x0 - t * dx, y - y0 - t * dy) <= width / 2) return true;
    }
  }
  return false;
}

// Where the canvas point x, y is in the coordinates of the transform m.
function back(m, x, y) {
  const det = m[0] * m[3] - m[1] * m[2], u = x - m[4], v = y - m[5];
  return [(m[3] * u - m[2] * v) / det, (m[0] * v - m[1] * u) / det];
}

// A canvas whose 2D context keeps its state in plain fields and logs every
// call and every field set as [canvas id, name, ...arguments].
function Canvas() {
  const id = canvases++, state = { filter: "none", font: "10px sans-serif", letterSpacing: "0px", shadowColor: "rgba(0,0,0,0)", shadowOffsetX: 0, shadowOffsetY: 0, shadowBlur: 0, lineWidth: 1 };
  let m = [1, 0, 0, 1, 0, 0];
  const ctx = {
    getContextAttributes: () => ({ willReadFrequently: false }),
    measureText: (s) => measured(s, state.font, state.letterSpacing),
    // A dot drawn blurred shows next to itself only where filters blur.
    getImageData: (x, y, w, h) => ({ data: new Uint8ClampedArray(w * h * 4).fill(/blur/.test(state.filter) ? 255 : 0), width: w, height: h }),
    createImageData: (w, h) => ({ data: new Uint8ClampedArray(w * h * 4), width: w, height: h }),
    createLinearGradient: (...a) => ({ kind: "linear:" + a.join(","), stops: [], addColorStop(...s) { this.stops.push(s); } }),
    createRadialGradient: (...a) => ({ kind: "radial:" + a.join(","), stops: [], addColorStop(...s) { this.stops.push(s); } }),
    createPattern: () => ({ kind: "pattern" }),
    isPointInPath: (path, x, y, rule) => inside(path, ...back(m, x, y), rule),
    isPointInStroke: (path, x, y) => onLine(path, ...back(m, x, y), state.lineWidth),
  };
  for (const name of ["save", "restore", "setTransform", "fill", "stroke", "fillRect", "strokeRect", "clearRect", "beginPath", "arc",
    "fillText", "strokeText", "drawImage", "clip", "putImageData"]) {
    ctx[name] = (...args) => {
      log.push([id, name, ...args.map(plain)]);
      if (drawn && !/^(save|restore|setTransform)$/.test(name)) {
        const fields = FIELDS.flatMap(([re, names]) => (re.test(name) ? names : [])).concat(name === "drawImage" && state.shadowColor !== "rgba(0,0,0,0)" ? SHADOW : []);
        drawn.push([{ canvas: id }, name, args.map(whole), m, Object.fromEntries(fields.map((k) => [k, whole(state[k])]))]);
      }
      if (name === "setTransform") m = args;
      if (name === "drawImage" && state.shadowColor !== "rgba(0,0,0,0)") {
        // Where the shadow lands, from where the picture itself goes.
        log.push([id, "shadow", args[5] + state.shadowOffsetX, args[6] + state.shadowOffsetY, state.shadowBlur, state.shadowColor]);
      }
    };
  }
  const proxy = new Proxy(ctx, {
    get: (t, k) => (k in t ? t[k] : state[k]),
    set: (t, k, v) => { state[k] = v; log.push([id, "=" + k, plain(v)]); return true; },
  });
  return (ctx.canvas = { id, width: 300, height: 150, getContext: () => proxy });
}

// A quicker canvas that keeps, in .shapes, each shape drawn on it since it was
// last cleared, as { style, alpha, m, path } (m: its transform; path: its
// Path2D, or "arc" with m moving and sizing a unit circle, or "rect" with
// m.rect), and takes in those of a canvas drawn on it, where they land.
function Recorder(width = 300, height = 150) {
  const c = { width, height, shapes: [] };
  let m = [1, 0, 0, 1, 0, 0], arc = null;
  const stack = [];
  const ctx = {
    canvas: c, fillStyle: "#000", strokeStyle: "#000", globalAlpha: 1, lineWidth: 1, filter: "none", font: "10px sans-serif", letterSpacing: "0px",
    globalCompositeOperation: "source-over", shadowColor: "rgba(0,0,0,0)", shadowBlur: 0, shadowOffsetX: 0, shadowOffsetY: 0,
    getContextAttributes: () => ({ willReadFrequently: false }),
    matrix: () => m,
    save() { stack.push([m, ctx.globalAlpha, ctx.fillStyle, ctx.strokeStyle, ctx.lineWidth, ctx.globalCompositeOperation]); },
    restore() { if (stack.length) [m, ctx.globalAlpha, ctx.fillStyle, ctx.strokeStyle, ctx.lineWidth, ctx.globalCompositeOperation] = stack.pop(); },
    setTransform(a, b, cc, d, e, f) { m = [a, b, cc, d, e, f]; },
    clearRect(x, y, w, h) { if (x <= 0 && y <= 0 && x + w >= 0 && y + h >= 0) c.shapes = []; },
    beginPath() { arc = null; },
    arc(x, y, r) { arc = [m[0] * r, m[1] * r, m[2] * r, m[3] * r, m[0] * x + m[2] * y + m[4], m[1] * x + m[3] * y + m[5]]; },
    fill(path) { c.shapes.push({ style: ctx.fillStyle, alpha: ctx.globalAlpha, m: path ? m : arc, path: path || "arc" }); },
    stroke(path) { c.shapes.push({ style: ctx.strokeStyle, alpha: ctx.globalAlpha, m: path ? m : arc, path: path || "arc", width: ctx.lineWidth }); },
    fillRect(x, y, w, h) { const s = { style: ctx.fillStyle, alpha: ctx.globalAlpha, m, path: "rect", rect: [x, y, w, h] }; c.shapes.push(s); },
    strokeRect(x, y, w, h) { c.shapes.push({ style: ctx.strokeStyle, alpha: ctx.globalAlpha, m, path: "rect", rect: [x, y, w, h], width: ctx.lineWidth }); },
    fillText(s, x, y) { c.shapes.push({ style: ctx.fillStyle, alpha: ctx.globalAlpha, m, path: "text", text: s, at: [x, y] }); },
    strokeText(s, x, y) { c.shapes.push({ style: ctx.strokeStyle, alpha: ctx.globalAlpha, m, path: "text", text: s, at: [x, y] }); },
    drawImage(src, sx, sy, sw, sh, dx, dy) {
      if (!src.shapes) return;
      for (const s of [...src.shapes]) { // (a glow draws a canvas on itself)
        const q = s.m;
        c.shapes.push({ ...s, alpha: s.alpha * ctx.globalAlpha, m: [q[0], q[1], q[2], q[3], q[4] + dx - sx, q[5] + dy - sy] });
      }
    },
    clip() {}, putImageData() {}, createPattern: () => ({}), createLinearGradient: () => ({ addColorStop() {} }), createRadialGradient: () => ({ addColorStop() {} }),
    measureText: (s) => measured(s, ctx.font, ctx.letterSpacing),
    getImageData: (x, y, w, h) => ({ data: new Uint8ClampedArray(w * h * 4).fill(/blur/.test(ctx.filter) ? 255 : 0), width: w, height: h }),
    createImageData: (w, h) => ({ data: new Uint8ClampedArray(w * h * 4), width: w, height: h }),
    isPointInPath: (path, x, y, rule) => inside(path, ...back(m, x, y), rule),
    isPointInStroke: (path, x, y) => onLine(path, ...back(m, x, y), ctx.lineWidth),
  };
  c.getContext = () => ctx;
  return c;
}

// A photo that is there as soon as it is asked for (photo-check.js has slower ones).
class Image {
  constructor() { this.kind = "photo"; this.width = 80; this.height = 40; }
  addEventListener() {}
  set src(url) { this.onload(); }
}

// A page with paint.js (as edit has it, and check.js) in it, its canvases made by make, its fonts (document.fonts) if any.
function load(paint, check, make = Canvas, fonts = undefined, edit = (code) => code) {
  const sandbox = { Path2D, Image, document: { createElement: () => make(), fonts } };
  sandbox.window = sandbox;
  vm.createContext(sandbox);
  vm.runInContext(edit(fs.readFileSync(paint, "utf8")), sandbox);
  if (check) vm.runInContext(fs.readFileSync(check, "utf8"), sandbox);
  return sandbox;
}

// paint.js with no words on layers of their own: all that move lean, however few they are.
function leaning(code) {
  if (!code.includes("var FEW = 8;")) throw new Error("no FEW in paint.js");
  return code.replace("var FEW = 8;", "var FEW = 0;");
}

module.exports = { Canvas, Recorder, Path2D, load, leaning, record, inside, onLine };

// --- toggles (DESIGN.md section 16, "トグル"): a toggle's parts go round
// while it is on; switched off (halt: its seconds then), each finishes its
// own loop, q = (v < ceil(h / every - 1e-9) * every ? v : 0) - L, and rests.
//
//   node test/web/paint-check.js --toggles lib/asobi/web/paint.js lib/asobi/web/check.js REELS.json
//
// switches toggles by seeded random presses, as a player would (a press
// while the parts finish is kept, and starts them again where they end; a
// second one takes it back), and draws a frame at 60 fps and at each press
// and end: "formula", a click's toggle over two orbits, a bounce and a
// frames node of other everys, delays and laters (made here), each part
// where the formula puts it at each frame of 1,000 presses; and each reel
// of REELS.json ({ name: { reel, speed } }, Ruby's one_by_one and trail
// under a toggle), each shape moving no faster than speed (view units a
// second) from frame to frame, back where it was before the first press
// once at rest; and "crowd", 300 toggles around the holes of a frames
// table (one in each frame at its own place) over 50,000 everys, prepared
// in time with 200,000 everys at most. Prints a JSON object of the answers.
// test/paint_test.rb checks it.

// A seeded random number in [0, 1).
function seeded(seed) {
  return () => (seed = (seed * 48271) % 2147483647) / 2147483647;
}

// The press times, the times all the parts are done (stops) and the drive
// and halt at time t of a player with one toggle over parts of these
// everys: [presses, stops, at(t) -> [drive, halt]], t rising. Some presses
// switch off when a part's loop ends, or just about then; done, the toggle
// is driven on for up to half a second more before it rests (a player a
// little late: the parts rest by the formula all the same).
function player(everys, count, random) {
  const presses = [], stops = [];
  let s = 0, h = Infinity, on = false, kept = false, t = 0, i = 0;
  const end = () => Math.max(...everys.map((e) => Math.ceil(h / e - 1e-9) * e));
  const stop = () => { stops.push(s + end()); [s, h, on, kept] = kept ? [s + end(), Infinity, true, false] : [s, h, false, false]; };
  for (let k = 0; k < count; k++) {
    const e = everys[Math.floor(random() * everys.length)], r = random();
    if (r < 0.15 && on && h === Infinity) t = s + Math.ceil((t - s) / e + 1) * e + [0, 1e-10, -1e-10, 1e-12][Math.floor(random() * 4)];
    else t += r < 0.3 ? random() * 0.2 : random() * 4;
    presses.push(t);
    // the state just after this press (time only rises), to place the next one
    while (on && h !== Infinity && t >= s + end()) stop();
    if (!on) [on, s, h] = [true, t, Infinity];
    else if (h === Infinity) h = t - s;
    else kept = !kept;
  }
  while (on && h !== Infinity) stop();
  s = 0; h = Infinity; on = kept = false; i = 0;
  let late = null, j = 0;
  return [presses, stops, (now) => {
    for (;;) {
      const next = i < presses.length ? presses[i] : Infinity, stop = on && h !== Infinity ? s + end() : Infinity;
      if (stop <= now && stop <= next) {
        if (!kept) late = [s, h, stop + (j * 7919 % 500) / 1000];
        j++;
        [s, h, on, kept] = kept ? [stop, Infinity, true, false] : [s, h, false, false];
      } else if (next <= now) {
        i++;
        late = null;
        if (!on) [on, s, h] = [true, next, Infinity];
        else if (h === Infinity) h = next - s;
        else kept = !kept;
      } else break;
    }
    return on ? [now - s, h] : late && now < late[2] ? [now - late[0], late[1]] : [0, Infinity];
  }];
}

// Times to draw at: 60 fps up to the last press and the parts' rest after
// it, and each press and stop (and just before and after them).
function moments(presses, stops, everys) {
  const out = [], last = presses[presses.length - 1] + 2 * Math.max(...everys) + 1;
  for (let f = 0; f / 60 <= last; f++) out.push(f / 60);
  for (const t of presses.concat(stops)) out.push(t - 1e-9, t, t + 1e-9);
  return [...new Set(out)].sort((a, b) => a - b);
}

function toggles(paintJs, checkJs, file) {
  const sandbox = load(paintJs, checkJs, Recorder);
  const { AsobiPaint, AsobiCheck } = sandbox;
  const parse = vm.runInContext("JSON.parse", sandbox);
  const prepare = (reel) => AsobiPaint.prepare(AsobiCheck.reel(parse(JSON.stringify(reel)))); // as the player does
  const centres = (picture, W, H, drive, halt) => {
    const c = Recorder(W, H), k = AsobiPaint.fit(picture.view, W, H);
    picture.draw(c.getContext("2d"), W, H, { t: 0, drive: [drive], halt: Float64Array.of(halt) });
    return c.shapes.filter((s) => s.path === "arc").map((s) => [(s.m[4] - k[1]) / k[0], (s.m[5] - k[2]) / k[0]]);
  };
  const out = {};

  // formula: each part where the formula puts it
  const word = (is, fields, room) => ["word", { is, ...fields }, ["draw", 0, 0], room];
  const reel = {
    asobi: "canvas", v: 1, view: [-100, -50, 200, 100], background: [255, 255, 255, 1], fps: 60, colors: [[0, 0, 0, 1]], gradients: [],
    looks: [{ fill: 0 }], shapes: [["circle", 2]], fonts: [], shared: [],
    frames: [[[["move", 0, 0, ["draw", 0, 0]]], [["move", 0, -5, ["draw", 0, 0]]], [["move", 0, -10, ["draw", 0, 0]]]]],
    scene: ["react", { turn: "click", toggle: true }, ["group", [
      ["move", -60, 0, word("orbit", { every: 2, radius: 20 }, [-22, -22, 44, 44])],
      ["move", -20, 0, word("bounce", { every: 1.5, delay: 0.25, height: 10 }, [-2, -12, 4, 14])],
      ["move", 20, 0, ["later", 0.4, word("orbit", { every: 0.7, radius: 10 }, [-12, -12, 24, 24])]],
      ["move", 60, 0, ["frames", 0, 1.2, 0, [-2, -12, 4, 14]]]]]],
    code: null, error: null
  };
  const phase = (q, delay, every) => { let x = (q - delay) / every; x -= Math.floor(x); return x >= 1e-9 && x <= 1 - 1e-9 ? x : 0; };
  const cut = (v, h, e) => (v < Math.ceil(h / e - 1e-9) * e ? v : 0);
  const orbit = (x, r, u) => { const s = 360 * u * Math.PI / 180; return [x + r * Math.sin(s), -r * Math.cos(s)]; };
  const expected = (v, h) => {
    const u = [phase(cut(v, h, 2), 0, 2), phase(cut(v, h, 1.5), 0.25, 1.5), phase(cut(v, h, 0.7) - 0.4, 0, 0.7), phase(cut(v, h, 1.2), 0, 1.2)];
    return [orbit(-60, 20, u[0]), [-20, -10 * 4 * u[1] * (1 - u[1])], orbit(20, 10, u[2]), [60, -5 * Math.min(Math.floor(u[3] * 3 + 1e-6), 2)]];
  };
  const speeds = [2 * Math.PI * 20 / 2, 4 * 10 / 1.5, 2 * Math.PI * 10 / 0.7]; // the words' fastest, view units a second
  {
    const picture = prepare(reel), everys = [2, 1.5, 0.7, 1.2];
    const [presses, stops, at] = player(everys, 1000, seeded(20261213));
    const o = out.formula = { presses: presses.length, stops: stops.length, frames: 0, wrong: [], worst: 0, fastest: 0, rests: 0, late: 0,
      everys: picture.reacts[0].everys };
    let before = null, last = -1;
    for (const t of moments(presses, stops, everys)) {
      const [v, h] = at(t), got = centres(picture, 200, 100, v, h), want = expected(v, h);
      o.frames++;
      if (v === 0) o.rests++;
      else if (everys.every((e) => v >= Math.ceil(h / e - 1e-9) * e)) o.late++; // done, still driven
      got.forEach((p, i) => {
        const d = Math.hypot(p[0] - want[i][0], p[1] - want[i][1]);
        o.worst = Math.max(o.worst, d);
        if (d > 1e-6 && o.wrong.length < 5) o.wrong.push({ t, v, h, part: i, got: p, want: want[i] });
      });
      if (got.length !== 4 && o.wrong.length < 5) o.wrong.push({ t, shapes: got.length });
      if (before && Math.abs(t - last - 1 / 60) < 1e-9) { // a frame after the last: each word no faster than it goes
        for (let i = 0; i < 3; i++) o.fastest = Math.max(o.fastest, Math.hypot(got[i][0] - before[i][0], got[i][1] - before[i][1]) * 60 / speeds[i]);
      }
      if (Math.abs(t * 60 - Math.round(t * 60)) < 1e-9) [before, last] = [got, t];
    }
  }

  // Ruby's reels: continuous, and at rest as before the first press
  const reels = JSON.parse(fs.readFileSync(file, "utf8"));
  for (const [name, { reel, speed }] of Object.entries(reels)) {
    const picture = prepare(reel), everys = picture.reacts[0].everys;
    const [presses, stops, at] = player(everys, 200, seeded(name.length * 7919));
    const o = out[name] = { presses: presses.length, stops: stops.length, frames: 0, fastest: 0, everys, shapes: 0, restAsBefore: true,
      late: 0, shifted: false };
    let first = null, before = null;
    for (let f = 0; f / 60 <= presses[presses.length - 1] + 2 * Math.max(...everys) + 1; f++) {
      const [v, h] = at(f / 60), got = centres(picture, 400, 300, v, h);
      o.frames++;
      first ||= got;
      o.shapes = got.length;
      if (before) got.forEach((p, i) => { o.fastest = Math.max(o.fastest, Math.hypot(p[0] - before[i][0], p[1] - before[i][1]) * 60 / speed); });
      const done = v === 0 || everys.every((e) => v >= Math.ceil(h / e - 1e-9) * e);
      if (done && got.some((p, i) => Math.hypot(p[0] - first[i][0], p[1] - first[i][1]) > 1e-9)) o.restAsBefore = false;
      if (done && v > 0) o.late++;
      before = got;
    }
    o.shifted = new Set(first.map((p) => p[1].toFixed(6))).size > 1; // the copies at rest not all at one height: each where it was
  }

  // crowd: everys enough for 15,000,000 if each toggle had them all
  {
    const toggle = { turn: "click", toggle: true }, n = 300, m = 50000;
    const frames = Array.from({ length: n }, (_, i) => Array.from({ length: i + 1 }, (_, k) => ["react", toggle, k === i ? ["hole"] : ["draw", 0, 0]]));
    const words = Array.from({ length: m }, (_, i) => word("spin", { every: 1 + i / m }, [0, 0, 1, 1]));
    const crowd = { ...reel, frames: [frames], scene: ["frames", 0, 1, 0, [0, 0, 1, 1], ["group", words]] };
    const checked = AsobiCheck.reel(parse(JSON.stringify(crowd))), t0 = process.hrtime.bigint(), picture = AsobiPaint.prepare(checked);
    out.crowd = { ms: Number(process.hrtime.bigint() - t0) / 1e6, toggles: picture.reacts.length,
      everys: picture.reacts.reduce((sum, r) => sum + r.everys.length, 0), longest: Math.max(...picture.reacts.map((r) => r.length)) };
  }
  return out;
}

// --- still letters (DESIGN.md section 18): a picture of many letters, each
// at an angle of its own, copies those that stay from a sheet.
//
//   node test/web/paint-check.js --letters lib/asobi/web/paint.js lib/asobi/web/check.js CASES.json
//
// CASES.json: { name: { reels: [reel, ...], steps: [step, ...], round } }. A
// step draws reel "of" (0) on canvas "on" (0) at "size", "t" and "drive";
// before that, do: "hit" asks for a hit, "font" brings another font (letters
// wider, lines higher) and says so, "lost" takes the GPU away (each canvas
// there is empty and stays so) and "back" gives it back, each said to the
// canvases that ask, "text" puts another text in the picture's tables from
// there on (a new array for its shape: what drops all that is kept of it).
// round: a font under 8 pixels has whole widths, as in some browsers. Prints
// for each case how many sheets were made, and for each step the words then on
// the canvas, how many of them were copied, how many were put on a sheet, and
// whether the canvas holds what a picture that never drew before draws there
// (and each copy was one whole letter and nothing else, where a sheet can copy
// to), or, itself without the GPU, nothing.
function letters(paintJs, checkJs, file) {
  const SIDE = 2048, page = [], arrived = [], fonts = { addEventListener: (type, f) => { if (type === "loadingdone") arrived.push(f); } };
  let face = 0, round = false, now = {};
  const measure = (text, { font, textAlign: align, letterSpacing }) => {
    const size = parseFloat(/\S+(?=px)/.exec(font)), wide = text.length * (size * (0.5 + 0.05 * face) + parseFloat(letterSpacing)), width = round && size < 8 ? Math.round(wide) : wide;
    const left = align === "left" ? 0 : align === "right" ? width : width / 2;
    return { width, fontBoundingBoxAscent: (0.9 + 0.1 * face) * size, fontBoundingBoxDescent: 0.25 * size, actualBoundingBoxLeft: left - 0.05 * size,
      actualBoundingBoxRight: width - left - 0.05 * size, actualBoundingBoxAscent: 0.7 * size, actualBoundingBoxDescent: 0.2 * size };
  };
  // A Recorder whose words keep their font and the box of their ink, and which copies of a sheet only what lies in the part copied.
  const make = (list) => {
    const c = Recorder(), ctx = c.getContext();
    list.push(c);
    ctx.measureText = (text) => measure(text, ctx);
    const clear = ctx.clearRect;
    ctx.clearRect = (x, y, w, h) => { clear(x, y, w, h); if (w === SIDE + 1 && h === SIDE + 1) now.sheets++; }; // (a layer is cleared a pixel past its size)
    for (const name of ["fillText", "strokeText"]) {
      const draw = ctx[name];
      ctx[name] = (text, x, y) => {
        draw(text, x, y);
        const s = c.shapes[c.shapes.length - 1], m = s.m, q = measure(text, ctx), xs = [], ys = [];
        for (const u of [x - q.actualBoundingBoxLeft, x + q.actualBoundingBoxRight]) for (const v of [y - q.actualBoundingBoxAscent, y + q.actualBoundingBoxDescent]) {
          xs.push(m[0] * u + m[2] * v + m[4]); ys.push(m[1] * u + m[3] * v + m[5]);
        }
        Object.assign(s, { font: ctx.font, spacing: ctx.letterSpacing, align: ctx.textAlign, face, line: name === "strokeText", box: [Math.min(...xs), Math.min(...ys), Math.max(...xs), Math.max(...ys)] });
        if (c.width >= SIDE) now.kept++;
      };
    }
    ctx.drawImage = (src, sx, sy, sw, sh, dx, dy) => {
      const sheet = src.width >= SIDE, x = dx - sx, y = dy - sy;
      let found = 0;
      for (const s of [...src.shapes]) {
        const b = s.box, m = s.m;
        if (sheet) {
          if (b[2] <= sx || b[0] >= sx + sw || b[3] <= sy || b[1] >= sy + sh) continue;
          found += b[0] >= sx + 1 && b[1] >= sy + 1 && b[2] <= sx + sw - 1 && b[3] <= sy + sh - 1 ? 1 : NaN; // whole, and a pixel around it
        }
        c.shapes.push({ ...s, alpha: s.alpha * ctx.globalAlpha, m: [m[0], m[1], m[2], m[3], m[4] + x, m[5] + y], box: b && [b[0] + x, b[1] + y, b[2] + x, b[3] + y] });
      }
      if (sheet) { now.copied++; if (found !== 1 || sx < 0 || sy < 0 || sx + sw > SIDE || sy + sh > SIDE || `${ctx.matrix()}` !== "1,0,0,1,0,0" || dx % 1 || dy % 1) now.torn++; }
    };
    return c;
  };
  const alike = (s, r) => ["style", "text", "font", "spacing", "align", "face", "line"].every((k) => `${s[k]}` === `${r[k]}`) && typeof s.path === typeof r.path && `${s.at || s.rect}` === `${r.at || r.rect}` &&
    Math.abs(s.alpha - r.alpha) < 1e-9 && s.m.every((v, i) => Math.abs(v - r.m[i]) < 1e-6);
  const live = load(paintJs, checkJs, () => make(page), fonts), other = load(paintJs, checkJs, () => make([])), out = {};
  const prepare = (box, reel) => box.AsobiPaint.prepare(box.AsobiCheck.reel(vm.runInContext("JSON.parse", box)(JSON.stringify(reel))));
  for (const [name, { reels, steps, round: whole }] of Object.entries(JSON.parse(fs.readFileSync(file, "utf8")))) {
    const pictures = reels.map((reel) => prepare(live, reel)), canvases = [];
    let sheets = 0;
    round = !!whole;
    out[name] = { steps: steps.map((step) => {
      const { of = 0, on = 0, size = [800, 600], t = 0, drive } = step, c = canvases[on] ||= make(page), fresh = make([]);
      if (step.do === "hit") pictures[of].hit(size[0] / 2, size[1] / 2);
      if (step.do === "font") { face++; arrived.forEach((f) => f({ type: "loadingdone" })); }
      if (step.do === "text") {
        for (const list of [pictures[of].shapes, reels[of].shapes]) list.forEach((sh, i) => { if (sh[0] === "text") list[i] = [sh[0], "xy", ...sh.slice(2)]; });
        pictures[of].words = [];
      }
      if (step.do === "lost" || step.do === "back") for (const x of page) {
        x.lost = step.do === "lost";
        x.shapes = [];
        const say = x.lost ? x.oncontextlost : x.oncontextrestored;
        if (say) say({ type: x.lost ? "contextlost" : "contextrestored" });
      }
      [c.width, c.height] = [fresh.width, fresh.height] = size;
      const mine = now = { copied: 0, torn: 0, kept: 0, sheets: 0 };
      pictures[of].draw(c.getContext(), ...size, { t, drive });
      for (const x of page) if (x.lost) x.shapes = [];
      now = { copied: 0, torn: 0, kept: 0, sheets: 0 };
      prepare(other, reels[of]).draw(fresh.getContext(), ...size, { t, drive });
      if (now.copied || now.kept || now.sheets) throw new Error(`${name}: a first draw copies nothing`);
      sheets += mine.sheets;
      return { words: c.shapes.filter((s) => s.path === "text").length, copied: mine.copied, kept: mine.kept,
        same: c.lost ? !c.shapes.length : !mine.torn && c.shapes.length === fresh.shapes.length && c.shapes.every((s, i) => alike(s, fresh.shapes[i])) };
    }), sheets };
  }
  return out;
}

if (require.main === module && process.argv[2] === "--toggles") {
  process.stdout.write(JSON.stringify(toggles(process.argv[3], process.argv[4], process.argv[5])));
} else if (require.main === module && process.argv[2] === "--letters") {
  process.stdout.write(JSON.stringify(letters(process.argv[3], process.argv[4], process.argv[5])));
} else if (require.main === module) {
  const sandbox = load(process.argv[2], process.argv[4]);
  const { AsobiPaint, AsobiCheck } = sandbox;
  const out = {};
  for (const c of JSON.parse(fs.readFileSync(process.argv[3], "utf8"))) {
    const main = Canvas();
    main.width = c.width; main.height = c.height;
    log = [];
    const result = { fit: AsobiPaint.fit(c.reel.view, c.width, c.height) };
    let picture = null;
    try {
      if (c.check) c.reel = AsobiCheck.reel(vm.runInContext("JSON.parse", sandbox)(JSON.stringify(c.reel))); // a reel of the page's own
      picture = AsobiPaint.prepare(c.reel);
      picture.draw(main.getContext("2d"), c.width, c.height, c.options || {});
      const made = canvases;
      log = [];
      picture.draw(main.getContext("2d"), c.width, c.height, c.options || {});
      result.newCanvases = canvases - made; // layers come from the pool
    } catch (e) {
      result.error = String(e && e.stack || e);
    }
    const calls = (name) => log.filter((e) => e[1] === name);
    result.count = {};
    for (const e of log) result.count[e[1]] = (result.count[e[1]] || 0) + 1;
    result.filters = calls("=filter").map((e) => e[2]).filter((v) => v !== "none");
    result.shadows = calls("shadow").map((e) => e.slice(2));
    result.fonts = calls("=font").map((e) => e[2]);
    result.styles = calls("=fillStyle").map((e) => e[2]);
    result.texts = calls("fillText").concat(calls("strokeText")).map((e) => e[2]);
    // Each words' transform, the y they were put at, how far their baseline is down the canvas they
    // are drawn on, and how far that canvas goes to the main one (null: drawn there).
    const at = {};
    result.words = log.flatMap((e, i) => {
      if (e[1] === "setTransform") at[e[0]] = e.slice(2);
      if (e[1] !== "fillText") return [];
      const m = at[e[0]], copy = e[0] !== main.id && log.slice(i).find((x) => x[1] === "drawImage" && x[2] === `canvas${e[0]}`);
      return [[e[2], m, e[4], m[1] * e[3] + m[3] * e[4] + m[5], copy ? copy.slice(7, 9) : null]];
    });
    result.ops = [...new Set(calls("=globalCompositeOperation").map((e) => e[2]))];
    result.layers = new Set(log.map((e) => e[0])).size - 1;
    result.clips = calls("clip").length;
    // The background: the first rectangle filled on the canvas itself ([] when none).
    result.background = (log.find((e) => e[0] === main.id && e[1] === "fillRect") || []).slice(2);
    result.pixels = calls("putImageData").length;
    result.arcs = calls("arc").filter((e) => e[0] === main.id).map((e) => e.slice(2, 5));
    result.alphas = calls("=globalAlpha").map((e) => e[2]);
    // The largest layer cleared for use (from its corner): [width, height].
    result.biggest = calls("clearRect").filter((e) => e[0] !== main.id && !e[2] && !e[3]).reduce((m, e) => [Math.max(m[0], e[4] - 1), Math.max(m[1], e[5] - 1)], [0, 0]); // (cleared a pixel past its size)
    if (c.hits && picture && !result.error) {
      try {
        result.hits = c.hits.map(([x, y]) => Array.from(picture.hit(x, y)));
        result.moving = picture.moving;
        result.reacts = JSON.parse(JSON.stringify(picture.reacts.map(({ is, ...react }) => react))); // is: what each moves, for the player (site_test.rb)
      } catch (e) {
        result.error = String(e && e.stack || e);
      }
    }
    out[c.name] = result;
  }
  process.stdout.write(JSON.stringify(out));
}
