// Checks the stage window's SVG tools (site/stage/svgframe.js) on real asobi
// output, and the grain finding (grain.js) and the side view's code palettes
// (code.js), both from lib/asobi/web, in plain Node, from a built site, where
// they all sit side by side in assets/VERSION/stage/:
//
//   node test/web/stage-check.mjs <_site/assets/VERSION/stage/svgframe.js> <frames.json>
//
// frames.json: { "grain": "<a frame with grain: true>", "plain": "<a frame without>",
//                "parts": { "frame": "...<!--asobi:p1-->...", "parts": {...} },
//                "nested": [{ "name": ..., "reel": a Reel with parts inside parts }] }
// Prints a JSON object; test/site_test.rb checks it.
//
// With --live, the live view instead (lib/asobi/web/live.html, served here as
// lib/asobi/live.rb serves it) in headless Chrome, with a moving Canvas reel
// (DESIGN.md section 16): the flat view with the stage window (/stage) in a
// frame beside it, the side view, and the stage alone. Each plays on its own
// page clock; only the flat view reacts (the stage's reacts rest, its values
// are 0). Prints a JSON object, test/live_test.rb checks it; exits 2 without Chrome.
//
//   node test/web/stage-check.mjs --live lib/asobi/web
//
// With --saved, a page that save("x.html") wrote, opened from the disk
// (file://) in headless Chrome: its sliders show, and moving one moves the
// part it turns, as the painter is asked to draw it and in the pixels
// (DESIGN.md section 16, ③). Prints a JSON object, test/live_test.rb checks
// it; exits 2 without Chrome.
//
//   node test/web/stage-check.mjs --saved FILE.html R,G,B
//
// With --looks, pages that save("x.html") wrote, each opened from the disk in
// headless Chrome at W x H CSS pixels and SCALE (the canvas is SCALE times as
// many pixels, 2 at most), for the screen effects (DESIGN.md section 16, ④):
// the canvas's size and the size the picture was painted at, how many colours
// a small square at the canvas's centre holds and their mean, whether the page
// has screen.js and WebGL, the note shown, and, after a click
// where the first page shows the colour R,G,B (the middle of that area, each
// channel within 8), the largest drive the painter was given there.
// With --no-webgl, in a Chrome without WebGL. Prints a JSON object ({ looks:
// [...], errors }); exits 2 without Chrome.
//
//   node test/web/stage-check.mjs --looks W H SCALE R,G,B [--no-webgl] FILE.html...
//
// With --canvas-worker, the site's stage window and Canvas reels (DESIGN.md
// section 16, 別ウィンドウと3D舞台), in plain Node: its worker as a built site
// has it (a Canvas reel through check.js, an SVG Reel through AsobiSafeReel),
// the copy the 3D art's player draws, the times an extent is measured at.
// REELS: a folder of canvas.json, broken.json and svg.json. Prints a JSON
// object; test/stage_canvas_test.rb checks it.
//
//   node test/web/stage-check.mjs --canvas-worker SITE REELS
//
// With --stage-canvas, the same site's stage window in headless Chrome with
// WebGL, under the site's CSP, beside a stand-in for the playground that
// leads it as the playground does (its player's lead on every hello and here;
// the Reel on its own channel): the views drawing still.json, slider.json,
// screen.json, spill.json, photos.json and late.json from REELS, and an
// address that changes the view and the background at once. Prints a JSON
// object; exits 2 without Chrome.
//
//   node test/web/stage-check.mjs --stage-canvas SITE REELS
import { partsOf } from "./chrome-lib.mjs";
import fs from "node:fs";
import http from "node:http";
import path from "node:path";
import { pathToFileURL } from "node:url";
if (process.argv[2] === "--live") process.exit(await live(process.argv[3] || "lib/asobi/web"));
if (process.argv[2] === "--saved") process.exit(await saved(process.argv[3], process.argv[4]));
if (process.argv[2] === "--looks") process.exit(await looks(process.argv.slice(3)));
if (process.argv[2] === "--canvas-worker") process.exit(await canvasWorker(process.argv[3], process.argv[4]));
if (process.argv[2] === "--stage-canvas") process.exit(await stageCanvas(process.argv[3], process.argv[4]));
const [lib, data] = process.argv.slice(2);
const { stripGrain, restFrame, frameSvg, withoutBackground, withoutGrainAtEnd, reelWithoutGrain, withViewBox, withBackgroundBox } = await import(pathToFileURL(lib).href);
const { grainAtEnd, WindowGrain } = await import(new URL("./grain.js", pathToFileURL(lib)).href);
const { paletteOn, contrast, LIGHT, DARK } = await import(new URL("./code.js", pathToFileURL(lib)).href);
const X = await import(new URL("./extent.js", pathToFileURL(lib)).href);
const T = await import(new URL("./reel-tools.js", pathToFileURL(lib)).href);
const f = JSON.parse(fs.readFileSync(data, "utf8"));
const g = stripGrain(f.grain);
const p = stripGrain(f.plain);
const rest = restFrame(f.parts.frame, f.parts.parts);
const svg = frameSvg('<circle r="5" fill="white"/>', [-10, -10, 20, 20], "black", true, 64, 64);
const bare = withoutBackground(svg);
// The extent's probe lays up to 12 frames in one picture: their parts at rest
// share one room, so the picture gets no more copies than one frame may.
const probeElements = await (async () => {
  const reel = { frames: Array(12).fill("<!--asobi:p1-->".repeat(100000)), view: [0, 0, 10, 10], parts: { p1: { frames: ['<circle r="1"/>'] } } };
  const text = await T.probeBlob(reel, { indices: [...Array(12).keys()], view: [0, 0, 10, 10], pw: 8, ph: 8 }).text();
  return (text.match(/<circle /g) || []).length;
})();
console.log(JSON.stringify({
  grain: { strength: g.grain, turbulenceLeft: g.markup.includes("feTurbulence"), keptRest: f.grain.startsWith(g.markup.slice(0, 40)) },
  plain: { strength: p.grain, same: p.markup === f.plain },
  rest: { markersLeft: rest.includes("<!--asobi:"), firstFrameIn: rest.includes(f.parts.parts.p1.frames[0]) },
  restBudget: restBudget(),
  probeElements,
  nestedCut: (f.nested || []).filter(({ reel }) => reel.frames.some((frame) => restFrame(frame, reel.parts).includes("<!--asobi:"))).map(({ name }) => name),
  background: { withRect: svg.includes('fill="black"'), withoutRect: !bare.includes('fill="black"'), contentKept: bare.includes('<circle r="5" fill="white"/>') },
  palette: palettes(),
  tail: tailGrain(),
  windowGrain: windowGrain(),
  grainSpeed: grainSpeed(),
  pack: packCheck(),
  extent: extents()
}));

// Parts at rest stop where the player's copies do: at most 200,000 elements
// and 20,000,000 characters added to a frame; the markers left stay as they are.
function restBudget() {
  const marks = (id, n) => `<!--asobi:${id}-->`.repeat(n);
  const doubling = { p0: { frames: ['<circle r="1"/>'] } };
  for (let k = 1; k <= 20; k++) doubling["p" + k] = { frames: [marks("p" + (k - 1), 2)] };
  const longPath = `<path d="${"M 0 0".padEnd(999988, " ")}"/>`;
  const drawn = (top, parts) => {
    const s = restFrame(top, parts);
    return { elements: (s.match(/<[A-Za-z]/g) || []).length, chars: s.length, left: (s.match(/<!--asobi:/g) || []).length };
  };
  return {
    doubling: drawn(marks("p20", 1), doubling),
    wide: drawn(marks("p3", 100), { p1: { frames: ['<circle r="1"/>'.repeat(100)] }, p2: { frames: [marks("p1", 100)] }, p3: { frames: [marks("p2", 100)] } }),
    longText: drawn(marks("p1", 100), { p1: { frames: [longPath] } }),
    elements: [100000, 100001].map((n) => drawn(marks("p1", n), { p1: { frames: ['<circle r="1"/>'] } }).left),
    text: [20, 21].map((n) => drawn(marks("p1", n), { p1: { frames: [longPath] } }).left),
  };
}

// The 3D art's extent (extent.js), from boxes of drawn pixels in a probe:
// nothing past the paper (or only edge smoothing) keeps the paper; a disc
// taller than its paper (the galaxy) widens it up and down only, padded, with
// fading bands there; a drawing at the probe's edge asks for a bigger probe,
// and the extent never passes CAP papers.
// The flat and side views' player gets the frames packed in one buffer,
// without grain, read one at a time (reel-tools.js playerPack / unpack).
function packCheck() {
  const reel = { frames: [f.grain, "<g>あ</g>"], fps: 30, view: [0, 0, 10, 10], parts: { p1: { frames: ["<g/>"] } }, code: "c" };
  const r = T.unpack(T.playerPack(reel));
  return {
    isArray: Array.isArray(r.frames), length: r.frames.length,
    first: r.frames[0] === stripGrain(f.grain).markup, second: r.frames[1], beyond: r.frames[2] === undefined,
    grain: r.grain, grainless: r.grainless, code: r.code, parts: r.parts.p1.frames.length, original: reel.frames[0] === f.grain,
  };
}

function extents() {
  const MIRROR = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="-80 -45 160 90"><rect x="-80" y="-45" width="160" height="90" fill="#1b2a4a"></rect><g><rect rx="2" x="1" width="5"/></g></svg>';
  const paper = [-240, -135, 480, 270];
  const probe = X.probeOf(paper, 3, 384);
  const s = probe.pw / probe.view[2];
  const px = (x, y) => [(x - probe.view[0]) * s, (y - probe.view[1]) * s];
  const box = (x0, y0, x1, y1) => [...px(x0, y0), ...px(x1, y1)].map((v, i) => (i < 2 ? Math.floor(v) : Math.ceil(v)));
  const r = (a) => a.map((v) => Math.round(v * 100) / 100);
  const galaxy = X.extentOf(box(-240, -240, 240, 240), probe, paper);
  const big = X.probeOf(paper, 7, 512);
  const huge = X.extentOf([0, 0, big.pw, big.ph], big, paper);
  const buf = new Uint8ClampedArray(8 * 6 * 4);
  buf[(2 * 8 + 3) * 4 + 3] = 200; buf[(4 * 8 + 6) * 4 + 3] = 9; buf[(5 * 8 + 1) * 4 + 3] = 2;
  return {
    probe: { view: probe.view, pw: probe.pw, ph: probe.ph },
    none: X.extentOf(null, probe, paper).spills,
    inside: X.extentOf(box(-200, -100, 200, 100), probe, paper).spills,
    edge: X.extentOf([...px(-240, -135).map((v) => v - 1), ...px(240, 135).map((v) => v + 1)], probe, paper).spills,
    galaxy: { box: r(galaxy.box), bands: r(galaxy.bands), touches: galaxy.touches },
    touches: X.extentOf([0, 10, 50, 60], probe, paper).touches,
    capped: r(huge.box),
    alpha: X.alphaBox(buf, 8, 6),
    samples: [X.samples(240), X.samples(1), X.samples(5)],
    // With B on the background covers the whole extent: in a frame drawn
    // here, and in a mirrored picture (only its first <rect>, x/y/w/h only).
    sheet: frameSvg("<g/>", paper, "black", true, 8, 8, galaxy.box).includes(`<rect x="-240" y="${galaxy.box[1]}" width="480" height="${galaxy.box[3]}" fill="black"/>`),
    mirrored: withViewBox(withBackgroundBox(MIRROR, [-177.4, -45, 354.8, 108.65]), [-177.4, -45, 354.8, 108.65]),
  };
}

