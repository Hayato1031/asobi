// Every reel check.js accepts paints safely: through AsobiPaint.prepare and
// draw on strict fake canvases, in plain Node.
//
//   node test/web/paint-safe.js lib/asobi/web/paint.js lib/asobi/web/check.js DIR [MORE_DIR...]
//
// DIR holds cases.jsonl and moving.jsonl (reels broken at random,
// test/web/canvas-fuzz.rb and test/canvas_check_test.rb), and good/*.json and
// bases/*.json (reels asobi made, and moving reels by hand); each MORE_DIR
// holds more reels, *.canvas.json. A broken reel that AsobiCheck.reel refuses
// is only counted (any other refused is a failure); one it accepts is drawn at
// 640 x 400 and 1 x 1, with and without filter: false, with and without
// grain, once at the clock's start and then at 10⁶ seconds with each react
// driven (a moving one, with reacts or on the clock, at more times), then hit
// at a few points. Each draw must throw nothing, pass only finite numbers to
// the context, make layers (canvases other than the main one) of finite whole
// sizes no bigger than the canvas grown by a quarter of its longer side each
// way (and no more of them than 16 canvases' pixels can hold; and one sheet
// of 2,048 x 2,048 for still letters), keep photos (3,000 x 2,000, there at
// once) no bigger than that either, and shadows and blurs at most the
// canvas diagonal; each hit answers react numbers.
// Prints { accepted, refused, draws, moving, sheets, failures: [[source, message]], ms }.
"use strict";
const fs = require("fs");
const path = require("path");
const vm = require("vm");

const [paintJs, checkJs, dir, ...more] = process.argv.slice(2);
const SIZES = [[640, 400], [1, 1]];
let canvases = [], problem = null, main = null;
const bad = (m) => { problem = problem || m; };
const num = (v, what) => { if (typeof v === "number" && !Number.isFinite(v)) bad(`${what}: ${v}`); };

function Canvas() {
  const self = { width: 300, height: 150, id: canvases.length, layer: true, clears: [] };
  canvases.push(self);
  const state = { filter: "none", font: "10px sans-serif", shadowColor: "rgba(0,0,0,0)", shadowOffsetX: 0, shadowOffsetY: 0 };
  const ctx = {
    canvas: self,
    getContextAttributes: () => ({ willReadFrequently: false }),
    measureText: (s) => { const size = parseFloat(state.font) || 10; return { width: s.length * size / 2, fontBoundingBoxAscent: 0.9 * size, fontBoundingBoxDescent: 0.25 * size,
      actualBoundingBoxLeft: s.length * size / 4, actualBoundingBoxRight: s.length * size / 4, actualBoundingBoxAscent: 0.8 * size, actualBoundingBoxDescent: 0.2 * size }; },
    getImageData: (x, y, w, h) => {
      [x, y, w, h].forEach((n) => num(n, "getImageData"));
      if (!(w >= 0 && h >= 0 && w * h <= 4e6)) bad(`getImageData ${w} x ${h}`);
      return { data: new Uint8ClampedArray(Math.max(0, w * h) * 4).fill(/blur/.test(state.filter) ? 255 : 0), width: w, height: h };
    },
    createImageData: (w, h) => { if (!(w * h <= 4e6)) bad(`createImageData ${w} x ${h}`); return { data: new Uint8ClampedArray(w * h * 4), width: w, height: h }; },
    createLinearGradient: (...a) => { a.forEach((n) => num(n, "gradient")); return { addColorStop(o) { num(o, "stop"); } }; },
    createRadialGradient: (...a) => { a.forEach((n) => num(n, "gradient")); return { addColorStop(o) { num(o, "stop"); } }; },
    createPattern: () => ({}),
    isPointInPath: (p, x, y) => { num(x, "isPointInPath"); num(y, "isPointInPath"); return false; },
    isPointInStroke: (p, x, y) => { num(x, "isPointInStroke"); num(y, "isPointInStroke"); return false; },
  };
  for (const m of ["save", "restore", "setTransform", "fill", "stroke", "fillRect", "strokeRect", "clearRect", "beginPath", "arc",
    "fillText", "strokeText", "drawImage", "clip", "putImageData"]) {
    ctx[m] = (...args) => {
      args.forEach((a, i) => { if (m !== "fillText" && m !== "strokeText" || i) num(a, m); });
      if (m === "drawImage" && state.shadowColor !== "rgba(0,0,0,0)") { // where the shadow lands, from where the picture goes
        const far = Math.hypot(main.width, main.height) + 1e-6;
        if (Math.abs(args[5] + state.shadowOffsetX) > far || Math.abs(args[6] + state.shadowOffsetY) > far) bad(`shadow offset ${args[5] + state.shadowOffsetX}, ${args[6] + state.shadowOffsetY}`);
      }
      // (a photo goes to its shape's rectangle, in its own units)
      if (m === "drawImage" && !args[0].photo || m === "putImageData") { if (args.some((a) => typeof a === "number" && Math.abs(a) > 1e7)) bad(`${m} ${args}`); }
      if (m === "drawImage" && args[0].photo && self.layer && !self.clears.length) self.photo = true; // a photo kept, or painted (a layer is cleared first)
      if (m === "clearRect" && !args[0] && !args[1]) self.clears.push([args[2] - 1, args[3] - 1]); // (a layer is cleared a pixel past its size)
      if (m === "fillText" || m === "strokeText") { num(args[1], m); num(args[2], m); }
    };
  }
  const proxy = new Proxy(ctx, {
    get: (t, k) => (k in t ? t[k] : state[k]),
    set: (t, k, v) => {
      num(v, k);
      if (k === "filter") { for (const px of String(v).matchAll(/([\d.e+-]+)px/g)) if (+px[1] > Math.hypot(main.width, main.height) + 1e-9) bad(`filter ${v}`); }
      if (k === "shadowBlur" && v > 2 * Math.hypot(main.width, main.height) + 1e-9) bad(`shadowBlur ${v}`);
      state[k] = v; return true;
    },
  });
  self.getContext = () => proxy;
  return self;
}
class Path2D { arc() {} ellipse() {} rect() {} moveTo() {} lineTo() {} bezierCurveTo() {} quadraticCurveTo() {} closePath() {} }
class Image {
  constructor() { this.photo = true; this.width = 3000; this.height = 2000; }
  addEventListener() {}
  set src(url) { this.onload(); }
}

