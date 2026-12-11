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
// Recorder() a quicker canvas that keeps each shape it is asked to draw.
"use strict";
const fs = require("fs");
const vm = require("vm");

let canvases = 0, log = [];
const plain = (v) => (v && v.id !== undefined ? `canvas${v.id}` : v && v.kind ? v.kind : v);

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
  const id = canvases++, state = { filter: "none", font: "10px sans-serif", shadowColor: "rgba(0,0,0,0)", shadowOffsetX: 0, shadowOffsetY: 0, shadowBlur: 0, lineWidth: 1 };
  let m = [1, 0, 0, 1, 0, 0];
  const ctx = {
    getContextAttributes: () => ({ willReadFrequently: false }),
    measureText: (s) => { const size = parseFloat(state.font); return { width: s.length * size / 2, fontBoundingBoxAscent: 0.9 * size, fontBoundingBoxDescent: 0.25 * size }; },
    // A dot drawn blurred shows next to itself only where filters blur.
    getImageData: (x, y, w, h) => ({ data: new Uint8ClampedArray(w * h * 4).fill(/blur/.test(state.filter) ? 255 : 0), width: w, height: h }),
    createImageData: (w, h) => ({ data: new Uint8ClampedArray(w * h * 4), width: w, height: h }),
    createLinearGradient: (...a) => ({ kind: "linear:" + a.join(","), addColorStop() {} }),
    createRadialGradient: (...a) => ({ kind: "radial:" + a.join(","), addColorStop() {} }),
    createPattern: () => ({ kind: "pattern" }),
    isPointInPath: (path, x, y, rule) => inside(path, ...back(m, x, y), rule),
    isPointInStroke: (path, x, y) => onLine(path, ...back(m, x, y), state.lineWidth),
  };
  for (const name of ["save", "restore", "setTransform", "fill", "stroke", "fillRect", "strokeRect", "clearRect", "beginPath", "arc",
    "fillText", "strokeText", "drawImage", "clip", "putImageData"]) {
    ctx[name] = (...args) => {
      log.push([id, name, ...args.map(plain)]);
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
  return { id, width: 300, height: 150, getContext: () => proxy };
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
    canvas: c, fillStyle: "#000", strokeStyle: "#000", globalAlpha: 1, lineWidth: 1, filter: "none", font: "10px sans-serif",
    globalCompositeOperation: "source-over", shadowColor: "rgba(0,0,0,0)", shadowBlur: 0, shadowOffsetX: 0, shadowOffsetY: 0,
    getContextAttributes: () => ({ willReadFrequently: false }),
    save() { stack.push([m, ctx.globalAlpha, ctx.fillStyle, ctx.strokeStyle, ctx.lineWidth]); },
    restore() { if (stack.length) [m, ctx.globalAlpha, ctx.fillStyle, ctx.strokeStyle, ctx.lineWidth] = stack.pop(); },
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
      for (const s of src.shapes) {
        const q = s.m;
        c.shapes.push({ ...s, alpha: s.alpha * ctx.globalAlpha, m: [q[0], q[1], q[2], q[3], q[4] + dx - sx, q[5] + dy - sy] });
      }
    },
    clip() {}, putImageData() {}, createPattern: () => ({}), createLinearGradient: () => ({ addColorStop() {} }), createRadialGradient: () => ({ addColorStop() {} }),
    measureText: (s) => { const size = parseFloat(ctx.font); return { width: s.length * size / 2, fontBoundingBoxAscent: 0.9 * size, fontBoundingBoxDescent: 0.25 * size }; },
    getImageData: (x, y, w, h) => ({ data: new Uint8ClampedArray(w * h * 4).fill(/blur/.test(ctx.filter) ? 255 : 0), width: w, height: h }),
    createImageData: (w, h) => ({ data: new Uint8ClampedArray(w * h * 4), width: w, height: h }),
    isPointInPath: (path, x, y, rule) => inside(path, ...back(m, x, y), rule),
    isPointInStroke: (path, x, y) => onLine(path, ...back(m, x, y), ctx.lineWidth),
  };
  c.getContext = () => ctx;
  return c;
}

// A page with paint.js (and check.js) in it, its canvases made by make.
function load(paint, check, make = Canvas) {
  const sandbox = { Path2D, document: { createElement: () => make() } };
  sandbox.window = sandbox;
  vm.createContext(sandbox);
  vm.runInContext(fs.readFileSync(paint, "utf8"), sandbox);
  if (check) vm.runInContext(fs.readFileSync(check, "utf8"), sandbox);
  return sandbox;
}

module.exports = { Canvas, Recorder, Path2D, load, inside, onLine };

if (require.main === module) {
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
    result.ops = [...new Set(calls("=globalCompositeOperation").map((e) => e[2]))];
    result.layers = new Set(log.map((e) => e[0])).size - 1;
    result.clips = calls("clip").length;
    // The background: the first rectangle filled on the canvas itself ([] when none).
    result.background = (log.find((e) => e[0] === main.id && e[1] === "fillRect") || []).slice(2);
    result.pixels = calls("putImageData").length;
    result.arcs = calls("arc").filter((e) => e[0] === main.id).map((e) => e.slice(2, 5));
    result.alphas = calls("=globalAlpha").map((e) => e[2]);
    // The largest layer cleared for use (from its corner): [width, height].
    result.biggest = calls("clearRect").filter((e) => e[0] !== main.id && !e[2] && !e[3]).reduce((m, e) => [Math.max(m[0], e[4]), Math.max(m[1], e[5])], [0, 0]);
    if (c.hits && picture && !result.error) {
      try {
        result.hits = c.hits.map(([x, y]) => Array.from(picture.hit(x, y)));
        result.moving = picture.moving;
        result.reacts = JSON.parse(JSON.stringify(picture.reacts));
      } catch (e) {
        result.error = String(e && e.stack || e);
      }
    }
    out[c.name] = result;
  }
  process.stdout.write(JSON.stringify(out));
}