// The flat views' grain: found from the end of a frame (and of a mirrored
// picture), taken out of a Reel as a copy, and left alone when it is not at
// the end (then it is not asobi's grain where SVG.grain puts it).
function tailGrain() {
  const reel = { frames: [f.grain, f.grain], view: [0, 0, 10, 10] };
  const bare = reelWithoutGrain(reel);
  const mirrored = withoutGrainAtEnd(`<svg xmlns="http://www.w3.org/2000/svg"><rect/><g>${f.grain}</g></svg>`);
  return {
    strength: bare.grain,
    sameAsStrip: bare.reel.frames.every((x) => x === stripGrain(f.grain).markup),
    copied: bare.reel !== reel && reel.frames[0] === f.grain,
    mirrored: { strength: mirrored.grain, turbulenceLeft: mirrored.markup.includes("feTurbulence"), closed: mirrored.markup.endsWith("</g></svg>") },
    notAtEnd: grainAtEnd(f.grain + '<circle r="1"/>') === null,
    none: reelWithoutGrain({ frames: [f.plain] }).grain,
  };
}

// The noise cells a CSS px of the window's grain, by the paper's longer side and the screen's density.
function windowGrain() {
  return [[400, 1], [540, 1], [270, 1], [540, 2]].map(([long, devicePixelRatio]) => {
    let cells;
    globalThis.window = { devicePixelRatio };
    const grain = Object.assign(new WindowGrain({ hidden: true, style: {} }), { make: (strength, freq) => { cells = freq; } });
    grain.set(0.12, long);
    delete globalThis.window;
    return cells;
  });
}

// A frame full of <feTurbulence/> (the playground's checker lets it through)
// is read in time that grows with it, not faster: about 1 MB, without the
// grain's rect after the filter and with it (once 240 KB took 4 s).
function grainSpeed() {
  const filter = '<defs><filter id="asobi-a">' + "<feTurbulence/>".repeat(64000) + "</filter></defs>";
  const withRect = filter + '<rect x="0" y="0" width="1" height="1" filter="url(#asobi-a)"/>';
  const t0 = performance.now();
  const none = [stripGrain(filter + "<!--asobi:p1-->").grain, withoutGrainAtEnd(filter).grain, grainAtEnd(filter)];
  const found = grainAtEnd(withRect);
  return { ms: Math.round(performance.now() - t0), none, whole: !!found && found.at === 0 && found.length === withRect.length };
}

// Which palette each background gets, the light set's worst contrast on
// white, and the worst contrast any colour keeps on a few mid-tones (where
// faint colours fall back to the ink).
function palettes() {
  const on = { white: [255, 255, 255], paper: [247, 245, 239], black: [0, 0, 0], night: [5, 6, 12], red: [255, 0, 0], blue: [47, 111, 214], grey: [128, 128, 128] };
  const pick = Object.fromEntries(Object.entries(on).map(([k, rgb]) => [k, paletteOn(rgb).name]));
  const light = [...Object.values(LIGHT.colors), LIGHT.ink, LIGHT.signal];
  const dark = [...Object.values(DARK.colors), DARK.ink, DARK.signal];
  const worst = (colors, rgb) => Math.min(...colors.map((c) => contrast(c, rgb)));
  const kept = Object.fromEntries(Object.entries(on).map(([k, rgb]) => {
    const p = paletteOn(rgb);
    return [k, +worst([...Object.values(p.colors), p.ink, p.accent], rgb).toFixed(2)];
  }));
  return { pick, lightOnWhite: +worst(light, on.white).toFixed(2), darkOnBlack: +worst(dark, on.black).toFixed(2), kept };
}

// ---- --live ------------------------------------------------------------------
// A moving Canvas reel: a turning circle in the middle; around it a click, a
// hover, a key ("a") and a mouse_x react, in that order (reacts 0 to 3).
function liveReel() {
  const pulse = (k) => ["word", { is: "pulse", every: 1, to: 1.4 }, ["draw", 0, k], [-30, -30, 60, 60]];
  return {
    asobi: "canvas", v: 1, view: [-100, -100, 200, 200], background: [250, 248, 240, 1], fps: 60,
    colors: [[230, 57, 70, 1], [29, 53, 87, 1], [42, 157, 143, 1], [244, 162, 97, 1]], gradients: [],
    looks: [{ fill: 0 }, { fill: 1 }, { fill: 2 }, { fill: 3 }], shapes: [["circle", 18]], fonts: [], shared: [],
    scene: ["group", [
      ["word", { is: "spin", every: 2 }, ["move", 20, 0, ["draw", 0, 1]], [-40, -40, 80, 80]],
      ["move", -50, 50, ["react", { turn: "click" }, pulse(0)]],
      ["move", -50, -50, ["react", { turn: "hover" }, pulse(1)]],
      ["move", 50, 50, ["react", { turn: "key", key: "a" }, pulse(2)]],
      ["move", 50, -50, ["react", { turn: "value", from: "mouse_x" }, pulse(3)]]]],
    code: "circle(18).spin(2)", error: null,
  };
}

// The same, with the stage-3 fields written by hand (as canvas.rb writes them):
// a slider "size", a toggle key "1", a click and a hover, in that order
// (reacts 0 to 3), and the turning circle. It plays only where check.js knows
// the new fields (B2) and the player has them (B1).
function liveReel3() {
  const pulse = (k) => ["word", { is: "pulse", every: 1, to: 1.4 }, ["draw", 0, k], [-30, -30, 60, 60]];
  const r = liveReel();
  r.scene = ["group", [
    ["word", { is: "spin", every: 2 }, ["move", 20, 0, ["draw", 0, 1]], [-40, -40, 80, 80]],
    ["move", -50, 50, ["react", { turn: "value", slider: "size" }, pulse(0)]],
    ["move", 50, 50, ["react", { turn: "key", key: "1", toggle: true }, ["word", { is: "spin", every: 1 }, ["draw", 0, 2], [-30, -30, 60, 60]]]],
    ["move", -50, -50, ["react", { turn: "click" }, pulse(3)]],
    ["move", 50, -50, ["react", { turn: "hover" }, pulse(1)]]]];
  r.values = { sliders: ["size"], toggles: ["1"] };
  r.code = "circle(18).spin(2)";
  return r;
}

// One that hears the music: its volume and bands 1 and 3 of 4 each turn a pulse, and
// a slider "size" another (reacts 0 to 3), around the turning circle.
function liveReelSound() {
  const pulse = (k) => ["word", { is: "pulse", every: 1, to: 1.4 }, ["draw", 0, k], [-30, -30, 60, 60]];
  const r = liveReel3();
  r.scene = ["group", [r.scene[1][0],
    ["move", -50, 50, ["react", { turn: "value", from: "music" }, pulse(0)]],
    ["move", 50, 50, ["react", { turn: "value", from: "music", band: 1 }, pulse(1)]],
    ["move", -50, -50, ["react", { turn: "value", from: "music", band: 3 }, pulse(2)]],
    ["move", 50, -50, ["react", { turn: "value", slider: "size" }, pulse(3)]]]];
  r.values = { sliders: ["size"], bands: 4 };
  return r;
}

// Before the page's scripts, in every window: each draw of a Canvas reel, as
// AsobiPaint is asked; what the other windows say on the channel (a listener
// of its own, so the page's own channel is not touched); and the calls of
// player.lead and player.follow. A stand-in for lead and follow, kept here
// and nowhere in lib/, answers where the player has none yet (B1); the page
// tells which it got in __native.
function hook() {
  return `(() => {
  let real, realP;
  window.__draws = []; window.__prepared = 0; window.__leads = []; window.__follows = []; window.__mounts = [];
  window.__bc = []; window.__seen = {}; window.__first = {}; window.__native = null;
  const long = (v, d = 0) => d < 6 && (typeof v === "string" ? v.length > 40 : !!v && typeof v === "object" && Object.values(v).some((x) => long(x, d + 1)));
  const hear = new BroadcastChannel("asobi-live");
  hear.onmessage = ({ data: m }) => {
    const type = m && m.type, s = (__seen[type] = __seen[type] || { n: 0, keys: [], long: [], idLongest: 0, ofObject: true });
    s.n++;
    if (m && typeof m === "object") {
      for (const k of Object.keys(m)) { if (!s.keys.includes(k)) s.keys.push(k); if (long(m[k]) && !s.long.includes(k)) s.long.push(k); }
      if (typeof m.id === "string") s.idLongest = Math.max(s.idLongest, m.id.length);
      if (!__first[type] && type !== "picture") __first[type] = JSON.parse(JSON.stringify(m));
    } else s.ofObject = false;
    if (__bc.length > 5000) __bc.splice(0, 2500);
    __bc.push({ at: performance.now(), type, id: m && m.id });
  };
  Object.defineProperty(window, "AsobiPaint", { configurable: true, get: () => real, set(v) {
    real = { ...v, prepare(reel) {
      const pic = v.prepare(reel), draw = pic.draw;
      __prepared++;
      pic.draw = function (ctx, w, h, o) {
        if (__draws.length > 3000) __draws.splice(0, 1500);
        __draws.push(window.__lastDraw = { at: performance.now(), t: o.t, drive: Array.from(o.drive || []), view: o.view && Array.from(o.view), seen: !!(ctx.canvas && ctx.canvas.isConnected), size: [w, h] });
        return draw.call(this, ctx, w, h, o);
      };
      return pic;
    } };
  } });
  const KNOWN = ["clock", "values", "sound", "react", "bye"];
  function standIn(p) {
    const id = "standin" + Math.random().toString(36).slice(2, 8);
    let until = 0, out = null;
    addEventListener("pointermove", (e) => {
      if (out && performance.now() < until) out({ type: "values", id, sliders: {}, mouse: [e.clientX / innerWidth, e.clientY / innerHeight] });
    }, true);
    p.lead = (send) => {
      out = send; until = performance.now() + 5000;
      send({ type: "clock", id, origin: performance.timeOrigin, paused: null, hidden: document.hidden });
      send({ type: "values", id, sliders: {}, mouse: null });
      send({ type: "react", id, n: 0, plays: [], hovers: [], switches: {}, presses: {} });
    };
    p.follow = (m) => !!m && typeof m === "object" && KNOWN.includes(m.type);
  }
  Object.defineProperty(window, "AsobiPlayer", { configurable: true, get: () => realP, set(v) {
    realP = { ...v, mount(el, opts) {
      const p = v.mount(el, opts), native = typeof p.lead === "function" && typeof p.follow === "function";
      __native = native;
      __mounts.push({ controls: opts && opts.controls, keys: opts && opts.keys, sound: opts && opts.sound }); // a saved page gives none
      if (!native) standIn(p);
      const lead = p.lead, follow = p.follow;
      p.lead = (send) => { __leads.push(performance.now()); return lead.call(p, send); };
      p.follow = (m) => { const r = follow.call(p, m); if (__follows.length > 5000) __follows.splice(0, 2500); __follows.push({ at: performance.now(), type: m && m.type, ok: r }); return r; };
      return p;
    } };
  } });
})();`;
}

