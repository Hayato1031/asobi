// Checks how the player (lib/asobi/web/player.js) takes new Reels while a
// motion is being made, in plain Node, on a tiny pretend page: a motion's
// quick first look ("pending": true) shows at once over nothing, but over a
// whole Reel it is held back (the picture, its parts and its song go on, only
// the wait dot lights) until the whole Reel comes; an error puts the dot out
// and keeps the picture moving; a first look after an error takes the error
// away. Also the options and calls the live view's pages use: sound: false,
// code: false, takes(key), hold(markup). And Canvas reels: checked, drawn once
// (again only when a box or the pixel ratio changes), swapped with SVG reels
// both ways; refused or with no painter on the page, never drawn.
//
//   node test/web/pending-check.js lib/asobi/web/player.js
//
// Prints a JSON object; test/live_test.rb runs it and checks the answers.
"use strict";
const fs = require("fs");
const path = require("path");
const vm = require("vm");
const { Recorder, Path2D } = require("./paint-check.js");

// ---- a pretend page: just what the player touches --------------------------
let now = 0;
let frameQueue = [];
const docListeners = {};

function classList(node) {
  const set = new Set();
  return {
    add: (c) => set.add(c), remove: (c) => set.delete(c), contains: (c) => set.has(c),
    toggle: (c, on) => { const want = on === undefined ? !set.has(c) : !!on; if (want) set.add(c); else set.delete(c); return want; },
    toString: () => [...set].join(" ")
  };
}
function element(tag) {
  const node = {
    tagName: tag.toUpperCase(), children: [], attributes: {}, listeners: {}, textContent: "", title: "", type: "",
    style: { setProperty() {} }, parentNode: null,
    appendChild(child) { child.parentNode = node; node.children.push(child); return child; },
    removeChild(child) { node.children = node.children.filter((c) => c !== child); return child; },
    remove() { if (node.parentNode) node.parentNode.removeChild(node); },
    get firstChild() { return node.children[0] || null; },
    setAttribute(k, v) { node.attributes[k] = String(v); },
    getAttribute(k) { return k in node.attributes ? node.attributes[k] : null; },
    removeAttribute(k) { delete node.attributes[k]; },
    addEventListener(type, fn) { (node.listeners[type] = node.listeners[type] || []).push(fn); },
    removeEventListener(type, fn) { node.listeners[type] = (node.listeners[type] || []).filter((f) => f !== fn); },
    matches() { return false; },
    querySelectorAll() { return []; },
    getContext() { return { canvas: node }; },
    getBoundingClientRect() { return { left: 0, top: 0, width: 800, height: 600 }; }
  };
  node.classList = classList(node);
  Object.defineProperty(node, "className", { get: () => node.classList.toString(), set: (v) => String(v).split(/\s+/).filter(Boolean).forEach(node.classList.add) });
  let html = "";
  Object.defineProperty(node, "innerHTML", { get: () => html, set: (v) => { html = String(v); node.writes = (node.writes || 0) + 1; } });
  if (node.tagName === "CANVAS") { // keeps the shapes drawn on it (paint-check.js), and can be recorded
    const c = Recorder(300, 150), ctx = c.getContext();
    node.getContext = () => ctx;
    for (const k of ["width", "height", "shapes"]) Object.defineProperty(node, k, { get: () => c[k], set: (v) => { c[k] = v; } });
    node.captureStream = (fps) => ({ fps, addTrack() {} });
  }
  return node;
}
const head = element("head");
const document = {
  head, documentElement: element("html"),
  createElement: element, createElementNS: (ns, tag) => element(tag),
  getElementById: () => null,
  addEventListener(type, fn) { (docListeners[type] = docListeners[type] || []).push(fn); },
  removeEventListener(type, fn) { docListeners[type] = (docListeners[type] || []).filter((f) => f !== fn); }
};
const warned = []; // what the player told the console
const sandbox = {
  document, navigator: { language: "en" }, console: { log: console.log, warn: (e) => warned.push(String(e && e.message || e)) },
  performance: { now: () => now }, Path2D,
  requestAnimationFrame: (fn) => { frameQueue.push(fn); return frameQueue.length; },
  cancelAnimationFrame() {}, setTimeout: () => 0, clearTimeout() {}, setInterval: () => 0, clearInterval() {},
  ResizeObserver: class { constructor(fn) { resizers.push(fn); } observe() {} disconnect() {} }
};
const resizers = []; // what every player's ResizeObserver calls
sandbox.window = sandbox;
vm.createContext(sandbox);
vm.runInContext(fs.readFileSync(process.argv[2], "utf8"), sandbox);
const AsobiPlayer = sandbox.AsobiPlayer;

