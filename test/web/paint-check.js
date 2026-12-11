// Draws Canvas reels with the browser painter (lib/asobi/web/paint.js) in
// plain Node, on fake canvases that write down what is asked of them.
//
//   node test/web/paint-check.js lib/asobi/web/paint.js cases.json [lib/asobi/web/check.js]
//
// cases.json: [{ name, reel, width, height, options, check }]. A case with
// check goes through AsobiCheck.reel first, as the player's reels do. Each is
// drawn twice (ctx.filter blurs here); prints a JSON object with, for each
// name, what the second draw asked for (or the error). test/paint_test.rb
// checks it.
"use strict";
const fs = require("fs");
const vm = require("vm");

let canvases = 0, log = [];
const plain = (v) => (v && v.id !== undefined ? `canvas${v.id}` : v && v.kind ? v.kind : v);

// A canvas whose 2D context keeps its state in plain fields and logs every
// call and every field set as [canvas id, name, ...arguments].
function Canvas() {
  const id = canvases++, state = { filter: "none", font: "10px sans-serif", shadowColor: "rgba(0,0,0,0)", shadowOffsetX: 0, shadowOffsetY: 0, shadowBlur: 0 };
  const ctx = {
    getContextAttributes: () => ({ willReadFrequently: false }),
    measureText: (s) => { const size = parseFloat(state.font); return { width: s.length * size / 2, fontBoundingBoxAscent: 0.9 * size, fontBoundingBoxDescent: 0.25 * size }; },
    // A dot drawn blurred shows next to itself only where filters blur.
    getImageData: (x, y, w, h) => ({ data: new Uint8ClampedArray(w * h * 4).fill(/blur/.test(state.filter) ? 255 : 0), width: w, height: h }),
    createImageData: (w, h) => ({ data: new Uint8ClampedArray(w * h * 4), width: w, height: h }),
    createLinearGradient: (...a) => ({ kind: "linear:" + a.join(","), addColorStop() {} }),
    createRadialGradient: (...a) => ({ kind: "radial:" + a.join(","), addColorStop() {} }),
    createPattern: () => ({ kind: "pattern" }),
  };
  for (const m of ["save", "restore", "setTransform", "fill", "stroke", "fillRect", "strokeRect", "clearRect", "beginPath", "arc",
    "fillText", "strokeText", "drawImage", "clip", "putImageData"]) {
    ctx[m] = (...args) => {
      log.push([id, m, ...args.map(plain)]);
      if (m === "drawImage" && state.shadowColor !== "rgba(0,0,0,0)") {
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

class Path2D {
  constructor() { this.kind = "path"; }
  arc() {} ellipse() {} rect() {} moveTo() {} lineTo() {} bezierCurveTo() {} quadraticCurveTo() {} closePath() {}
}

const sandbox = { Path2D, document: { createElement: () => Canvas() } };
sandbox.window = sandbox;
vm.createContext(sandbox);
vm.runInContext(fs.readFileSync(process.argv[2], "utf8"), sandbox);
if (process.argv[4]) vm.runInContext(fs.readFileSync(process.argv[4], "utf8"), sandbox);
const { AsobiPaint, AsobiCheck } = sandbox;

const out = {};
for (const c of JSON.parse(fs.readFileSync(process.argv[3], "utf8"))) {
  const main = Canvas();
  main.width = c.width; main.height = c.height;
  log = [];
  const result = { fit: AsobiPaint.fit(c.reel.view, c.width, c.height) };
  try {
    if (c.check) c.reel = AsobiCheck.reel(vm.runInContext("JSON.parse", sandbox)(JSON.stringify(c.reel))); // a reel of the page's own
    const picture = AsobiPaint.prepare(c.reel);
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
  // The largest layer cleared for use (from its corner): [width, height].
  result.biggest = calls("clearRect").filter((e) => e[0] !== main.id && !e[2] && !e[3]).reduce((m, e) => [Math.max(m[0], e[4]), Math.max(m[1], e[5])], [0, 0]);
  out[c.name] = result;
}
process.stdout.write(JSON.stringify(out));