async function live(dir) {
  const { launch, findChrome } = await import("./chrome-lib.mjs");
  if (!findChrome()) { console.error("Chrome not found (set CHROME=/path/to/chrome)"); return 2; }
  if (typeof WebSocket === "undefined") { console.error("this node has no WebSocket (Node 22 or later)"); return 2; }
  const web = path.resolve(dir), sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const page = fs.readFileSync(path.join(web, "live.html"), "utf8").replace("/*ASOBI_PLAYER_JS*/", () => fs.readFileSync(path.join(web, "player.js"), "utf8"));
  const FILES = ["flat.js", "flat.css", "grain.js", "code.js", "subtitles.js", "side.js", "tint.js", "check.js", "paint.js", "screen.js", "write.js"];
  // ASOBI_CHECK_PORT=n: this server listens on n (otherwise any free port).
  const base0 = +process.env.ASOBI_CHECK_PORT || 0;
  const streams = new Set();
  let reelJson = JSON.stringify(liveReel());
  const push = (r) => { reelJson = JSON.stringify(r); for (const res of streams) res.write(`data: ${reelJson}\n\n`); };
  const server = http.createServer((req, res) => {
    const u = req.url.split("?")[0], name = u.slice(5);
    if (u === "/" || u === "/stage") { res.writeHead(200, { "content-type": "text/html; charset=utf-8" }); res.end(page); }
    else if (u.startsWith("/web/") && FILES.includes(name)) {
      res.writeHead(200, { "content-type": (name.endsWith(".css") ? "text/css" : "text/javascript") + "; charset=utf-8" });
      res.end(fs.readFileSync(path.join(web, name)));
    } else if (u === "/words") { res.writeHead(200, { "content-type": "application/json" }); res.end('["circle","spin"]'); }
    else if (u === "/events") {
      res.writeHead(200, { "content-type": "text/event-stream; charset=utf-8", "cache-control": "no-store" });
      res.write(`data: ${reelJson}\n\n`);
      streams.add(res);
      req.on("close", () => streams.delete(res));
    } else { res.writeHead(404); res.end(); }
  });
  await new Promise((r) => server.listen(base0, "127.0.0.1", r));
  const base = `http://127.0.0.1:${server.address().port}`;
  // WebGL for the screen effects (stage 4) where there is no GPU: SwiftShader, as Chrome no longer falls back to it alone
  const chrome = await launch({ width: 1280, height: 800, extraArgs: ["--enable-unsafe-swiftshader"] });
  const errors = [];
  chrome.on((m) => {
    if (m.method === "Runtime.exceptionThrown") errors.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text);
    if (m.method === "Runtime.consoleAPICalled" && /error|warning/.test(m.params.type)) errors.push(JSON.stringify(m.params.args.map((a) => a.value ?? a.description)));
    if (m.method === "Log.entryAdded" && m.params.entry.level === "error") errors.push("log: " + m.params.entry.text);
  });
  await chrome.send("Log.enable");
  await chrome.send("Page.addScriptToEvaluateOnNewDocument", { source: hook() });
  const ev = chrome.evaluate;
  const until = async (expr, n = 100) => { for (let i = 0; i < n && !(await ev(expr)); i++) await sleep(50); };
  const mouse = (type, [x, y]) => chrome.send("Input.dispatchMouseEvent", { type, x, y, button: type === "mouseMoved" ? "none" : "left", clickCount: type === "mouseMoved" ? 0 : 1 });
  const click = async (xy) => { await mouse("mouseMoved", xy); await mouse("mousePressed", xy); await mouse("mouseReleased", xy); };
  const key = async (k) => {
    const p = { key: k, text: k, code: "Key" + k.toUpperCase(), windowsVirtualKeyCode: k.toUpperCase().charCodeAt(0) };
    await chrome.send("Input.dispatchKeyEvent", { type: "keyDown", ...p });
    await chrome.send("Input.dispatchKeyEvent", { type: "keyUp", ...p });
  };
  const arrow = async (name, code) => {
    await chrome.send("Input.dispatchKeyEvent", { type: "rawKeyDown", key: name, code: name, windowsVirtualKeyCode: code });
    await chrome.send("Input.dispatchKeyEvent", { type: "keyUp", key: name, code: name, windowsVirtualKeyCode: code });
  };
  // A window's draws for ms (w: the page, or "frame" / "frame:1": its frames), summed up: how many,
  // the clock (rising, how far against the real time, the biggest step), each react's largest
  // and last drive, the view drawn.
  const doc = (w) => (!w ? "window" : `document.querySelectorAll('iframe')[${+(String(w).split(":")[1] || 0)}].contentWindow`);
  const watch = async (ms, w) => {
    await ev(`${doc(w)}.__draws.length = 0`);
    await sleep(ms);
    const d = await ev(`${doc(w)}.__draws.splice(0)`), t = d.map((x) => x.t), last = d[d.length - 1];
    return { draws: d.length, rising: t.every((x, i) => i === 0 || x > t[i - 1]), clock: d.length > 1 ? +((t[t.length - 1] - t[0]) / ((last.at - d[0].at) / 1000)).toFixed(3) : 0,
             step: d.length > 1 ? +Math.max(...t.slice(1).map((x, i) => x - t[i])).toFixed(3) : 0,
             t: d.length ? [+t[0].toFixed(3), +t[t.length - 1].toFixed(3)] : [], max: last ? last.drive.map((_, i) => +Math.max(...d.map((x) => x.drive[i])).toFixed(3)) : [],
             first: d.length ? d[0].drive.map((v) => +v.toFixed(3)) : [], last: last ? last.drive.map((v) => +v.toFixed(3)) : [], view: last && last.view && last.view.map((v) => +v.toFixed(2)) };
  };
  // Where a point of the reel's view is in the window; whether the canvas's pixels change.
  const at = (x, y) => ev(`(() => { const c = document.querySelector("canvas.asobi-canvas").getBoundingClientRect(), s = Math.min(c.width / 200, c.height / 200);
    return [Math.round(c.left + c.width / 2 + ${x} * s), Math.round(c.top + c.height / 2 + ${y} * s)]; })()`);
  const look = (w) => ev(`(() => { const c = ${doc(w)}.document.querySelector("canvas.asobi-canvas"), d = c.getContext("2d").getImageData(0, 0, c.width, c.height).data;
    let h = 0; for (let i = 0; i < d.length; i += 4 * 101) h = (h * 31 + d[i] + 3 * d[i + 1] + 7 * d[i + 2]) | 0; return h; })()`);
  const moves = async (w) => { const a = await look(w); await sleep(300); return a !== (await look(w)); };
  // Every pixel of a window's canvas, read once: its size and a hash of all of them.
  const pixels = (w) => ev(`(() => { const c = ${doc(w)}.document.querySelector("canvas.asobi-canvas"), d = c.getContext("2d").getImageData(0, 0, c.width, c.height).data;
    let h = 0; for (let i = 0; i < d.length; i++) h = (Math.imul(h, 31) + d[i]) | 0; return [c.width, c.height, h]; })()`);
  // The clock of a window's latest draw, moved to the same instant (the real time) as a given one.
  // (__lastDraw: watch empties __draws, and a paused window draws nothing.)
  const clockNow = (w) => ev(`(() => { const x = ${doc(w)}.__lastDraw; return x ? { abs: ${doc(w)}.performance.timeOrigin + x.at, t: x.t } : null; })()`);
  const together = async (a, b) => {
    await sleep(300);
    const [x, y] = [await clockNow(a), await clockNow(b)];
    return x && y ? +Math.abs((x.t + (y.abs - x.abs) / 1000) - y.t).toFixed(3) : null;
  };
  const addFrame = (src, css) => ev(`(() => { const f = document.createElement("iframe"); f.src = ${JSON.stringify(src)}; f.style.cssText = ${JSON.stringify(css)}; document.body.append(f); return performance.now(); })()`);
  const small = "position:fixed;right:0;bottom:0;width:320px;height:200px;border:0;pointer-events:none;z-index:9";
  const behind = "position:fixed;left:0;top:0;width:100%;height:100%;border:0;pointer-events:none;z-index:-1";
  const frameKey = (w, k) => ev(`${doc(w)}.document.dispatchEvent(new KeyboardEvent("keydown", { key: ${JSON.stringify(k)}, bubbles: true }))`);
  const nodes = (w) => ev(`${doc(w)}.document.querySelectorAll("*").length`);
  const out = {};
  try {
    // The flat view, the stage window in a small frame at its corner (the two
    // talk over BroadcastChannel as two windows do; the frame takes no input).
    await chrome.goto(base + "/");
    await until("__draws.length > 5");
    const frameAt = await addFrame("/stage", small);
    await until("(document.querySelector('iframe').contentWindow.__draws || []).length > 5");
    await sleep(2500); // the stage says hello, the flat view answers
    const flat = { rest: await watch(1000), moves: await moves() }, stage = { rest: await watch(1000, "frame"), moves: await moves("frame") };
    await click(await at(-50, 50));
    [flat.click, stage.click] = await Promise.all([watch(600), watch(600, "frame")]);
    await key("a");
    [flat.key, stage.key] = await Promise.all([watch(600), watch(600, "frame")]);
    await mouse("mouseMoved", await at(-50, -50));
    [flat.hover, stage.hover] = await Promise.all([watch(600), watch(600, "frame")]);
    await mouse("mouseMoved", await at(50, 30)); // mouse_x: 0.75 of the view
    flat.away = await watch(400);
    // The same reel arrives again 0.2 s after a click: prepared again, the
    // clocks go on, the click goes on.
    await click(await at(-50, 50));
    await sleep(200);
    const prepared = await ev("__prepared");
    for (const res of streams) res.write(`data: ${reelJson}\n\n`);
    [flat.again, stage.again] = await Promise.all([watch(500), watch(500, "frame")]);
    flat.again.prepared = (await ev("__prepared")) - prepared;
    out.flat = flat; out.stage = stage;

    // The windows' talk (DESIGN.md section 16, 窓どうしのメッセージ), seen by a listener of
    // each page: who said hello and when, who led and who followed, what the
    // stage's player was mounted with, and what a message is made of.
    const wiring = out.wiring = { native: await ev("__native") };
    const heard = await ev("__bc.filter((m) => m.type === 'hello').map((m) => m.at)");
    wiring.hello = { count: heard.length, first: Math.round(heard[0] - frameAt), gaps: heard.slice(1).map((x, i) => Math.round(x - heard[i])) };
    wiring.leads = { flat: await ev("__leads.length"), stage: await ev("document.querySelector('iframe').contentWindow.__leads.length") };
    wiring.follows = { flat: await ev("__follows.length"), stage: await ev("document.querySelector('iframe').contentWindow.__follows.length") };
    wiring.follows.stageTypes = await ev("[...new Set(document.querySelector('iframe').contentWindow.__follows.map((f) => f.type))]");
    wiring.mounts = { flat: await ev("__mounts"), stage: await ev("document.querySelector('iframe').contentWindow.__mounts") };
    wiring.stageInputs = await ev("document.querySelector('iframe').contentWindow.document.querySelectorAll('input').length");
    const seenIn = (w) => ev(`${doc(w)}.__seen`);
    wiring.seen = [await seenIn(), await seenIn("frame")];
    // Answered for 5 s after the last hello, and then no more. The stage goes
    // away (no more hellos); the pointer moves 1 s after its last hello, then 6 s after.
    const lastHello = await ev("__bc.filter((m) => m.type === 'hello').pop().at");
    await ev("document.querySelector('iframe').remove()");
    const quiet = async (xy) => {
      const n0 = await ev("__bc.length");
      await mouse("mouseMoved", xy);
      await sleep(250);
      return (await ev("__bc.slice(" + n0 + ").filter((m) => m.type !== 'hello').length"));
    };
    await sleep(Math.max(0, lastHello + 900 - (await ev("performance.now()"))));
    const sinceHello = async () => Math.round((await ev("performance.now()")) - lastHello);
    wiring.within = { ms: await sinceHello(), sent: await quiet(await at(10, 10)) };
    await sleep(Math.max(0, lastHello + 5600 - (await ev("performance.now()"))));
    wiring.after = { ms: await sinceHello(), sent: await quiet(await at(-10, 20)) };
    out.side = { ...(await (async () => { await chrome.goto(base + "/?side#side"); /* a new page, not a jump in this one */ await until("__draws.length > 5"); await sleep(1000); return watch(1000); })()), moves: await moves() };
    // The live view alone (no stage window): it says nothing.
    await chrome.goto(base + "/");
    await until("__draws.length > 5");
    await mouse("mouseMoved", await at(30, 30)); await click(await at(-50, 50)); await key("a");
    await sleep(2500);
    wiring.alone = { sent: await ev("__bc.length") };
    // The stage alone, the pointer and keys on it.
    await chrome.goto(base + "/stage");
    await until("__draws.length > 5");
    await click(await at(-50, 50)); await key("a"); await mouse("mouseMoved", await at(-50, -50));
    out.alone = { ...(await watch(800)), moves: await moves() };
    await mouse("mouseMoved", await at(50, 30));
    out.alone.later = await watch(400);
    await sleep(2200);
    wiring.aloneHello = await ev("__bc.filter((m) => m.type === 'hello').length"); // its own hellos reach its own listener too
    wiring.aloneFollows = await ev("__follows.length");

    // The controller closes, the stage goes on (its clock as before). The
    // controller is a frame under the stage; bye carries the id its other
    // messages did; every message but hello reached player.follow.
    await sleep(1);
    const closing = wiring.closing = {};
    await addFrame("/", behind);
    await until("(document.querySelector('iframe').contentWindow.__draws || []).length > 5");
    await sleep(2600);
    closing.before = await ev("__bc.filter((m) => m.type !== 'hello').length");
    closing.ids = await ev("[...new Set(__bc.filter((m) => m.type !== 'hello' && m.id).map((m) => m.id))]");
    await ev("document.querySelector('iframe').remove()");
    await sleep(400);
    closing.bye = await ev("__bc.filter((m) => m.type === 'bye').map((m) => m.id)");
    closing.followed = await ev("__follows.length");
    closing.heard = await ev("__bc.filter((m) => m.type !== 'hello').length");
    closing.stage = await watch(1500);
    closing.later = await watch(1500);

    // ---- what needs the player's lead and follow and check.js's new fields (B1, B2) ----
    const b3 = out.b3 = {};
    b3.ready = !!(await ev("__native")) && await ev(`(() => { try { AsobiCheck.reel(${JSON.stringify(liveReel3())}); return true; } catch { return false; } })()`);
    if (b3.ready) await stage3(b3);
    out.screen = await screen4();
  } catch (e) {
    out.failed = String(e && e.stack || e);
  }
  out.errors = errors;
  console.log(JSON.stringify(out, null, 1));
  chrome.close();
  server.closeAllConnections?.();
  server.close();
  return 0;

  // Stage 4: screen.js comes to the live view and its stage window with the first
  // reel that has a screen, once (DESIGN.md section 16, ④ の細部); from then on the
  // picture is painted on a hidden canvas (a draw on no canvas of the page) and the
  // effects drawn over the page's. Per window: [requests for /web/screen.js, typeof
  // AsobiScreen], and the draws in 500 ms with how many were on a hidden canvas.
  async function screen4() {
    const r = {}, fx = { crt: 0.6, chromatic: 0.35 };
    const asked = (w) => ev(`${doc(w)}.performance.getEntriesByType("resource").filter((e) => e.name.endsWith("/web/screen.js")).length`);
    const state = async (w) => [await asked(w), await ev(`typeof ${doc(w)}.AsobiScreen`)];
    const hidden = async (w) => {
      await ev(`${doc(w)}.__draws.length = 0`);
      await sleep(500);
      const d = await ev(`${doc(w)}.__draws.splice(0)`);
      return [d.length, d.filter((x) => !x.seen).length];
    };
    const both = async () => ({ flat: await state(), stage: await state("frame"), draws: await Promise.all([hidden(), hidden("frame")]) });
    push(liveReel());
    await chrome.goto(base + "/");
    await until("__draws.length > 5");
    await addFrame("/stage", small);
    await until("(document.querySelector('iframe').contentWindow.__draws || []).length > 5");
    await sleep(1500);
    r.without = await both();
    push({ ...liveReel(), screen: fx });
    await until("typeof AsobiScreen === 'object' && typeof document.querySelector('iframe').contentWindow.AsobiScreen === 'object'");
    await sleep(500);
    r.with = { ...(await both()), ok: await ev("AsobiScreen.ok") };
    push({ ...liveReel(), screen: { ...fx, crt: 0.3 } }); // another reel with a screen: screen.js is there already
    await sleep(800);
    r.again = { flat: await state(), stage: await state("frame") };
    push(liveReel()); // none: the picture as it is again
    await sleep(800);
    r.after = await both();
    return r;
  }

  // The hand-written stage-3 reel on the live view and its stage window.
  async function stage3(b3) {
    const step = async (name, fn) => { try { b3[name] = await fn(); } catch (e) { b3[name] = { failed: String(e && e.stack || e) }; } };
    const sliders = (w) => ev(`[...${doc(w)}.document.querySelectorAll("input[type=range]")].map((i) => ({ label: i.getAttribute("aria-label") || "", text: (i.parentElement || i).textContent, min: i.min, max: i.max, step: i.step, value: i.value }))`);
    const setSlider = (w, v) => ev(`(() => { const i = ${doc(w)}.document.querySelector("input[type=range]"); i.value = ${JSON.stringify(String(v))}; i.dispatchEvent(new Event("input", { bubbles: true })); return i.value; })()`);
    const visible = (w, selector) => ev(`[...${doc(w)}.document.querySelectorAll(${JSON.stringify(selector)})].filter((e) => { for (let n = e; n && n.nodeType === 1; n = n.parentElement) { const s = ${doc(w)}.getComputedStyle(n); if (s.display === "none" || s.visibility === "hidden" || +s.opacity === 0) return false; } const r = e.getBoundingClientRect(); return r.width > 0 && r.height > 0; }).length`);
    const text = (w, re) => ev(`new RegExp(${JSON.stringify(re)}, "i").test(${doc(w)}.document.body.innerText || "")`);
    // The live view with its stage window at the corner, and the hand-written reel.
    push(liveReel3());
    await chrome.goto(base + "/");
    await until("__draws.length > 5");
    await addFrame("/stage", small);
    await until("(document.querySelector('iframe').contentWindow.__draws || []).length > 5");
    await sleep(2600);
    await mouse("mouseMoved", await at(30, 30));
    await step("sliders", async () => ({ flat: await sliders(), stage: await sliders("frame"), stageInputs: await ev("document.querySelector('iframe').contentWindow.document.querySelectorAll('input').length") }));
    await step("slider", async () => { // the stage follows the slider
      const set = await setSlider("", 0.8);
      const [f, s] = await Promise.all([watch(500), watch(500, "frame")]);
      return { set, flat: f.last[0], stage: s.last[0] };
    });
    await step("arrows", async () => { // an arrow moves the slider, 1 starts the toggle's react (the keys go on to the player)
      await ev(`document.querySelector("input[type=range]").value = "0.5"; document.querySelector("input[type=range]").focus()`);
      await arrow("ArrowRight", 39);
      const moved = +(await ev(`document.querySelector("input[type=range]").value`));
      await key("1");
      const [f, s] = await Promise.all([watch(800), watch(800, "frame")]);
      return { moved, toggleFlat: f.max[1], toggleStage: s.max[1] };
    });
    await step("click and hover", async () => {
      await ev(`document.activeElement && document.activeElement.blur()`);
      await click(await at(-50, -50));
      const c = await Promise.all([watch(600), watch(600, "frame")]);
      await mouse("mouseMoved", await at(50, -50));
      const h = await Promise.all([watch(600), watch(600, "frame")]);
      return { click: [c[0].max[2], c[1].max[2]], hover: [h[0].max[3], h[1].max[3]] };
    });
    await step("pause", async () => { // P stops the picture in both windows, the badge only here; the stage's page gets no new element
      const before = await nodes("frame");
      await key("p");
      const [f, s] = await Promise.all([watch(700), watch(700, "frame")]);
      const badge = await text("", "一時停止|paused");
      const stageBadge = await text("frame", "一時停止|paused");
      await key("l"); await sleep(300); // L shows the meter, L again hides it (the player keeps its rows)
      const meterFlat = await visible("", ".asobi-meter");
      await key("l"); await sleep(300);
      const gone = await visible("", ".asobi-meter");
      await key("p");
      const [f2, s2] = await Promise.all([watch(700), watch(700, "frame")]);
      return { flat: [f.draws, f.t], stage: [s.draws, s.t], badge, stageBadge, meterAdds: meterFlat - gone, stageNodes: [before, await nodes("frame")], resumed: [f2.draws, s2.draws] };
    });
    await step("no controls", async () => { // controls: false: the mouse brings the sliders and no buttons
      push({ ...liveReel3(), controls: false });
      await sleep(600);
      await mouse("mouseMoved", await at(20, 20)); await mouse("mouseMoved", await at(25, 25));
      await sleep(400);
      const r = { sliders: await visible("", "input[type=range]"), buttons: await visible("", "button") };
      push(liveReel3());
      await sleep(600);
      await mouse("mouseMoved", await at(30, 30)); await mouse("mouseMoved", await at(35, 35));
      await sleep(400);
      return { ...r, buttonsWithControls: await visible("", "button"), stageButtons: await visible("frame", "button, input") };
    });
    await step("recording", async () => { // the recording canvas is never on the page: the sliders, meter and badge are page elements
      await ev("__draws.length = 0");
      await key("r"); await sleep(1500);
      await key("l"); await key("p"); await setSlider("", 0.3); await sleep(700);
      await key("p"); await key("l"); await sleep(500);
      await key("r"); await sleep(500);
      const d = await ev("__draws.splice(0)");
      return { detached: d.filter((x) => !x.seen).length, onPage: d.filter((x) => x.seen).length };
    });

    // The stage on top, the controller a frame under it, both the window's size: pixels.
    await chrome.goto(base + "/stage");
    await until("__draws.length > 5");
    await addFrame("/", behind);
    await until("(document.querySelector('iframe').contentWindow.__draws || []).length > 5");
    await sleep(2600);
    await step("pixels", async () => {
      await frameKey("frame", "p");
      await sleep(700);
      const a = [await pixels(), await pixels("frame")];
      await sleep(2000);
      const b = [await pixels(), await pixels("frame")];
      const stopped = await Promise.all([watch(500), watch(500, "frame")]);
      return { size: [a[0].slice(0, 2), a[1].slice(0, 2)], same: a[0][2] === a[1][2], later: b[0][2] === a[0][2] && b[1][2] === a[1][2], draws: [stopped[0].draws, stopped[1].draws] };
    });
    await step("resume", async () => {
      const paused = await clockNow();
      await frameKey("frame", "p");
      const [s, f] = await Promise.all([watch(1000), watch(1000, "frame")]);
      return { from: [s.t[0] - paused.t, f.t[0] - paused.t], clock: [s.clock, f.clock], step: [s.step, f.step], rising: [s.rising, f.rising], together: await together("", "frame") };
    });
    await step("two controllers", async () => { // the stage stays with the first controller
      await addFrame("/", behind);
      await until("(document.querySelectorAll('iframe')[1].contentWindow.__draws || []).length > 5");
      await sleep(2600);
      await setSlider("frame", 0.9);
      await setSlider("frame:1", 0.1);
      const s = await watch(500);
      await setSlider("frame:1", 0.4);
      const s2 = await watch(500);
      return { first: s.last[0], later: s2.last[0] };
    });
    await step("closing", async () => {
      await ev("document.querySelectorAll('iframe')[0].remove()");
      await ev("document.querySelectorAll('iframe')[0].remove()");
      await sleep(400);
      return { stage: await watch(1500), same: (await pixels())[2] !== undefined };
    });

    // Paused while the sound moves every frame (stage 5's rehearsal, row 7): the stage on top,
    // the controller a frame under it, the music's values fed to the controller anew every
    // frame (no song, no microphone). Pixels and drives once paused, after a slider, and later.
    // The pixels are read from a copy: reading a page's canvas itself again and again can move
    // it to another rasteriser, and the stage, drawn anew at each message while paused, would
    // then differ from the controller at its edges.
    const copied = (w) => ev(`(() => { const c = ${doc(w)}.document.querySelector("canvas.asobi-canvas"), o = document.createElement("canvas");
      o.width = c.width; o.height = c.height; const g = o.getContext("2d", { willReadFrequently: true }); g.drawImage(c, 0, 0);
      const d = g.getImageData(0, 0, o.width, o.height).data; let h = 0; for (let i = 0; i < d.length; i++) h = (Math.imul(h, 31) + d[i]) | 0; return [c.width, c.height, h]; })()`);
    await step("paused sound", async () => {
      push(liveReelSound());
      await chrome.goto(base + "/stage");
      await until("__draws.length > 5");
      await addFrame("/", behind);
      await until("(document.querySelector('iframe').contentWindow.__draws || []).length > 5");
      await ev(`(() => { const w = document.querySelector("iframe").contentWindow, I = w.AsobiPlayer._internals; let n = 0;
        const go = () => { if (w.__feed === false) return I.feed("music", null); n++; const v = (i) => 0.05 + 0.45 * ((n * 7 + i * 3) % 11) / 10;
          I.feed("music", { volume: v(0), low: v(1), mid: v(2), high: v(3), pitch: v(4), bands: [v(5), v(6), v(7), v(8)] }); w.requestAnimationFrame(go); };
        w.requestAnimationFrame(go); })()`);
      await sleep(2600); // the stage says hello, the controller answers, then sends the sound every frame
      const lead = 'document.querySelector("iframe").contentWindow';
      await ev(`${lead}.__draws.length = 0`);
      await sleep(500);
      const volumes = await ev(`new Set(${lead}.__draws.map((d) => d.drive[0])).size`); // the controller's volumes drawn in 0.5 s
      const drives = async () => [await ev("__lastDraw.drive"), await ev(`${lead}.__lastDraw.drive`)];
      await frameKey("frame", "p");
      await sleep(700);
      const a = [await copied(), await copied("frame")], da = await drives();
      await setSlider("frame", 0.6);
      await sleep(500);
      const b = [await copied(), await copied("frame")], db = await drives();
      await sleep(1500);
      const c = [await copied(), await copied("frame")];
      await frameKey("frame", "p");
      await ev(`${lead}.__feed = false`);
      return { volumes, size: [a[0].slice(0, 2), a[1].slice(0, 2)], same: a[0][2] === a[1][2], drives: da,
               slid: { same: b[0][2] === b[1][2], moved: b[1][2] !== a[1][2], drives: db }, later: c[0][2] === b[0][2] && c[1][2] === b[1][2] };
    });
  }
}