// Let time pass: ms in steps of one animation frame (60 a second, or hz).
function run(ms, hz = 60) {
  for (const end = now + ms; now < end;) {
    now += 1000 / hz;
    const fns = frameQueue;
    frameQueue = [];
    fns.forEach((fn) => fn(now));
  }
}
function mount(options) {
  const host = element("div");
  const player = AsobiPlayer.mount(host, options);
  const root = host.children[0];
  const find = (cls) => root.children.find((c) => c.classList.contains(cls));
  const svg = root.children.find((c) => c.tagName === "SVG");
  return { player, root, svg, content: svg.children[1], dot: find("asobi-wait"), error: find("asobi-error"),
           code: find("asobi-code"), hint: find("asobi-listen"), controls: find("asobi-controls") };
}
// The frames of a motion called name: "<name-0/>" ... at 2 frames a second.
function motion(name, n, extra) {
  return Object.assign({ frames: Array.from({ length: n }, (_, i) => `<${name}-${i}/>`), fps: 2, view: [0, 0, 10, 10],
                         background: "white", code: `show ${name}`, error: null }, extra || {});
}
function preview(name, extra) { return Object.assign(motion(name, 1), { pending: true }, extra || {}); }
// What is on screen over a while: the distinct frames drawn, in order.
function watch(p, ms) {
  const seen = [];
  for (const end = now + ms; now < end;) {
    run(100);
    const html = p.content.innerHTML;
    if (seen[seen.length - 1] !== html) seen.push(html);
  }
  return seen;
}
const state = (p) => ({ dot: p.dot.classList.contains("asobi-on"), error: p.error.classList.contains("asobi-on") });
const out = {};

// ---- 1. over nothing, a first look shows at once -------------------------------
{
  const p = mount();
  const first = preview("a");
  const answer = p.player.update(first);
  run(50);
  out.first = { answer: answer === first, shown: p.content.innerHTML, ...state(p) };
  // ...and a newer first look replaces it (there is nothing moving to keep)
  const second = preview("b");
  out.firstAgain = { answer: p.player.update(second) === second, shown: (run(50), p.content.innerHTML), ...state(p) };
}

// ---- 2. over a whole Reel: held back, the motion goes on, then swaps ----------
{
  const p = mount();
  const whole = motion("w", 4);
  p.player.update(whole);
  const before = watch(p, 2100);
  const held = preview("x", { code: "show x" });
  const answer = p.player.update(held);
  const during = watch(p, 2100);
  const lit = state(p);
  const codeWhileHeld = p.code.children.map((c) => c.textContent).join("\n"); // the code overlay has the new code
  const next = motion("n", 4);
  const swapped = p.player.update(next);
  const after = watch(p, 600);
  out.held = {
    before, answer: answer === whole, during, lit, codeWhileHeld, swapped: swapped === next, after, afterState: state(p)
  };
}

// ---- 3. an error: the dot goes out, the picture goes on; a first look after it
{
  const p = mount();
  p.player.update(motion("w", 4));
  run(300);
  p.player.update(preview("x"));
  const lit = state(p).dot;
  const kept = p.player.update({ error: "NameError: undefined local variable", code: "show y" });
  const afterError = { ...state(p), kept: kept && kept.code, moving: watch(p, 1100) };
  // the code works again: a first look takes the error away, the old picture goes on
  p.player.update(preview("z"));
  const fixed = { ...state(p), moving: watch(p, 1100) };
  out.error = { lit, afterError, fixed };
}