const sandbox = { Path2D, Image, document: { createElement: () => Canvas() } };
sandbox.window = sandbox;
vm.createContext(sandbox);
vm.runInContext(fs.readFileSync(paintJs, "utf8"), sandbox);
vm.runInContext(fs.readFileSync(checkJs, "utf8"), sandbox);
const { AsobiPaint, AsobiCheck } = sandbox;

// Each react driven: seconds since it began, values, and numbers no player gives.
const DRIVES = [0.5, 3, 0, 1e9, 1, -2, NaN, 1e-12];

function drawAll(reel, source, out) {
  let moves = false;
  for (const [w, h] of SIZES) for (const filter of [true, false]) for (const grain of [true, false]) {
    canvases = []; problem = null;
    main = Canvas(); main.layer = false; main.width = w; main.height = h;
    const label = `${source} ${w}x${h}${filter ? "" : " nofilter"}${grain ? " grain" : ""}`;
    try {
      const picture = AsobiPaint.prepare(reel);
      const options = { grain }; if (!filter) options.filter = false;
      picture.draw(main.getContext("2d"), w, h, options);
      const drive = new Float64Array(picture.reacts.length).map((v, i) => DRIVES[i % DRIVES.length]);
      moves = picture.moving || picture.reacts.length > 0;
      const times = moves ? [0.37, 7, 1e6 + 1 / 60, 1e15] : [1e6 + 0.37];
      for (const t of times) picture.draw(main.getContext("2d"), w, h, { ...options, t, drive });
      for (const [x, y] of [[w / 2, h / 2], [0, 0], [w - 0.5, h - 0.5], [w / 3, h / 4]]) {
        const hit = picture.hit(x, y);
        if (!Array.isArray(hit) || hit.some((i) => !(Number.isInteger(i) && i >= 0 && i < picture.reacts.length))) bad(`hit ${x}, ${y}: ${hit}`);
      }
      if (picture.L) out.sheets++;
    } catch (e) { bad(`threw ${e && e.stack || e}`); }
    const edge = Math.max(w, h), box = [w + edge / 2, h + edge / 2]; // the canvas and a quarter of its longer side each way
    let area = 0, sheets = 0;
    for (const c of canvases.slice(1)) {
      const layers = c.clears.filter(([cw, ch]) => cw !== 2048 || ch !== 2048), sheet = layers.length < c.clears.length;
      if (sheet && (++sheets > 1 || c.width !== 2048 || c.height !== 2048)) bad(`${sheets} sheets, ${c.width} x ${c.height}`);
      if (!(Number.isInteger(c.width) && Number.isInteger(c.height) && c.width >= 0 && c.height >= 0)) bad(`canvas ${c.width} x ${c.height}`);
      if (c.photo && (c.width > 2048 || c.height > 2048)) bad(`a photo of ${c.width} x ${c.height}`);
      if (c.photo) continue;
      for (const [cw, ch] of layers) if (!(cw <= box[0] + 1e-9 && ch <= box[1] + 1e-9)) bad(`layer ${cw} x ${ch} past ${box}`);
      if (!sheet) area += c.width * c.height;
    }
    // 16 canvases' pixels (a layer's canvas is a multiple of 64 each way)
    if (area > 16 * (Math.ceil(box[0] / 64) * 64) * (Math.ceil(box[1] / 64) * 64) + 1e-9) bad(`layers hold ${area} pixels`);
    if (problem) out.failures.push([label, problem]);
    out.draws++;
  }
  if (moves) out.moving++;
}

const out = { accepted: 0, refused: 0, draws: 0, moving: 0, sheets: 0, failures: [] }, start = Date.now();
const json = vm.runInContext("JSON.parse", sandbox);
function one(text, source, broken) {
  let reel;
  try { reel = AsobiCheck.reel(json(text)); } catch (e) {
    if (e && e.name === "AsobiCheckError" && broken) { out.refused++; return; }
    out.failures.push([source, `check threw ${e}`]); return;
  }
  out.accepted++;
  drawAll(reel, source, out);
}
for (const f of ["cases.jsonl", "moving.jsonl"]) {
  const file = path.join(dir, f);
  if (fs.existsSync(file)) fs.readFileSync(file, "utf8").split("\n").filter(Boolean).forEach((t, i) => one(t, `${f} ${i}`, true));
}
for (const d of [path.join(dir, "good"), path.join(dir, "bases"), ...more]) {
  if (fs.existsSync(d)) for (const f of fs.readdirSync(d).sort()) if (f.endsWith(".json")) one(fs.readFileSync(path.join(d, f), "utf8"), path.join(path.basename(d), f));
}
out.ms = Date.now() - start;
process.stdout.write(JSON.stringify(out));