// ---- --looks -----------------------------------------------------------------

async function looks([W, H, S, colour, ...files]) {
  const { launch, findChrome } = await import("./chrome-lib.mjs");
  if (!findChrome()) { console.error("Chrome not found (set CHROME=/path/to/chrome)"); return 2; }
  if (typeof WebSocket === "undefined") { console.error("this node has no WebSocket (Node 22 or later)"); return 2; }
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  // SwiftShader where Chrome has no GPU (as for --live): the effects need WebGL.
  const nogl = files[0] === "--no-webgl" && files.shift();
  const chrome = await launch({ width: +W, height: +H, scale: +S, extraArgs: nogl ? ["--disable-webgl", "--disable-3d-apis"] : ["--enable-unsafe-swiftshader"] });
  const errors = [];
  chrome.on((m) => {
    if (m.method === "Runtime.exceptionThrown") errors.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text);
    if (m.method === "Runtime.consoleAPICalled" && /error|warning/.test(m.params.type)) errors.push(JSON.stringify(m.params.args.map((a) => a.value ?? a.description)));
    if (m.method === "Log.entryAdded" && m.params.entry.level === "error") errors.push("log: " + m.params.entry.text);
  });
  await chrome.send("Log.enable");
  await chrome.send("Page.addScriptToEvaluateOnNewDocument", { source: hook() });
  const ev = chrome.evaluate;
  const until = async (expr, n = 100) => { for (let i = 0; i < n && !(await ev(expr)); i++) await sleep(50); };
  const rgb = JSON.stringify(colour.split(",").map(Number));
  const out = { looks: [] };
  let x, y;
  try {
    for (const file of files) {
      await chrome.goto(pathToFileURL(path.resolve(file)).href);
      await until("__draws.length > 0 && !!document.querySelector('canvas.asobi-canvas')");
      await sleep(700);
      const look = await ev(`(() => {
        const c = document.querySelector("canvas.asobi-canvas"), k = 24, d = c.getContext("2d").getImageData(c.width / 2 - k / 2 | 0, c.height / 2 - k / 2 | 0, k, k).data, seen = new Set(), mean = [0, 0, 0];
        for (let i = 0; i < d.length; i += 4) { seen.add(d[i] + "," + d[i + 1] + "," + d[i + 2]); for (let j = 0; j < 3; j++) mean[j] += d[i + j] / (k * k); }
        return { canvas: [c.width, c.height], painted: __lastDraw.size, colours: seen.size, mean: mean.map(Math.round), screen: typeof AsobiScreen,
                 ok: typeof AsobiScreen === "object" && AsobiScreen.ok, note: document.querySelector(".asobi-note").textContent };
      })()`);
      // where the first page shows the colour, on the page
      if (x === undefined) [x, y] = await ev(`(() => { const c = document.querySelector("canvas.asobi-canvas"), r = c.getBoundingClientRect(), [R, G, B] = ${rgb};
        const d = c.getContext("2d").getImageData(0, 0, c.width, c.height).data;
        let n = 0, sx = 0, sy = 0;
        for (let i = 0; i < d.length; i += 4) if (Math.abs(d[i] - R) <= 8 && Math.abs(d[i + 1] - G) <= 8 && Math.abs(d[i + 2] - B) <= 8) n++, sx += i / 4 % c.width, sy += i / 4 / c.width | 0;
        return [r.left + (sx / n + 0.5) * r.width / c.width, r.top + (sy / n + 0.5) * r.height / c.height]; })()`);
      await ev("__draws.length = 0");
      for (const type of ["mouseMoved", "mousePressed", "mouseReleased"]) {
        await chrome.send("Input.dispatchMouseEvent", { type, x, y, button: type === "mouseMoved" ? "none" : "left", clickCount: type === "mouseMoved" ? 0 : 1 });
      }
      await until("__draws.some((d) => d.drive.some((x) => x > 0))", 60); // a draw the click drives (3 s at most)
      look.clicked = Math.max(0, ...(await ev("__draws.splice(0)")).map((d) => Math.max(0, ...d.drive)));
      out.looks.push(look);
    }
  } catch (e) {
    out.failed = String(e && e.stack || e);
  }
  out.errors = errors;
  console.log(JSON.stringify(out, null, 1));
  chrome.close();
  return 0;
}

