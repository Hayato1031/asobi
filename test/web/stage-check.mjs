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
import fs from "node:fs";
import http from "node:http";
import path from "node:path";
import { pathToFileURL } from "node:url";
if (process.argv[2] === "--live") process.exit(await live(process.argv[3] || "lib/asobi/web"));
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

// Before the page's scripts: every draw of a Canvas reel, as AsobiPaint is asked.
function hook() {
  return `(() => {
  let real;
  window.__draws = []; window.__prepared = 0;
  Object.defineProperty(window, "AsobiPaint", { configurable: true, get: () => real, set(v) {
    real = { ...v, prepare(reel) {
      const pic = v.prepare(reel), draw = pic.draw;
      __prepared++;
      pic.draw = function (ctx, w, h, o) {
        if (__draws.length > 3000) __draws.splice(0, 1500);
        __draws.push({ at: performance.now(), t: o.t, drive: Array.from(o.drive || []), view: o.view && Array.from(o.view) });
        return draw.call(this, ctx, w, h, o);
      };
      return pic;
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
  const FILES = ["flat.js", "flat.css", "grain.js", "code.js", "subtitles.js", "side.js", "tint.js", "check.js", "paint.js"];
  const streams = new Set(), reel = JSON.stringify(liveReel());
  const server = http.createServer((req, res) => {
    const u = req.url.split("?")[0], name = u.slice(5);
    if (u === "/" || u === "/stage") { res.writeHead(200, { "content-type": "text/html; charset=utf-8" }); res.end(page); }
    else if (u.startsWith("/web/") && FILES.includes(name)) {
      res.writeHead(200, { "content-type": (name.endsWith(".css") ? "text/css" : "text/javascript") + "; charset=utf-8" });
      res.end(fs.readFileSync(path.join(web, name)));
    } else if (u === "/words") { res.writeHead(200, { "content-type": "application/json" }); res.end('["circle","spin"]'); }
    else if (u === "/events") {
      res.writeHead(200, { "content-type": "text/event-stream; charset=utf-8", "cache-control": "no-store" });
      res.write(`data: ${reel}\n\n`);
      streams.add(res);
      req.on("close", () => streams.delete(res));
    } else { res.writeHead(404); res.end(); }
  });
  await new Promise((r) => server.listen(0, "127.0.0.1", r));
  const base = `http://127.0.0.1:${server.address().port}`;
  const chrome = await launch({ width: 1280, height: 800 });
  const errors = [];
  chrome.on((m) => {
    if (m.method === "Runtime.exceptionThrown") errors.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text);
    if (m.method === "Runtime.consoleAPICalled" && /error|warning/.test(m.params.type)) errors.push(JSON.stringify(m.params.args.map((a) => a.value ?? a.description)));
    if (m.method === "Log.entryAdded" && m.params.entry.level === "error") errors.push("log: " + m.params.entry.text);
  });
  await chrome.send("Log.enable");
  await chrome.send("Page.addScriptToEvaluateOnNewDocument", { source: hook() });
  const ev = chrome.evaluate;
  const until = async (expr) => { for (let i = 0; i < 100 && !(await ev(expr)); i++) await sleep(50); };
  const mouse = (type, [x, y]) => chrome.send("Input.dispatchMouseEvent", { type, x, y, button: type === "mouseMoved" ? "none" : "left", clickCount: type === "mouseMoved" ? 0 : 1 });
  const click = async (xy) => { await mouse("mouseMoved", xy); await mouse("mousePressed", xy); await mouse("mouseReleased", xy); };
  const key = async (k) => {
    const p = { key: k, text: k, code: "Key" + k.toUpperCase(), windowsVirtualKeyCode: k.toUpperCase().charCodeAt(0) };
    await chrome.send("Input.dispatchKeyEvent", { type: "keyDown", ...p });
    await chrome.send("Input.dispatchKeyEvent", { type: "keyUp", ...p });
  };
  // A window's draws for ms (w: the page, or its frame), summed up: how many,
  // the clock (rising, how far against the real time), each react's largest
  // and last drive, the view drawn.
  const doc = (w) => (w === "frame" ? "document.querySelector('iframe').contentWindow" : "window");
  const watch = async (ms, w) => {
    await ev(`${doc(w)}.__draws.length = 0`);
    await sleep(ms);
    const d = await ev(`${doc(w)}.__draws.splice(0)`), t = d.map((x) => x.t), last = d[d.length - 1];
    return { draws: d.length, rising: t.every((x, i) => i === 0 || x > t[i - 1]), clock: d.length > 1 ? +((t[t.length - 1] - t[0]) / ((last.at - d[0].at) / 1000)).toFixed(3) : 0,
             t: d.length ? [+t[0].toFixed(3), +t[t.length - 1].toFixed(3)] : [], max: last ? last.drive.map((_, i) => +Math.max(...d.map((x) => x.drive[i])).toFixed(3)) : [],
             first: d.length ? d[0].drive.map((v) => +v.toFixed(3)) : [], last: last ? last.drive.map((v) => +v.toFixed(3)) : [], view: last && last.view && last.view.map((v) => +v.toFixed(2)) };
  };
  // Where a point of the reel's view is in the window; whether the canvas's pixels change.
  const at = (x, y) => ev(`(() => { const c = document.querySelector("canvas.asobi-canvas").getBoundingClientRect(), s = Math.min(c.width / 200, c.height / 200);
    return [Math.round(c.left + c.width / 2 + ${x} * s), Math.round(c.top + c.height / 2 + ${y} * s)]; })()`);
  const look = (w) => ev(`(() => { const c = ${doc(w)}.document.querySelector("canvas.asobi-canvas"), d = c.getContext("2d").getImageData(0, 0, c.width, c.height).data;
    let h = 0; for (let i = 0; i < d.length; i += 4 * 101) h = (h * 31 + d[i] + 3 * d[i + 1] + 7 * d[i + 2]) | 0; return h; })()`);
  const moves = async (w) => { const a = await look(w); await sleep(300); return a !== (await look(w)); };
  const out = {};
  try {
    // The flat view, the stage window in a small frame at its corner (the two
    // talk over BroadcastChannel as two windows do; the frame takes no input).
    await chrome.goto(base + "/");
    await until("__draws.length > 5");
    await ev(`document.body.append(Object.assign(document.createElement("iframe"), { src: "/stage", style: "position:fixed;right:0;bottom:0;width:320px;height:200px;border:0;pointer-events:none;z-index:9" }))`);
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
    for (const res of streams) res.write(`data: ${reel}\n\n`);
    [flat.again, stage.again] = await Promise.all([watch(500), watch(500, "frame")]);
    flat.again.prepared = (await ev("__prepared")) - prepared;
    out.flat = flat; out.stage = stage;
    out.side = { ...(await (async () => { await chrome.goto(base + "/?side#side"); /* a new page, not a jump in this one */ await until("__draws.length > 5"); await sleep(1000); return watch(1000); })()), moves: await moves() };
    // The stage alone, the pointer and keys on it.
    await chrome.goto(base + "/stage");
    await until("__draws.length > 5");
    await click(await at(-50, 50)); await key("a"); await mouse("mouseMoved", await at(-50, -50));
    out.alone = { ...(await watch(800)), moves: await moves() };
    await mouse("mouseMoved", await at(50, 30));
    out.alone.later = await watch(400);
  } catch (e) {
    out.failed = String(e && e.stack || e);
  }
  out.errors = errors;
  console.log(JSON.stringify(out, null, 1));
  chrome.close();
  server.closeAllConnections?.();
  server.close();
  return 0;
}