// ---- 4. reacting parts go on while a first look is held back ------------------
{
  const p = mount();
  const parts = motion("t", 1, { parts: { p1: { frames: ["<i0/>", "<i1/>"], fps: 30, turn: "click" } } });
  parts.frames = ["<top/><!--asobi:p1--><!--asobi:p1-->"];
  p.player.update(parts);
  run(50);
  p.player.update(preview("x"));
  run(200);
  out.parts = { shown: p.content.innerHTML, ...state(p) };
}

// ---- 5. the song comes with the whole Reel ------------------------------------
{
  const p = mount();
  const songOf = () => { const s = AsobiPlayer._internals.sound().song; return s ? s.id : null; };
  p.player.update(motion("w", 4, { song: { id: "aaaaaaaaaaaa", src: "/song/aaaaaaaaaaaa" } }));
  const playing = songOf();
  p.player.update(preview("x", { song: { id: "bbbbbbbbbbbb", src: "/song/bbbbbbbbbbbb" } }));
  const whileHeld = songOf();
  p.player.update(motion("x", 4, { song: { id: "bbbbbbbbbbbb", src: "/song/bbbbbbbbbbbb" } }));
  out.song = { playing, whileHeld, whole: songOf() };
  p.player.destroy();
}

// ---- 6. the options and calls the live view's pages use -----------------------
{
  // sound: false: a Reel with a song, a sounding part and the microphone wants nothing
  const p = mount({ sound: false, controls: false, keys: false });
  p.player.update(motion("w", 2, {
    song: { id: "cccccccccccc", src: "/song/cccccccccccc" },
    parts: { p1: { frames: ["<a/>"], turn: "click", sound: "pop" }, p2: { frames: ["<b/>", "<c/>"], turn: "value", from: "mic" } }
  }));
  run(100);
  const s = AsobiPlayer._internals.sound();
  out.silent = { song: s.song, wanting: s.players, making: s.making, context: s.context, hint: p.hint.classList.contains("asobi-on") };
}
{
  // takes(key): a part that names a key keeps it; hold(markup): another window's frame
  const p = mount({ code: false });
  p.player.update(motion("k", 2, { parts: { p1: { frames: ["<k/>"], turn: "key", key: "c" }, p2: { frames: ["<s/>"], turn: "key", key: "space" },
                                             p3: { frames: ["<any/>"], turn: "key" } } }));
  run(50);
  out.takes = ["c", "C", "1", " ", "x"].map((k) => p.player.takes(k));
  // code: false: c leaves the code overlay alone (the page shows the code its own way)
  const press = (key) => (docListeners.keydown || []).forEach((fn) => fn({ key, target: { tagName: "BODY" } }));
  p.player.update(motion("w", 4));
  press("c");
  out.codeKey = p.code.classList.contains("asobi-on");
  out.codeButton = p.controls.children.map((b) => b.style.display || "shown");
  p.player.hold("<mirrored/>");
  const heldFrames = watch(p, 1100);
  p.player.hold(null);
  const ownAgain = watch(p, 1100);
  out.hold = { heldFrames, ownAgain };
}

// ---- 7. a click a moment after the frame's clock (the first click starts the
// sound, which takes a while): the part starts, it is not over
out.clickEarly = [AsobiPlayer._internals.onceIndex(1000, 990, 30, 3), AsobiPlayer._internals.onceIndex(1000, 1000, 30, 3)];