// ---- --saved -----------------------------------------------------------------

// The saved page FILE: what its sliders are ({ label, text, min, max, step,
// value }), whether they show once the mouse moves, and for each place the
// first slider is put at (0, 0.5, 1, 0.25, then 0 again; last, a click at
// three quarters of its track) the slider's value, the drive of every react
// in the last draw, and the area of the canvas in the colour COLOUR ("r,g,b",
// each channel within 8: the part the slider turns, its edges left out).
async function saved(file, colour) {
  const { launch, findChrome } = await import("./chrome-lib.mjs");
  if (!findChrome()) { console.error("Chrome not found (set CHROME=/path/to/chrome)"); return 2; }
  if (typeof WebSocket === "undefined") { console.error("this node has no WebSocket (Node 22 or later)"); return 2; }
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const chrome = await launch({ width: 800, height: 600 });
  const errors = [];
  chrome.on((m) => {
    if (m.method === "Runtime.exceptionThrown") errors.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text);
    if (m.method === "Runtime.consoleAPICalled" && /error|warning/.test(m.params.type)) errors.push(JSON.stringify(m.params.args.map((a) => a.value ?? a.description)));
    if (m.method === "Log.entryAdded" && m.params.entry.level === "error") errors.push("log: " + m.params.entry.text);
  });
  await chrome.send("Log.enable");
  await chrome.send("Page.addScriptToEvaluateOnNewDocument", { source: hook() });
  const ev = chrome.evaluate;
  const until = async (expr, n = 100) => { for (let i = 0; i < n && !(await ev(expr)); i++) await sleep(50); };
  const rgb = JSON.stringify((colour || "0,0,0").split(",").map(Number));
  const area = () => ev(`(() => { const c = document.querySelector("canvas.asobi-canvas"), d = c.getContext("2d").getImageData(0, 0, c.width, c.height).data, [r, g, b] = ${rgb};
    let n = 0; for (let i = 0; i < d.length; i += 4) if (Math.abs(d[i] - r) <= 8 && Math.abs(d[i + 1] - g) <= 8 && Math.abs(d[i + 2] - b) <= 8) n++; return n; })()`);
  const slider = `document.querySelector("input[type=range]")`;
  const step = async (value) => {
    await sleep(400); // a few frames
    const last = await ev("__lastDraw");
    return { value, slider: +(await ev(`${slider}.value`)), drive: last.drive, area: await area() };
  };
  const out = {};
  try {
    await chrome.goto(pathToFileURL(path.resolve(file)).href);
    await until("__draws.length > 0 && !!document.querySelector('canvas.asobi-canvas')");
    out.sliders = await ev(`[...document.querySelectorAll("input[type=range]")].map((i) => ({ label: i.getAttribute("aria-label") || "", text: (i.parentElement || i).textContent, min: i.min, max: i.max, step: i.step, value: i.value }))`);
    out.hidden = await ev(`!document.querySelector(".asobi-knobs.asobi-on")`);
    await chrome.send("Input.dispatchMouseEvent", { type: "mouseMoved", x: 400, y: 300, button: "none" });
    await chrome.send("Input.dispatchMouseEvent", { type: "mouseMoved", x: 420, y: 310, button: "none" });
    await until(`!!document.querySelector(".asobi-knobs.asobi-on input[type=range]")`);
    out.shown = await ev(`!!document.querySelector(".asobi-knobs.asobi-on input[type=range]")`);
    out.steps = [];
    for (const value of [0, 0.5, 1, 0.25, 0]) {
      await ev(`(() => { const i = ${slider}; i.value = ${JSON.stringify(String(value))}; i.dispatchEvent(new Event("input", { bubbles: true })); })()`);
      out.steps.push(await step(value));
    }
    await sleep(500); // the knobs fade in again (a mouse move, the click's own)
    const [x, y] = await ev(`(() => { const r = ${slider}.getBoundingClientRect(); return [r.left + r.width * 0.75, r.top + r.height / 2]; })()`);
    for (const type of ["mouseMoved", "mousePressed", "mouseReleased"]) {
      await chrome.send("Input.dispatchMouseEvent", { type, x, y, button: type === "mouseMoved" ? "none" : "left", clickCount: type === "mouseMoved" ? 0 : 1 });
    }
    out.click = await step("click");
  } catch (e) {
    out.failed = String(e && e.stack || e);
  }
  out.errors = errors;
  console.log(JSON.stringify(out, null, 1));
  chrome.close();
  return 0;
}

