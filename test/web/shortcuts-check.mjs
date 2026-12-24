// The painter's shortcuts (DESIGN.md section 18, "描き方") against the same
// painter without them, pixel by pixel, in headless Chrome without a GPU
// (--gpu: with one).
//
//   node test/web/shortcuts-check.mjs lib/asobi/web/paint.js lib/asobi/web/check.js CASES.json [--gpu]
//
// CASES.json: { name: { reels: [reel, ...], frames: [frame, ...] } }. A frame
// draws reel "of" (0) at "size" pixels, "t" and "drive" with each painter, on a
// canvas each keeps for that reel; look: true compares what is on them then.
// Without shortcuts, paint.js puts every see-through thing on a layer and has
// no sheet of letters. A third painter takes them blindly: every shape is
// simple, a group's shapes lie apart, a letter once on the sheet never moves;
// where a picture tells that one, it would tell a mistake. Prints { name: {
// taken: [[share, worst], ...], blind: [...] } }, for each frame looked at: how
// many of the pixels are more than 8 of 255 apart (0 to 1), and the largest
// difference. Exit code 0, or 2 where Chrome could not be driven.
// test/shortcuts_test.rb runs it.
import fs from "node:fs";
import { launch } from "./chrome-lib.mjs";

const [paintJs, checkJs, file, gpu] = process.argv.slice(2);
const source = fs.readFileSync(paintJs, "utf8"), cases = JSON.parse(fs.readFileSync(file, "utf8"));

// paint.js with each first text, there once, replaced by the second.
const change = (...pairs) => pairs.reduce((text, [from, to]) => {
  if (text.split(from).length !== 2) throw new Error(`${paintJs}: not there once: ${from}`);
  return text.replace(from, () => to);
}, source);
const painters = {
  without: change(["MANY = 256", "MANY = Infinity"], ["function thick(p, n, a, b, c, d) {", "function thick(p, n, a, b, c, d) { return true;"]),
  taken: source,
  blind: change(["one: simple(p, o, n[2])", "one: 2"], ["function gap(p, n) {", "function gap(p, n) { return Infinity;"],
    ["v.m[i] = x; same = false;", "v.m[i] = x; same = v.on === o.on;"], ["d < 1 && w > 0", "w > 0"]) // (where widths are rounded too)
};

const chrome = await launch({ width: 800, height: 600, extraArgs: gpu === "--gpu" ? ["--ignore-gpu-blocklist"] : ["--disable-accelerated-2d-canvas", "--disable-gpu"] })
  .catch((e) => { console.error(e.message); process.exit(2); });

// In the page: one case with the painters PAINT = { name: AsobiPaint }. Each
// canvas is read through another one: Chrome takes one that is read from off
// the GPU, and its layers would stay on it.
function compare({ reels, frames }) {
  const eye = document.createElement("canvas"), seen = eye.getContext("2d", { willReadFrequently: true });
  const pens = Object.values(PAINT).map((P) => reels.map((reel) => {
    const picture = P.prepare(AsobiCheck.reel(JSON.parse(JSON.stringify(reel)))), canvas = document.createElement("canvas"), ctx = canvas.getContext("2d");
    return ([w, h], options) => {
      if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }
      picture.draw(ctx, w, h, options);
      return () => { eye.width = w; eye.height = h; seen.drawImage(canvas, 0, 0); return seen.getImageData(0, 0, w, h).data; };
    };
  }));
  const out = { taken: [], blind: [] };
  for (const { of = 0, size, t = 0, drive, look } of frames) {
    const [plain, ...others] = pens.map((list) => list[of](size, { t, drive })).map((pixels) => (look ? pixels() : null));
    if (look) others.forEach((data, k) => {
      let over = 0, worst = 0;
      for (let i = 0; i < data.length; i += 4) {
        const d = Math.max(Math.abs(data[i] - plain[i]), Math.abs(data[i + 1] - plain[i + 1]), Math.abs(data[i + 2] - plain[i + 2]), Math.abs(data[i + 3] - plain[i + 3]));
        if (d > 8) over++;
        if (d > worst) worst = d;
      }
      out[k ? "blind" : "taken"].push([over / size[0] / size[1], worst]);
    });
  }
  return out;
}

const out = {};
try {
  await chrome.evaluate(`${fs.readFileSync(checkJs, "utf8")};\nwindow.PAINT = {}; 0`);
  for (const [name, text] of Object.entries(painters)) await chrome.evaluate(`${text};\nPAINT[${JSON.stringify(name)}] = AsobiPaint; 0`);
  for (const [name, one] of Object.entries(cases)) out[name] = await chrome.evaluate(`(${compare})(${JSON.stringify(one)})`);
} finally { chrome.close(); }
process.stdout.write(JSON.stringify(out));
process.exit(0);