// ---- 8. Canvas reels --------------------------------------------------------
{
  const canvas = (extra) => Object.assign({ asobi: "canvas", v: 1, view: [-10, -10, 20, 20], background: [1, 2, 3, 0.5],
                                            code: "show c", error: null }, extra || {});
  const paperOf = (p) => p.root.children.find((c) => c.tagName === "CANVAS");
  const box = (el, left, top, width, height) => { el.getBoundingClientRect = () => ({ left, top, width, height }); };
  const resize = () => { resizers.forEach((fn) => fn([])); run(50); };

  // No check and painter on the page (the site's player before stage 6): the
  // error box says so, the picture on screen stays, nothing is drawn.
  const lone = mount({ language: "ja" });
  const before = motion("w", 2);
  lone.player.update(before);
  const kept = lone.player.update(canvas());
  run(100);
  out.noPainter = { kept: kept === before, text: lone.error.textContent, ...state(lone), canvas: paperOf(lone).style.display,
                    moving: watch(lone, 1100) };

  const draws = [], prepared = [];
  sandbox.AsobiCheck = { reel(r) { if (r.bad) throw new Error("not a Canvas reel"); return JSON.parse(JSON.stringify(r)); } };
  sandbox.AsobiPaint = {
    prepare(r) {
      prepared.push(r.view.join(" "));
      return { moving: false, reacts: [], hit: () => [], draw(ctx, w, h, o) { draws.push([w, h, o.grain, (o.view || r.view).join(" "), !!ctx.canvas]); } };
    }
  };
  const p = mount(), paper = paperOf(p), c = canvas();
  const answer = p.player.update(c);
  run(50);
  const first = { answer: answer === c, draws: draws.slice(), canvas: paper.style.display, svg: p.svg.style.visibility,
                  content: p.content.innerHTML, background: p.root.style.background, error: state(p).error };
  run(2000); // a still picture: nothing more to draw
  const still = draws.length;
  box(paper, 0, 0, 400, 300); box(p.svg, 0, 0, 400, 300);
  resize();
  const resized = draws.slice(still);
  resize(); // the same boxes: nothing new
  sandbox.devicePixelRatio = 2; run(50);
  sandbox.devicePixelRatio = 3; run(50); // 2 at most: nothing new
  const ratio = draws.slice(still + resized.length);
  // the side view: the canvas reaches past the svg's box, the view is widened to it when drawn
  const made = prepared.length;
  box(paper, -100, -50, 800, 600); box(p.svg, 0, 0, 200, 100);
  resize();
  const side = { prepared: prepared.length - made, drawn: draws[draws.length - 1] };
  box(paper, 0, 0, 800, 600); box(p.svg, 0, 0, 800, 600);
  resize();
  const flat = draws[draws.length - 1];

  // a motion's first look over it: held back, the canvas stays; the whole motion swaps in
  const n = draws.length;
  const held = p.player.update(preview("m"));
  run(200);
  const whileHeld = { answer: held === c, ...state(p), canvas: paper.style.display, content: p.content.innerHTML, draws: draws.length - n };
  // a Canvas one too: checked, and not made ready to draw (it never is)
  const ready = prepared.length, unseen = p.player.update(canvas({ pending: true }));
  const broken = p.player.update(canvas({ pending: true, bad: true }));
  const heldCanvas = { answer: unseen === c, prepared: prepared.length - ready, refused: broken === c && p.error.classList.contains("asobi-on") };
  p.player.update(motion("m", 2));
  const moving = watch(p, 1100);
  const motionOn = { moving, svg: p.svg.style.visibility, canvas: paper.style.display, width: paper.width, ...state(p) };
  // ...and back to a still picture
  const d = canvas({ code: "show d" });
  p.player.update(d);
  run(100);
  const back = { draws: draws.length - n, canvas: paper.style.display, svg: p.svg.style.visibility, content: p.content.innerHTML };
  p.player.hold("<mirrored/>"); // no frames to mirror over a Canvas reel
  run(50);
  const hold = p.content.innerHTML;
  const m = draws.length;
  warned.length = 0;
  const refused = p.player.update(canvas({ bad: true }));
  run(100);
  const check = { answer: refused === d, text: p.error.textContent, ...state(p), draws: draws.length - m };
  p.player.update({ error: "oops", code: "x" });
  const error = p.error.textContent;
  p.player.update(d);
  run(50);
  const again = { ...state(p), draws: draws.length - m };
  const bare = mount({ grain: false });
  bare.player.update(canvas());
  run(50);
  out.canvas = { first, still, resized, ratio, side, flat, whileHeld, heldCanvas, motionOn, back, hold, check, error, again,
                 grainless: draws[draws.length - 1][2], warned };
}