// ---- --canvas-worker ---------------------------------------------------------
// The stage window's worker (site/stage/reel-worker.js) as a built site has it,
// in plain Node with a pretend channel: a Canvas reel goes through AsobiCheck
// and its checked copy (without its song) goes to the main thread; a broken
// one is answered null; an SVG Reel goes through AsobiSafeReel as before; the
// same Reel twice is taken once; a Canvas reel has no frames to ask for.
// Beside it, the copy the 3D art's player is given (reel-tools.js stageCopy:
// only numbers change, and check.js passes it) and the times an extent is
// measured at (extent.js TIMES).
async function canvasWorker(site, dir) {
  const out = [], channels = [];
  globalThis.self = globalThis;
  globalThis.postMessage = (m) => out.push(m);
  globalThis.BroadcastChannel = class { constructor(name) { this.name = name; channels.push(this); } postMessage() {} close() {} };
  const stage = path.join(site, partsOf(site), "stage");
  const T = await import(pathToFileURL(path.join(stage, "reel-tools.js")).href);
  const X = await import(pathToFileURL(path.join(stage, "extent.js")).href);
  await import(pathToFileURL(path.join(stage, "reel-worker.js")).href);
  const read = (name) => fs.readFileSync(path.join(dir, `${name}.json`), "utf8");
  const channel = channels.find((c) => c.name === "asobi-stage-reel");
  const take = (seq, json, more = {}) => {
    const n = out.length;
    channel.onmessage({ data: { type: "reel", seq, json, frames: 1, fps: 60, parts: false, at: Date.now(), ...more } });
    return out.slice(n);
  };
  const ask = (q) => { const n = out.length; self.onmessage({ data: q }); return out.slice(n).map((a) => ({ ...a, blob: a.blob ? a.blob.type : a.blob })); };
  const ready = out.slice();
  const canvas = take("c1", read("canvas")), broken = take("c2", read("broken")), svg = take("s1", read("svg")), again = take("c1", read("canvas"));
  const { song, ...sent } = JSON.parse(read("canvas"));
  // The same reel with its fields in another order: canvas: true says which check, as the playground sends it.
  const { asobi, ...others } = sent, reordered = JSON.stringify({ ...others, asobi });
  const told = take("c3", reordered, { canvas: true }), untold = take("c4", reordered);
  const copy = canvas[1] && canvas[1].canvas;
  const sorted = (v) => JSON.stringify(v, (k, x) => (x && typeof x === "object" && !Array.isArray(x) ? Object.fromEntries(Object.entries(x).sort()) : x));
  const changed = (a, b) => [...new Set([...Object.keys(a), ...Object.keys(b)])].filter((k) => sorted(a[k]) !== sorted(b[k])).sort();
  const box = [-500, -400, 1000, 800], bare = copy && T.stageCopy(copy, box, false), full = copy && T.stageCopy(copy, box, true);
  const passes = (r) => { try { return !!self.AsobiCheck.reel(JSON.parse(JSON.stringify(r))); } catch { return false; } };
  console.log(JSON.stringify({
    ready,
    canvas: {
      told: canvas[0], type: canvas[1] && canvas[1].type, seq: canvas[1] && canvas[1].seq, about: canvas[1] && canvas[1].about,
      hadSong: !!song, songLeft: copy ? "song" in copy : null, same: copy ? sorted(copy) === sorted(sent) : false,
    },
    broken: broken.map((m) => ({ type: m.type, canvas: m.canvas === undefined ? undefined : m.canvas, about: m.about })),
    svg: svg.map((m) => ({ type: m.type, canvas: m.canvas, about: m.about })),
    told: told.map((m) => ({ type: m.type, canvas: m.type === "reel" ? m.canvas : !!m.canvas, about: m.about })),
    untold: untold.map((m) => ({ type: m.type, canvas: m.type === "reel" ? m.canvas : !!m.canvas, about: m.about })),
    again: again.length,
    asks: {
      frame: ask({ id: 1, type: "frame", seq: "c1", i: 0, box: [0, 0, 1, 1], withBackground: true, w: 8, h: 8 }),
      probe: ask({ id: 2, type: "probe", seq: "c1", indices: [0], view: [0, 0, 1, 1], pw: 8, ph: 8 }),
      player: ask({ id: 3, type: "player", seq: "c1" }),
      full: ask({ id: 4, type: "full", seq: "c1" }),
      svgFrame: ask({ id: 5, type: "frame", seq: "s1", i: 0, box: [0, 0, 1, 1], withBackground: true, w: 8, h: 8 }),
    },
    copy: copy && { passes: passes(bare), changed: changed(copy, bare), view: bare.view, background: bare.background, kept: changed(copy, full), original: sorted(copy) === sorted(sent) },
    times: X.TIMES,
    prefix: { canvas: T.CANVAS_JSON.test(read("canvas")), stringified: T.CANVAS_JSON.test(JSON.stringify(copy)), svg: T.CANVAS_JSON.test(read("svg")) },
  }));
  return 0;
}

