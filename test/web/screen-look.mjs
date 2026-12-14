#!/usr/bin/env node
// Draws one frame of a Canvas reel with screen effects into a PNG (headless Chrome).
//
//   node test/web/screen-look.mjs REEL.json T "crt=0.6,glitch=0.5" OUT.png [WIDTH HEIGHT]
//
// The frame at T seconds is painted by lib/asobi/web/paint.js (with the reel's grain,
// as a recording has it) at WIDTH x HEIGHT pixels (default 1280 x 720), the picture
// fitted in the middle as the player fits it, then lib/asobi/web/screen.js applies the
// effects named (feedback, pixelated, glitch, chromatic, crt; 0..1), over the reel's
// background. glitch's pattern is floor(T * 12), as the player gives it for a level that
// is not a beat. With feedback, the frames from T - 1 s to T are drawn at 60 fps first,
// so the trails build up as in the player.
//
// Make a reel with Ruby:
//   ruby -Ilib -rasobi -e 'puts Asobi::Reel.json(Asobi::Reel.of(circle(30).spin, renderer: :canvas))' > reel.json
// or the reel a sketch shows: Asobi::Reel.json(Asobi::Sketch.evaluate("sketch.rb")).
//
// Exit code 0 when written, 1 on bad input, 2 without Chrome, 3 without WebGL.
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { findChrome } from "./chrome-lib.mjs";
import { open, WEB } from "./screen-page.mjs";

const NAMES = ["feedback", "pixelated", "glitch", "chromatic", "crt"];

// The page's part: window.look(job) answers a PNG as a data URL.
const PAGE = String.raw`
var reel = null, pic = null;
window.look = async function (o) {
  if (!reel) { reel = AsobiCheck.reel(await (await fetch("/reel.json")).json()); pic = AsobiPaint.prepare(reel); }
  var w = o.width, h = o.height, src = document.createElement("canvas"), out = document.createElement("canvas");
  src.width = out.width = w; src.height = out.height = h;
  var sx = src.getContext("2d"), ox = out.getContext("2d"), target = AsobiScreen.target(), drive = new Float64Array(pic.reacts.length);
  var v = reel.view, frame = { under: reel.background, side: Math.min(v[2], v[3]) * AsobiPaint.fit(v, w, h)[0] };
  function at(t) {
    pic.draw(sx, w, h, { grain: true, t: t, drive: drive });
    if (!target.draw(src, ox, o.levels, t, o.step === undefined ? Math.floor(t * 12) : o.step, frame)) throw new Error("the effects could not draw");
  }
  if (o.levels.feedback > 0) for (var i = 60; i > 0; i--) at(o.t - i / 60);
  at(o.t);
  target.free();
  var page = document.createElement("canvas"), px = page.getContext("2d"); // the page's background under the canvas
  page.width = w; page.height = h;
  px.fillStyle = "rgba(" + reel.background + ")"; px.fillRect(0, 0, w, h);
  px.drawImage(out, 0, 0);
  return page.toDataURL("image/png");
};
`;

// "crt=0.6,glitch=0.5" -> { crt: 0.6, glitch: 0.5 }
export function parseLevels(text) {
  const levels = {};
  for (const part of String(text).split(",").map((s) => s.trim()).filter(Boolean)) {
    const m = /^(\w+)\s*=\s*([\d.]+)$/.exec(part);
    if (!m || !NAMES.includes(m[1]) || !(+m[2] >= 0 && +m[2] <= 1)) throw new Error(`bad level "${part}" (name=0..1, names: ${NAMES.join(", ")})`);
    levels[m[1]] = +m[2];
  }
  return levels;
}

// Draws each job ({ t, levels, out, width, height, step }) of one reel in one Chrome.
export async function looks(reelFile, jobs) {
  const page = await open({ "/check.js": path.join(WEB, "check.js"), "/paint.js": path.join(WEB, "paint.js"),
    "/screen.js": path.join(WEB, "screen.js"), "/look.js": { body: PAGE, type: "text/javascript" },
    "/reel.json": reelFile });
  try {
    if (!page.gl) throw Object.assign(new Error("no WebGL in this Chrome"), { code: 3 });
    for (const job of jobs) {
      const url = await page.chrome.evaluate(`look(${JSON.stringify(job)})`);
      fs.mkdirSync(path.dirname(path.resolve(job.out)), { recursive: true });
      fs.writeFileSync(job.out, Buffer.from(url.slice(url.indexOf(",") + 1), "base64"));
    }
    return page.gl;
  } finally {
    page.close();
  }
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [reel, t, levels, out, width = "1280", height = "720"] = process.argv.slice(2);
  try {
    if (!out) throw new Error("usage: node test/web/screen-look.mjs REEL.json T \"crt=0.6,glitch=0.5\" OUT.png [WIDTH HEIGHT]");
    if (!fs.existsSync(reel)) throw new Error(`${reel}: no such file`);
    if (!Number.isFinite(+t)) throw new Error(`${t}: not a time in seconds`);
    if (!(+width >= 1 && +height >= 1 && +width <= 8192 && +height <= 8192)) throw new Error("width and height: 1..8192");
    const levelsGiven = parseLevels(levels);
    if (!findChrome()) throw Object.assign(new Error("Chrome not found (set CHROME=/path/to/chrome)"), { code: 2 });
    const gl = await looks(reel, [{ t: +t, levels: levelsGiven, out, width: Math.round(+width), height: Math.round(+height) }]);
    console.log(`${out} (${width}x${height}, ${gl})`);
    process.exit(0);
  } catch (e) {
    console.error(e.message);
    process.exit(e.code === 2 || e.code === 3 ? e.code : 1);
  }
}