// ---- 9. moving and reacting Canvas reels, with asobi's own check and painter --
{
  const web = path.dirname(process.argv[2]);
  for (const name of ["check.js", "paint.js"]) vm.runInContext(fs.readFileSync(path.join(web, name), "utf8"), sandbox);
  const real = sandbox.AsobiPaint, log = [];
  let prepares = 0;
  sandbox.AsobiPaint = { fit: real.fit, prepare(r) { // the real picture, with each draw written down
    const pic = real.prepare(r), draw = pic.draw;
    prepares++;
    pic.draw = function (ctx, w, h, o) {
      log.push({ ctx, w, h, t: o.t, drive: Array.from(o.drive || []), grain: o.grain, view: o.view ? o.view.join(" ") : null });
      return draw.call(this, ctx, w, h, o);
    };
    return pic;
  } };
  const I = AsobiPlayer._internals, round = (v) => Math.round(v * 1000) / 1000;
  const reel = (scene, extra) => Object.assign({ asobi: "canvas", v: 1, view: [-40, -40, 80, 80], background: [255, 255, 255, 1],
    fps: 60, colors: [[220, 20, 60, 1]], gradients: [], looks: [{ fill: 0 }], shapes: [["circle", 6]], fonts: [], shared: [],
    scene, code: "show c", error: null }, extra || {});
  // A circle at x, y (on an 800 x 600 canvas, at 400 + 7.5 x, 300 + 7.5 y) that pulses to twice its size under a react.
  const pulse = (x, y, react) => ["move", x, y, ["react", react, ["word", { is: "pulse", every: 1, to: 2 }, ["draw", 0, 0], [-12, -12, 24, 24]]]];
  const reacts = [
    pulse(-20, -20, { turn: "click" }),                     // 0, at 250, 150
    pulse(20, -20, { turn: "hover" }),                      // 1, at 550, 150
    pulse(-30, 20, { turn: "key", key: "a" }),              // 2, at 175, 450
    pulse(-10, 20, { turn: "beat", from: "mic" }),          // 3
    pulse(10, 20, { turn: "value", from: "mouse_x" }),      // 4
    pulse(30, 20, { turn: "value", from: "mic", band: 2 }), // 5
    pulse(0, 0, { turn: "value", from: "mic" })             // 6, at 400, 300
  ];
  const all = (extra) => reel(["group", reacts], Object.assign({ values: { bands: 4 } }, extra));
  const spin = (extra) => reel(["group", [["word", { is: "spin", every: 4 }, ["move", 20, 0, ["draw", 0, 0]], [-26, -26, 52, 52]], reacts[0]]], extra);
  const paperOf = (p) => p.root.children.find((c) => c.tagName === "CANVAS");
  const box = (el, left, top, width, height) => { el.getBoundingClientRect = () => ({ left, top, width, height }); };
  const on = (p) => { const ctx = paperOf(p).getContext(); return log.filter((e) => e.ctx === ctx); }; // drawn on its screen
  const last = (p) => { const l = on(p); return l[l.length - 1]; };
  const drive = (p, i) => round(last(p).drive[i]);
  const size = (p, i) => round(paperOf(p).shapes[i + 1].m[0] / 45); // circle i, as drawn now (after the background)
  const fire = (p, type, x, y) => (p.root.listeners[type] || []).forEach((fn) => fn({ clientX: x, clientY: y, target: paperOf(p), pointerType: "mouse" }));
  const key = (k, repeat) => (docListeners.keydown || []).forEach((fn) => fn({ key: k, repeat: !!repeat, target: { tagName: "BODY" } }));
  sandbox.devicePixelRatio = 1;

  // Reactions (a player with its keys off, as the stage's: reaction keys still work)
  const p = mount({ keys: false });
  p.player.update(all());
  run(50);
  const atRest = { draws: on(p).length, drive: last(p).drive, sizes: [0, 1, 2, 6].map((i) => size(p, i)), reacts: p.player.takes("a") };
  run(1000);
  atRest.later = on(p).length - atRest.draws; // nothing moves: nothing more is drawn
  let n = on(p).length;
  fire(p, "pointerdown", 250, 150); // circle 0: its click starts
  run(500);
  const moved = (q) => last(q).drive.flatMap((v, i) => (v ? [i] : [])); // the reacts not at rest
  const click = { draws: on(p).length - n, drive: drive(p, 0), size: size(p, 0), moved: moved(p) }; // 4: mouse_x, the pointer is on the page
  fire(p, "pointerdown", 250, 150); // again: from the start
  run(100);
  click.again = drive(p, 0);
  run(1000);
  click.over = { drive: drive(p, 0), size: size(p, 0) }; // past its length (1 s): at rest
  n = on(p).length;
  run(500);
  click.overDraws = on(p).length - n;
  fire(p, "pointerdown", 400, 50); fire(p, "pointerdown", 175, 450); // nothing there; a key's circle
  run(100);
  click.elsewhere = moved(p);

  fire(p, "pointermove", 550, 150); // over circle 1: its hover starts from the next frame on
  run(1000 / 60);
  const hover = { first: drive(p, 1) };
  run(1000 / 60);
  hover.second = drive(p, 1);
  run(1500);
  hover.on = drive(p, 1) > 1; // it goes on while the pointer is over it
  fire(p, "pointerleave", 0, 0);
  run(50);
  hover.left = { drive: drive(p, 1), size: size(p, 1) };

  const keys = { takes: ["a", "A", "b"].map((k) => p.player.takes(k)) };
  key("a"); run(200);
  keys.pressed = drive(p, 2);
  key("a", true); run(100); // held down: it goes on
  keys.held = drive(p, 2);
  key("a"); run(100); // pressed again: from the start
  keys.again = drive(p, 2);
  key("b"); run(50);
  keys.other = drive(p, 2); // not its key: it goes on

  I.feed("mic", { volume: 0.5, bands: [0, 0.25, 0.75, 1], beat: true });
  run(100);
  const sound = { beat: drive(p, 3), band: drive(p, 5), volume: drive(p, 6) };
  I.feed("mic", null);
  run(50);
  sound.quiet = [3, 5, 6].map((i) => drive(p, i));

  const mouse = [400, 40, 760, 250].map((x) => { fire(p, "pointermove", x, 300); run(20); return drive(p, 4); });

  // A new reel: a react with the same number, turn, key and from goes on; one changed rests
  fire(p, "pointerleave", 0, 0);
  fire(p, "pointerdown", 250, 150); key("a"); run(300);
  const before = [drive(p, 0), drive(p, 2)];
  p.player.update(all({ code: "show c2" }));
  run(100);
  const kept = [drive(p, 0), drive(p, 2)];
  const changed = reacts.slice();
  changed[2] = pulse(-30, 20, { turn: "key", key: "b" });
  p.player.update(reel(["group", changed], { values: { bands: 4 } }));
  run(100);
  const update = { before, kept, changed: [drive(p, 0), drive(p, 2)] };
  p.player.update(reel(["group", reacts.slice(0, 2)]));
  run(50);
  update.fewer = last(p).drive.length;

  // A first look (pending) over nothing shows; its reacts go on into the whole reel
  const q = mount({ keys: false });
  const two = (extra) => reel(["group", reacts.slice(0, 2)], extra);
  q.player.update(two({ pending: true }));
  run(50);
  const pending = { shown: on(q).length, dot: state(q).dot };
  fire(q, "pointerdown", 250, 150); run(200);
  pending.pressed = drive(q, 0);
  q.player.update(two());
  run(100);
  pending.whole = { drive: drive(q, 0), dot: state(q).dot };
  q.player.update(two({ pending: true, code: "show d" })); // over the whole reel: held back, it goes on
  run(100);
  pending.held = { drive: drive(q, 0), dot: state(q).dot };
  q.player.update(two({ code: "show d" }));
  run(100);
  pending.swapped = { drive: drive(q, 0), dot: state(q).dot };

  // The page's clock: one for every player, never restarted by a reel; a moving
  // picture is drawn every frame, a still one once
  const a = mount();
  a.player.update(spin());
  run(500);
  const b = mount({ controls: false, keys: false, sound: false }); // as on the stage
  b.player.update(spin());
  n = on(a).length;
  run(1000);
  const clock = { perSecond: on(a).length - n, same: last(a).t === last(b).t, t: last(a).t === now / 1000,
                  stage: on(b).every((e) => e.drive[0] === 0) };
  a.player.update(spin({ code: "show e" }));
  run(1000 / 60);
  clock.after = last(a).t === now / 1000;
  const s = mount();
  s.player.update(reel(["group", [["draw", 0, 0], ["move", 10, 0, ["draw", 0, 0]]]]));
  run(1000);
  clock.still = on(s).length;
  // the side view: every frame with the view widened to the canvas
  box(paperOf(a), -100, -50, 800, 600); box(a.svg, 0, 0, 200, 100);
  resizers.forEach((fn) => fn([]));
  n = on(a).length;
  run(500);
  const side = on(a).slice(n);
  clock.side = { draws: side.length, views: [...new Set(side.map((e) => e.view))], size: [...new Set(side.map((e) => e.w + "x" + e.h))] };

  // Recording: its own canvas (1080 px), its own picture, 60 frames a second from
  // the screen's t and drive at 60 or 120 Hz; a still picture as in stage 1 (30)
  const recorders = [];
  sandbox.MediaRecorder = class {
    constructor(stream, o) { this.stream = stream; this.mimeType = o.mimeType; this.state = "inactive"; recorders.push(this); }
    start() { this.state = "recording"; }
    stop() { this.state = "inactive"; }
    static isTypeSupported(m) { return m === "video/webm"; }
  };
  const r = mount(), button = r.controls.children[1], toggle = () => button.listeners.click.forEach((fn) => fn({}));
  r.player.update(spin());
  run(100);
  const screen = paperOf(r).getContext(), film = (from) => log.slice(from).filter((e) => e.w === 1080); // the recording's draws
  let made = prepares;
  n = log.length;
  toggle();
  const startedAt = film(n).length;
  fire(r, "pointerdown", 250, 150); // its click goes into the recording too
  run(1000);
  const frames = film(n), prepared = prepares - made;
  // each frame after the first: the screen's t and drive, drawn just before it in the same frame
  const same = frames.slice(1).every((e) => { const s = log[log.indexOf(e) - 1]; return s.ctx === screen && s.t === e.t && s.drive.join() === e.drive.join(); });
  n = log.length;
  run(1000, 120);
  const fast = film(n).length;
  made = prepares;
  r.player.update(spin({ code: "show f" })); // a new reel while recording: drawn from then on
  n = log.length;
  run(500);
  const renewed = { frames: film(n).length, prepared: prepares - made };
  toggle();
  n = log.length;
  run(200);
  const recording = { fps: recorders[0].stream.fps, state: recorders[0].state, startedAt, frames: frames.length, same,
                      size: [...new Set(frames.map((e) => e.w + "x" + e.h))], grain: frames.every((e) => e.grain),
                      clicked: Math.max(...frames.map((e) => e.drive[0])) > 0.9, prepared, fast, renewed, afterStop: film(n).length };
  const t = mount(), button2 = t.controls.children[1];
  t.player.update(reel(["group", [["draw", 0, 0], ["move", 10, 0, ["draw", 0, 0]]]]));
  run(50);
  button2.listeners.click.forEach((fn) => fn({}));
  recording.still = recorders[1].stream.fps;
  const u = mount(), button3 = u.controls.children[1];
  u.player.update(all());
  run(50);
  button3.listeners.click.forEach((fn) => fn({}));
  recording.reacting = recorders[2].stream.fps;
  out.moving = { atRest, click, hover, keys, sound, mouse, update, pending, clock, recording };
}

console.log(JSON.stringify(out));