// ---- --stage-canvas ----------------------------------------------------------
// A built site, served as Cloudflare Pages serves it (an address without .html
// is the page; every answer with the site's CSP, from _headers), and under
// /__lead/ a stand-in for the playground beside the stage window, both in
// frames of one page (one origin: the channels reach). The site's logo takes a
// second to come, as a big photo does on a slow line; never.svg hangs.
function siteServer(site, dir) {
  const csp = fs.readFileSync(path.join(site, "_headers"), "utf8").match(/^\s+Content-Security-Policy: (.*)$/m)[1];
  const TYPES = { ".html": "text/html", ".js": "text/javascript", ".mjs": "text/javascript", ".css": "text/css", ".json": "application/json",
    ".svg": "image/svg+xml", ".png": "image/png", ".jpg": "image/jpeg", ".wav": "audio/wav", ".mp4": "video/mp4", ".wasm": "application/wasm", ".txt": "text/plain" };
  const answer = (res, type, body) => {
    res.writeHead(200, { "content-type": type + (/^text|json|javascript/.test(type) ? "; charset=utf-8" : ""), "content-security-policy": csp, "cache-control": "no-store" });
    res.end(body);
  };
  const lead = {
    "both.html": ["text/html", `<!doctype html><meta charset="utf-8"><title>stage check</title><link rel="icon" href="data:,">
<style>body{margin:0;background:#222}iframe{border:0;display:block;float:left}</style>
<iframe id="lead" src="/__lead/lead.html" width="360" height="300"></iframe>
<iframe id="stage" src="/stage?lang=en#flat" width="960" height="540"></iframe>`],
    "lead.html": ["text/html", `<!doctype html><meta charset="utf-8"><title>lead</title><link rel="icon" href="data:,">
<div id="art" style="width:340px;height:280px"></div>
<script src="/${partsOf(site)}/check.js"></script><script src="/${partsOf(site)}/paint.js"></script><script src="/${partsOf(site)}/screen.js"></script>
<script src="/${partsOf(site)}/player.js"></script><script src="/__lead/lead.js"></script>`],
    "lead.js": ["text/javascript", `// The playground's side of the stage window, as DESIGN.md section 16 has it
// (and site/assets/playground.js does): its player leads the stage on every
// hello and here; setup and code on hello; the Reel on its own channel, sent
// again when the stage's hello names another. A photo chosen in the playground
// ("user/ID") is the site's marbles here: the stage gets it next to the Reel.
(() => {
  const urls = new Map();
  const player = AsobiPlayer.mount(document.getElementById("art"), { controls: true, keys: false, language: "en", image: (src) => urls.get(src) });
  const channel = new BroadcastChannel("asobi-stage"), reels = new BroadcastChannel("asobi-stage-reel");
  const post = (m) => channel.postMessage(m);
  let now = null;
  const postReel = () => now && reels.postMessage({ type: "reel", seq: now.seq, json: now.json, frames: 1, fps: 60, parts: false, at: Date.now(), canvas: true, photos: now.photos });
  window.__heard = [];
  channel.onmessage = ({ data: m }) => {
    if (!m || (m.type !== "hello" && m.type !== "here")) return;
    __heard.push({ type: m.type, seq: m.seq, at: performance.now() });
    if (m.type === "hello") {
      post({ type: "setup", lang: "en", hidden: false, words: ["circle"] });
      if (now) post({ type: "code", code: now.code });
      if (now && m.seq !== now.seq) postReel();
    }
    player.lead(post);
  };
  window.__show = async (name, seq) => {
    const json = await (await fetch("/__lead/reels/" + name + ".json")).text();
    const reel = JSON.parse(json), photos = {};
    for (const { id, src } of (reel.images || []).filter((image) => image.src.startsWith("user/"))) {
      photos[id] = await (await fetch("/assets/marbles.jpg")).blob();
      urls.set(src, URL.createObjectURL(photos[id]));
    }
    player.update(reel);
    now = { seq, json, code: reel.code, photos };
    post({ type: "code", code: reel.code });
    postReel();
    return true;
  };
  window.__say = (m) => { post(m); return true; };
  window.__knob = (value) => {
    const r = document.querySelector("#art input[type=range]");
    if (!r) return false;
    r.value = String(value);
    r.dispatchEvent(new Event("input", { bubbles: true }));
    return true;
  };
})();
`],
  };
  return http.createServer((req, res) => {
    const u = decodeURIComponent(req.url.split("?")[0]);
    if (u.startsWith("/__lead/reels/")) {
      const name = u.slice(14);
      if (/^[a-z]+\.json$/.test(name) && fs.existsSync(path.join(dir, name))) return answer(res, "application/json", fs.readFileSync(path.join(dir, name)));
    } else if (u.startsWith("/__lead/") && lead[u.slice(8)]) {
      return answer(res, ...lead[u.slice(8)]);
    } else {
      if (u === "/assets/never.svg") return;
      let file = path.join(site, u.endsWith("/") ? u + "index.html" : u);
      if (!path.extname(file) && fs.existsSync(file + ".html")) file += ".html";
      if (file.startsWith(path.resolve(site) + path.sep) && fs.existsSync(file) && fs.statSync(file).isFile()) {
        const send = () => answer(res, TYPES[path.extname(file)] || "application/octet-stream", fs.readFileSync(file));
        return u === "/assets/logo.svg" ? void setTimeout(send, 1000) : send();
      }
    }
    process.stderr.write(`404 ${u}\n`);
    res.writeHead(404, { "content-security-policy": csp });
    res.end();
  });
}

// Before the page's scripts, in every frame: each player mounted, whether it
// is the 3D art's hidden one (.stage-art) or the flat one, and what it is
// given (update: the reel as JSON; follow: the type and its answer); each
// draw of a Canvas reel (on whose canvas, with what drive); what is said on
// the stage channel (a listener of its own: the stage's own hellos reach it
// too); and the pixels of a canvas over a paper (n x n, scaled down).
function stageHook() {
  return `(() => {
  let realPaint, realPlayer;
  const art = (el) => !!(el && el.closest && el.closest(".stage-art"));
  window.__updates = []; window.__follows = []; window.__draws = []; window.__said = [];
  const keep = (list, item, n) => { if (list.length > n) list.splice(0, n / 2); list.push(item); };
  try {
    const bc = new BroadcastChannel("asobi-stage");
    bc.onmessage = ({ data: m }) => keep(__said, { at: performance.now(), type: m && m.type, seq: m && m.seq, id: m && m.id }, 4000);
  } catch {}
  Object.defineProperty(window, "AsobiPaint", { configurable: true, get: () => realPaint, set(v) {
    realPaint = { ...v, prepare(...given) {
      const pic = v.prepare(...given), draw = pic.draw;
      pic.draw = function (ctx, w, h, o) {
        const c = ctx.canvas;
        keep(__draws, { at: performance.now(), art: art(c), live: !!(c && c.isConnected), drive: Array.from((o && o.drive) || []), t: o && o.t }, 4000);
        return draw.call(this, ctx, w, h, o);
      };
      return pic;
    } };
  } });
  Object.defineProperty(window, "AsobiPlayer", { configurable: true, get: () => realPlayer, set(v) {
    realPlayer = { ...v, mount(el, opts) {
      const p = v.mount(el, opts), who = art(el) ? "art" : "flat", update = p.update, follow = p.follow;
      p.update = (r) => { keep(__updates, { who, at: performance.now(), json: r ? JSON.stringify(r) : null }, 400); return update.call(p, r); };
      p.follow = (m) => { const ok = follow.call(p, m); keep(__follows, { who, type: m && m.type, id: m && m.id, ok, at: performance.now() }, 4000); return ok; };
      return p;
    } };
  } });
  window.__paper = (sel, box, paper, n, nearest) => {
    const c = document.querySelector(sel);
    if (!c || !c.width || !c.height) return null;
    const W = c.width, H = c.height, s = Math.min(W / box[2], H / box[3]), ox = (W - box[2] * s) / 2, oy = (H - box[3] * s) / 2;
    const g = document.createElement("canvas");
    g.width = g.height = n;
    const x = g.getContext("2d", { willReadFrequently: true });
    // nearest: the one pixel in the middle of each cell. A smoothed edge cell also takes in pixels
    // just outside the paper, which a software canvas (Linux CI) blends in more than a GPU one.
    if (nearest) x.imageSmoothingEnabled = false;
    else x.imageSmoothingQuality = "high";
    x.drawImage(c, ox + (paper[0] - box[0]) * s, oy + (paper[1] - box[1]) * s, paper[2] * s, paper[3] * s, 0, 0, n, n);
    return Array.from(x.getImageData(0, 0, n, n).data);
  };
})();`;
}

