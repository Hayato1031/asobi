// Checks the stage window's SVG tools (site/stage/svgframe.js) on real asobi
// output, and the grain finding (grain.js) and the side view's code palettes
// (code.js), both from lib/asobi/web, in plain Node, from a built site, where
// they all sit side by side in assets/stage/:
//
//   node test/web/stage-check.mjs <_site/assets/stage/svgframe.js> <frames.json>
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
import fs from "node:fs";
import http from "node:http";
import path from "node:path";
import { pathToFileURL } from "node:url";
if (process.argv[2] === "--live") process.exit(await live(process.argv[3] || "lib/asobi/web"));
if (process.argv[2] === "--saved") process.exit(await saved(process.argv[3], process.argv[4]));
if (process.argv[2] === "--looks") process.exit(await looks(process.argv.slice(3)));
const [lib, data] = process.argv.slice(2);
const { stripGrain, restFrame, frameSvg, withoutBackground, withoutGrainAtEnd, reelWithoutGrain, withViewBox, withBackgroundBox } = await import(pathToFileURL(lib).href);
const { grainAtEnd } = await import(new URL("./grain.js", pathToFileURL(lib)).href);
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
  const FILES = ["flat.js", "flat.css", "grain.js", "code.js", "subtitles.js", "side.js", "tint.js", "check.js", "paint.js", "screen.js"];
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