async function stageCanvas(site, dir) {
  const { launch, findChrome } = await import("./chrome-lib.mjs");
  if (!findChrome()) { console.error("Chrome not found (set CHROME=/path/to/chrome)"); return 2; }
  if (typeof WebSocket === "undefined") { console.error("this node has no WebSocket (Node 22 or later)"); return 2; }
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const reel = (name) => JSON.parse(fs.readFileSync(path.join(dir, `${name}.json`), "utf8"));
  const server = siteServer(path.resolve(site), path.resolve(dir));
  await new Promise((r) => server.listen(+process.env.ASOBI_CHECK_PORT || 0, "127.0.0.1", r));
  const base = `http://127.0.0.1:${server.address().port}`;
  // WebGL where there is no GPU: SwiftShader, as for --live
  const chrome = await launch({ width: 1340, height: 860, extraArgs: ["--enable-unsafe-swiftshader"] });
  const errors = [];
  chrome.on((m) => {
    if (m.method === "Runtime.exceptionThrown") errors.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text);
    if (m.method === "Runtime.consoleAPICalled" && m.params.type === "error") errors.push(JSON.stringify(m.params.args.map((a) => a.value ?? a.description)));
    if (m.method === "Log.entryAdded" && m.params.entry.level === "error") errors.push("log: " + m.params.entry.text);
  });
  await chrome.send("Log.enable");
  await chrome.send("Page.addScriptToEvaluateOnNewDocument", { source: stageHook() });
  const ev = chrome.evaluate;
  const L = "document.getElementById('lead').contentWindow", S = "document.getElementById('stage').contentWindow";
  const until = async (expr, ms = 15000) => { const end = Date.now() + ms; while (Date.now() < end) { if (await ev(expr)) return true; await sleep(50); } return false; };
  const key = (k) => ev(`${S}.dispatchEvent(new KeyboardEvent("keydown", { key: ${JSON.stringify(k)} }))`);
  const stats = () => ev(`${S}.asobiStage.stats()`);
  const artUpdates = () => ev(`${S}.__updates.filter((u) => u.who === "art").map((u) => JSON.parse(u.json))`);
  const lastArt = async (code) => (await artUpdates()).filter((r) => r.code === code).pop() || null;
  const shown = (code) => `${S}.__updates.some((u) => u.who === "art" && JSON.parse(u.json).code === ${JSON.stringify(code)})`;
  const diff = (a, b) => (a && b && a.length === b.length ? a.reduce((s, x, i) => s + Math.abs(x - b[i]), 0) / a.length : null);
  const alpha = (px) => px && { clear: px.filter((x, i) => i % 4 === 3 && x < 8).length, solid: px.filter((x, i) => i % 4 === 3 && x > 247).length };
  // The stage's own clock (an iframe's performance.now() starts later than the page's).
  const now = () => ev(`${S}.performance.now()`);
  // The art's frames noted since t, once there are n of them: a machine with no GPU (Linux CI)
  // draws the 3D views only a frame or two a second, so a short window can hold none.
  const framesSince = async (t, n = 5) => {
    await until(`${S}.asobiStage.artTimes(${t}).length >= ${n}`, 20000);
    return ev(`${S}.asobiStage.artTimes(${t}).length`);
  };
  const out = {};
  try {
    await chrome.goto(`${base}/__lead/both.html`);
    await until(`${S}.asobiStage && ${L}.__show`);
    // Flat (0): the still picture, by the flat player.
    const still = reel("still");
    await ev(`${L}.__show("still", "seq-still")`);
    out.flat = { shown: await until(`${S}.asobiStage.stats().reel.seq === "seq-still" && ${S}.__draws.some((d) => d.live && !d.art)`) };
    const flatFrom = await now();
    await sleep(600);
    const flatPx = await ev(`${S}.__paper("#flat canvas.asobi-canvas", ${JSON.stringify(still.view)}, ${JSON.stringify(still.view)}, 16)`);
    const flatDots = await ev(`${S}.__paper("#flat canvas.asobi-canvas", ${JSON.stringify(still.view)}, ${JSON.stringify(still.view)}, 16, true)`);
    out.flat.mode = await ev(`${S}.asobiStage.mode`);
    out.flat.artTimes = await framesSince(flatFrom);
    // Uyuni (1): the hidden player's canvas is the paper's texture, uploaded in every frame.
    await key("1");
    out.uyuni = { shown: await until(`${S}.asobiStage.mode === "uyuni" && (${S}.asobiStage.stats().frames3d || {}).source === "canvas" && ${S}.asobiStage.stats().frames3d.canvas.uploads > 20`, 60000) };
    const uyuniFrom = await now();
    await sleep(300);
    const onArt = await lastArt(still.code);
    const artPx = onArt && await ev(`${S}.__paper(".stage-art canvas.asobi-canvas", ${JSON.stringify(onArt.view)}, ${JSON.stringify(still.view)}, 16)`);
    const artDots = onArt && await ev(`${S}.__paper(".stage-art canvas.asobi-canvas", ${JSON.stringify(onArt.view)}, ${JSON.stringify(still.view)}, 16, true)`);
    const s1 = await stats();
    out.uyuni = { ...out.uyuni, diff: diff(flatPx, artPx), flatAlpha: alpha(flatDots), artAlpha: alpha(artDots), canvas: s1.frames3d.canvas,
      artTimes: await framesSince(uyuniFrom), mounts: await ev(`${S}.__updates.filter((u) => u.who === "art").length`) };
    // B: the background goes (only that number in the copy), and comes back. The hidden player
    // draws the new copy in a later frame, so wait for the paper to show through (or not).
    const artDotsOf = (view, paper = still.view) => `${S}.__paper(".stage-art canvas.asobi-canvas", ${JSON.stringify(view)}, ${JSON.stringify(paper)}, 16, true)`;
    const clearOf = (view, paper) => `((px) => (px ? px.filter((x, i) => i % 4 === 3 && x < 8).length : -1))(${artDotsOf(view, paper)})`;
    const n0 = (await artUpdates()).length;
    // The B key writes the address (#uyuni&bg=off, then #uyuni).
    const hashes = [];
    await key("b");
    hashes.push(await ev(`${S}.location.hash`));
    await until(`${S}.__updates.filter((u) => u.who === "art").length > ${n0}`);
    const bare = await lastArt(still.code);
    await until(`${clearOf(bare.view)} > 0`, 20000);
    const barePx = await ev(artDotsOf(bare.view));
    await key("b");
    hashes.push(await ev(`${S}.location.hash`));
    await until(`${S}.__updates.filter((u) => u.who === "art").length > ${n0 + 1}`);
    const back = await lastArt(still.code);
    await until(`${clearOf(back.view)} === 0`, 20000);
    const backPx = await ev(artDotsOf(back.view));
    const keys = (a, b) => [...new Set([...Object.keys(a), ...Object.keys(b)])].filter((k) => JSON.stringify(a[k]) !== JSON.stringify(b[k])).sort();
    out.background = { off: bare.background, on: back.background, changed: keys(onArt, bare), backChanged: keys(onArt, back), offAlpha: alpha(barePx), onAlpha: alpha(backPx), hashes };
    // The records drop their oldest half past 4000 (keep), and a slow stage (Linux CI) reaches that
    // mid-step, so what came after a moment is found by its time on the stage's clock, not its index.
    // A new reel: shown, then one hello; the playground's slider reaches the art.
    const saidFrom = await now();
    const slider = reel("slider");
    await ev(`${L}.__show("slider", "seq-slider")`);
    out.slider = { shown: await until(shown(slider.code), 60000) };
    const hellos = `${S}.__said.filter((m) => m.at > ${saidFrom} && m.type === "hello")`;
    await until(`${hellos}.length > 0`, 20000);
    await sleep(1500); // and no second one
    out.slider.hellos = await ev(`${hellos}.map((m) => m.seq)`);
    await ev(`${L}.__knob(0.7)`);
    out.slider.followed = await until(`${S}.__draws.some((d) => d.art && d.drive.some((x) => Math.abs(x - 0.7) < 1e-9))`, 30000);
    // What the stage takes from the channel: the five types, checked by follow.
    const id = await ev(`${S}.__said.filter((m) => m.type === "clock").pop().id`);
    const hereFrom = await now();
    await until(`${S}.__said.some((m) => m.at > ${hereFrom} && m.type === "here")`, 5000); // just after the lead's resend
    await sleep(150);
    const sayFrom = await now();
    await ev(`${L}.__say({ type: "evil", id: ${JSON.stringify(id)}, sliders: { size: 0.1 } })`);
    await ev(`${L}.__say({ type: "values", id: ${JSON.stringify("x".repeat(33))}, sliders: { size: 0.9 }, mouse: null })`);
    // Said again until the art draws with it: at every here (2 s) the lead's own player says its
    // slider (0.7) again, and a stage with no GPU (Linux CI) may draw no frame in between.
    const sayQuarter = () => ev(`${L}.__say({ type: "values", id: ${JSON.stringify(id)}, sliders: { size: 0.25, evil: 1 }, mouse: null })`);
    const drewQuarter = `${S}.__draws.some((d) => d.at > ${sayFrom} && d.art && d.drive.some((x) => Math.abs(x - 0.25) < 1e-9))`;
    let quarter = false;
    for (const end = Date.now() + 20000; !quarter && Date.now() < end; ) {
      await sayQuarter();
      await sleep(100);
      quarter = await ev(drewQuarter);
    }
    const follows = await ev(`${S}.__follows.filter((f) => f.at > ${sayFrom})`);
    out.follow = {
      id: id.length, quarter, types: [...new Set(await ev(`${S}.__follows.map((f) => f.type)`))].sort(),
      evil: follows.some((f) => f.type === "evil"), long: follows.filter((f) => f.id && f.id.length > 32).map((f) => f.ok),
      ninety: await ev(`${S}.__draws.some((d) => d.at > ${sayFrom} && d.drive.some((x) => Math.abs(x - 0.9) < 1e-9))`),
    };
    // Back to flat (0): the flat player starts in step (what the lead said last).
    await ev(`${L}.__knob(0.6)`);
    await until(`${S}.__draws.some((d) => d.art && d.drive.some((x) => Math.abs(x - 0.6) < 1e-9))`, 20000);
    const flatFromAgain = await now();
    await key("0");
    const flatDraws = `${S}.__draws.filter((d) => d.at > ${flatFromAgain} && d.live && !d.art)`;
    await until(`${flatDraws}.length > 3`);
    out.flatAgain = { mode: await ev(`${S}.asobiStage.mode`), first: (await ev(flatDraws))[0].drive, art: (await stats()).frames3d.canvas.player };
    // The address changed by hand, as a script filming the stage changes it: #flat to #uyuni&bg=off
    // at once is Uyuni, its art drawn without the background, and the address stays as written.
    // (The background's toggle wrote the mode on show into it before the new mode was read, and
    // the stage stayed flat.) Then #flat, the way back: flat, with the background.
    const addressFrom = await now(), from = await ev(`${S}.location.hash`);
    const sliderArt = `${S}.__updates.filter((u) => u.at > ${addressFrom} && u.who === "art").map((u) => JSON.parse(u.json)).filter((r) => r.code === ${JSON.stringify(slider.code)}).pop()`;
    await ev(`${S}.location.hash = "#uyuni&bg=off"`);
    const bareShown = await until(`${S}.asobiStage.mode === "uyuni" && ((r) => !!r && JSON.stringify(r.background) === "[0,0,0,0]")(${sliderArt})`, 60000);
    const bareSlider = await ev(`${sliderArt} || null`);
    if (bareSlider) await until(`${clearOf(bareSlider.view, slider.view)} > 0`, 20000);
    out.address = { from, shown: bareShown, mode: await ev(`${S}.asobiStage.mode`), hash: await ev(`${S}.location.hash`),
      withBackground: (await stats()).withBackground, background: bareSlider && bareSlider.background,
      offAlpha: bareSlider && alpha(await ev(artDotsOf(bareSlider.view, slider.view))) };
    await ev(`${S}.location.hash = "#flat"`);
    await until(`${S}.asobiStage.mode === "flat" && ${S}.asobiStage.stats().withBackground`, 20000);
    out.address.back = { mode: await ev(`${S}.asobiStage.mode`), hash: await ev(`${S}.location.hash`), withBackground: (await stats()).withBackground };
    // Fog (2) with screen effects: the reel reaches the hidden player with its screen.
    await key("2");
    await until(`${S}.asobiStage.mode === "fog" && (${S}.asobiStage.stats().frames3d.canvas.player)`, 60000);
    const screen = reel("screen");
    await ev(`${L}.__show("screen", "seq-screen")`);
    out.screen = { shown: await until(shown(screen.code), 60000) };
    const onScreen = await lastArt(screen.code);
    out.screen = { ...out.screen, sent: screen.screen, got: onScreen && onScreen.screen, loaded: await until(`!!${S}.AsobiScreen`, 20000) };
    // A picture drawn past its paper: the art's view is its extent.
    const spill = reel("spill");
    await ev(`${L}.__show("spill", "seq-spill")`);
    out.spill = { shown: await until(shown(spill.code), 60000) };
    const onSpill = await lastArt(spill.code);
    await until(`(${S}.asobiStage.stats().frames3d.extent || {}).spills`, 20000);
    out.spill = { ...out.spill, paper: spill.view, view: onSpill && onSpill.view, extent: (await stats()).frames3d.extent };
    // Photos past the paper's edges, 80 wide and 120 to each side (the paper ends at 100): they count
    // in the extent, the one that takes its time too, and the art shows them, the parts past the paper
    // too: on how many of 16 x 16 looks at such a part there is something else than the black background.
    const photos = reel("photos");
    await ev(`${L}.__show("photos", "seq-photos")`);
    out.photos = { shown: await until(shown(photos.code), 60000) };
    const onPhotos = await lastArt(photos.code);
    const held = (x) => `((px) => (px ? px.filter((v, i) => i % 4 === 3 && v > 247 && px[i - 1] + px[i - 2] + px[i - 3] > 30).length : -1))(${artDotsOf(onPhotos.view, [x, -40, 60, 80])})`;
    await until(`${held(100)} > 200 && ${held(-160)} > 50`, 20000);
    out.photos = { ...out.photos, paper: photos.view, view: onPhotos.view, held: { right: await ev(held(100)), left: await ev(held(-160)) } };
    // A photo that never comes, on a line that hangs: the rest of the picture is shown without it.
    const late = reel("late");
    await ev(`${L}.__show("late", "seq-late")`);
    out.late = { shown: await until(shown(late.code), 20000), view: ((await lastArt(late.code)) || {}).view };
    // bye { id }: the playground's player leaving (to follow); bye: the playground closed (not to follow).
    const byeFrom = await now(), closed = (await stats()).reel.closed;
    const byes = `${S}.__follows.filter((f) => f.at > ${byeFrom} && f.type === "bye")`;
    await ev(`${L}.__say({ type: "bye", id: ${JSON.stringify(id)} })`);
    await until(`${byes}.length > 0`, 20000);
    const playerBye = { follows: await ev(`${byes}.map((f) => f.ok)`), closed: (await stats()).reel.closed - closed };
    await ev(`${L}.__say({ type: "bye" })`);
    await until(`${S}.asobiStage.stats().reel.closed > ${closed}`, 20000);
    await sleep(200);
    out.bye = { player: playerBye, page: { closed: (await stats()).reel.closed - closed, follows: await ev(`${byes}.filter((f) => typeof f.id !== "string").length`) } };
    out.stats = await stats();
  } catch (e) {
    out.failed = String((e && e.stack) || e);
  }
  out.errors = errors;
  console.log(JSON.stringify(out));
  chrome.close();
  server.close();
  return 0;
}
