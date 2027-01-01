// Checks how the player (lib/asobi/web/player.js) takes new Reels while a
// motion is being made, in plain Node, on a tiny pretend page: a motion's
// quick first look ("pending": true) shows at once over nothing, but over a
// whole Reel it is held back (the picture, its parts and its song go on, only
// the wait dot lights) until the whole Reel comes; an error puts the dot out
// and keeps the picture moving; a first look after an error takes the error
// away. Also the options and calls the live view's pages use: sound: false,
// code: false, takes(key), hold(markup). And Canvas reels: checked, drawn once
// (again only when a box or the pixel ratio changes), swapped with SVG reels
// both ways; refused or with no painter on the page, never drawn. And photos:
// read where the page says, drawn when they come, and one that cannot be read
// said once (test/notice_test.rb).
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
    node.captureStream = (fps) => ({ fps, addTrack() {}, canvas: node });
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
  // the screen's t and drive at 60 or 120 Hz; a still picture once, then itself again (a frame of the film), until a new reel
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
  n = log.length;
  button2.listeners.click.forEach((fn) => fn({}));
  let copies = 0, over; // (only counted, and how: here the shapes of a canvas copied over itself would double each time)
  const filmed = recorders[1].stream.canvas.getContext();
  filmed.drawImage = () => { copies++; over = filmed.globalCompositeOperation; };
  const lasts = (ms) => { const from = [film(n).length, copies]; run(ms); return [film(n).length - from[0], copies - from[1]]; };
  recording.still = { fps: recorders[1].stream.fps, first: film(n).length, going: lasts(500) };
  t.player.update(reel(["draw", 0, 0]));
  recording.still.saved = lasts(500);
  recording.still.over = over;
  t.player.update(spin());
  recording.still.moves = lasts(500);
  button2.listeners.click.forEach((fn) => fn({}));
  const u = mount(), button3 = u.controls.children[1];
  u.player.update(all());
  run(50);
  button3.listeners.click.forEach((fn) => fn({}));
  recording.reacting = recorders[2].stream.fps;
  out.moving = { atRest, click, hover, keys, sound, mouse, update, pending, clock, recording };

  // ---- when_hovered (DESIGN.md section 18): a react that plays once each time the pointer comes over it ----
  // Five strings, 15 px wide, at 220, 310, 400, 490 and 580 px (reacts 0 to 4), each sending where the
  // pointer is; then over: one of while_hovered at 400, 150 (5).
  const FRAME = 1000 / 60, ONCE = { turn: "hover", once: true, send: 0 }, word = (is, more, n) => ["word", { is, every: 1, ...more }, n, [-40, -40, 80, 80]];
  const string = (x, shape = 1) => ["move", x, 0, ["react", ONCE, word("pulse", { to: 2 }, ["draw", shape, 0])]], strings = [-24, -12, 0, 12, 24].map((x) => string(x));
  const harp = (list = [...strings, pulse(0, -20, { turn: "hover" })], extra) => reel(list[1] ? ["group", list] : list[0], { looks: [{ fill: 0 }, { stroke: 0, width: 2 }],
    shapes: [["circle", 6], ["rect", -1, -10, 2, 20], ["circle", 0.5], ["circle", 8], ["rect", -0.1, -10, 0.2, 20], ["rect", -0.25, -10, 0.5, 20]], sends: [["/pluck", { turn: "value", from: "mouse_x" }]], ...extra });
  // A player of its own: go moves its pointer (or a finger), then a frame is drawn; told is what was sent.
  const play = (list, options) => {
    const h = mount({ keys: false, sound: false, send: (hit, rows) => { if (hit !== undefined) h.told.push(round(rows[hit][1])); }, ...options });
    h.told = [];
    h.go = (x, y, type = "pointermove", pointerId = 1, frames = 1) => {
      (h.root.listeners[type] || []).forEach((fn) => fn({ clientX: x, clientY: y, target: paperOf(h), pointerId, pointerType: pointerId > 1 ? "touch" : "mouse" }));
      run(frames * FRAME);
      return h.now();
    };
    h.now = () => last(h).drive.map(round);
    h.player.update(harp(list));
    run(50);
    return h;
  };
  const once = {};
  { // 400 pixels in a frame, over all five: they go on without it, then rest
    const h = play();
    h.go(200, 300);
    const first = h.go(600, 300, "pointermove", 1, 2);
    run(500);
    const half = h.now(), told = h.told.slice();
    run(600);
    const over = h.now(), draws = on(h).length;
    run(500);
    once.strum = { first, half, over, told, drawsAtRest: on(h).length - draws, back: [h.go(200, 300, "pointermove", 1, 2), h.told.length] };
  }
  { // twelve lines of 1.5 px: a stroke of 32 pixels a frame plays each one. Bars side by side, 400 pixels in a frame: 32 places
    const h = play(Array.from({ length: 12 }, (_, i) => string(4 * i - 22.3, 4)));
    for (let x = 200; x < 640; x += 32) h.go(x, 300);
    const thin = h.told.length, bars = play(Array.from({ length: 120 }, (_, i) => string(i / 2 - 30, 5)));
    bars.go(200, 300); bars.told.length = 0; bars.go(600, 300, "pointermove", 1, 2);
    once.looks = { thin, places: bars.told.length };
  }
  { // in at one side, out and in at the other: only what is there; once while it stays; again: from the start
    const h = play();
    h.go(200, 300); h.go(200, 300, "pointerleave");
    const entered = h.go(580, 300, "pointermove", 1, 2);
    run(3000);
    const stayed = [h.now(), h.told.length];
    h.go(540, 300);
    const back = h.go(580, 300, "pointermove", 1, 20), again = (h.go(540, 300, "pointermove", 1, 5), h.go(580, 300, "pointermove", 1, 2));
    h.go(540, 300, "pointermove", 1, 2); // away for two frames only: it goes on
    once.comes = { entered, stayed, back, again, on: h.go(580, 300, "pointermove", 1, 2), told: h.told.length };
  }
  { // where it rests counts, not where it is as it plays: one that swells (0, on top of the others) leaves its neighbour
    // to the pointer, and does not begin again when the pointer comes in where there is nothing at rest
    const big = ["move", 0, 0, ["react", ONCE, word("pulse", { to: 30 }, ["draw", 1, 0])]], h = play([string(12), big]);
    h.go(300, 300); h.go(400, 300, "pointermove", 1, 30);
    const swells = h.now(), beside = h.go(490, 300, "pointermove", 1, 2);
    h.go(490, 300, "pointerleave", 1, 6);
    const [, on] = h.go(340, 300, "pointermove", 1, 2);
    once.rests = { swells, beside, on, told: h.told.length };
  }
  { // six thin lines, 6 px apart, are one string: crossed slowly, 1 px a frame, it plays once
    const lines = ["group", Array.from({ length: 6 }, (_, i) => ["move", 0.8 * i - 2, 0, ["draw", 4, 0]])], h = play([["react", ONCE, word("pulse", { to: 2 }, lines)]]);
    h.go(300, 300);
    for (let x = 380; x < 421; x += 2) h.go(x, 300);
    once.bundle = h.told.length;
  }
  { // P: nothing starts, and nothing of the way is made up for; then what is under the pointer
    const h = play(undefined, { keys: true });
    h.go(200, 300); key("p"); h.go(600, 300); h.go(400, 300, "pointermove", 1, 30);
    const paused = [last(h).drive.join(), h.told.length];
    key("p"); run(2 * FRAME);
    once.pause = { paused, after: h.now() };
  }
  { // two fingers: none of the strings between them; they rest there: nothing starts again; one lands again: it does
    const h = play();
    h.go(220, 300, "pointerdown", 2); h.go(580, 300, "pointerdown", 3);
    for (let i = 0; i < 10; i++) { h.go(220 + i % 3, 300, "pointermove", 2); h.go(580 + i % 3, 300, "pointermove", 3); }
    const rest = [h.now(), h.told.length], lands = h.go(220, 300, "pointerdown", 4, 2);
    once.fingers = { rest, lands };
  }
  { // a finger comes down, runs over all five and is lifted within a frame; there again: nothing hovers
    const h = play([...strings, pulse(26, -20, { turn: "hover" })]);
    h.go(200, 300, "pointerdown", 2); h.go(600, 300, "pointermove", 2, 0);
    const lifted = h.go(600, 300, "pointerup", 2, 2);
    h.go(595, 150, "pointerdown", 3, 5);
    const down = h.now()[5];
    once.lifted = { lifted, down, up: h.go(595, 150, "pointerup", 3, 2)[5] };
  }
  { // a ring is one picture, crossed twice in a frame; the one of while_hovered beside it goes round as ever
    const h = play([["react", ONCE, word("pulse", { to: 2 }, ["draw", 3, 1])], pulse(20, 0, { turn: "hover" })]);
    h.go(300, 300);
    const ring = [h.go(550, 300, "pointermove", 1, 2), h.told.length];
    run(1500);
    once.ring = { ring, round: h.now()[1] > 1, left: h.go(700, 300, "pointermove", 1, 2)[1] };
  }
  { // a small ball that jumps away from a pointer that stands, and falls back on it: it jumps once, however fast
    // the frames come. One that goes by under such a pointer comes over it each time.
    const ball = ["react", ONCE, word("bounce", { height: 30 }, ["draw", 2, 0])];
    once.ball = [24, 47, 60, 61.3, 75, 90, 144].map((hz) => { const h = play([ball]); h.go(400, 300); run(4000, hz); return [h.told.length, h.now()[0]]; });
    const h = play([word("spin", { every: 1 }, ["move", 20, 0, ["react", ONCE, word("pulse", { every: 0.5, to: 2 }, ["draw", 0, 0])]])]);
    h.go(400, 450);
    h.told.length = 0; run(4000);
    once.goesBy = h.told.length;
  }
  const changed1 = strings.map((x, i) => (i === 1 ? pulse(-12, 0, { turn: "hover" }) : x)); // string 1 is while_hovered's now
  { // a new reel: the same reacts go on, the changed one rests; the pointer that stands starts nothing
    const h = play();
    h.go(310, 300); h.go(400, 300, "pointermove", 1, 30);
    const before = h.now();
    h.player.update(harp(undefined, { code: "show d" })); run(6 * FRAME);
    const same = h.now(), told = h.told.length;
    h.player.update(harp(changed1)); run(FRAME);
    once.renewed = { before, same, told, changed: h.now() };
  }
  { // another window that follows this one draws the same, also when the reel changes; the messages say which play and which are hovered
    const h = play(), st = mount({ controls: false, keys: false, sound: false }), said = [], taken = [];
    sandbox.performance.timeOrigin = 0;
    st.player.update(harp()); run(FRAME);
    h.player.lead((m) => { said.push(m = JSON.parse(JSON.stringify(m))); taken.push(st.player.follow(m)); });
    let differ = 0, most = 0;
    const step = (n) => { while (n-- > 0) { run(FRAME); const a = last(h).drive, b = last(st).drive; if (a.some((v, i) => Math.abs(v - b[i]) > 1e-9)) differ++; most = Math.max(most, b[2]); } };
    const to = (x, y, n) => { h.go(x, y, "pointermove", 1, 0); step(n); };
    to(200, 300, 1); to(600, 300, 20); to(400, 150, 70); to(310, 300, 10); to(400, 300, 10);
    [h, st].forEach((q) => q.player.update(harp([...changed1, pulse(0, -20, { turn: "hover" })])));
    step(5); to(200, 300, 80);
    const of = (k) => [...new Set(said.filter((m) => m.type === "react").flatMap((m) => m[k].map((a) => a[0])))].sort();
    const m = said.filter((x) => x.type === "react").pop(), take = (plays, hovers) => st.player.follow({ ...m, plays: plays.map((i) => [i, 1, null, false]), hovers: hovers.map((i) => [i, 1]) });
    once.stage = { differ, most, refused: taken.filter((x) => !x).length, plays: of("plays"), hovers: of("hovers"), takes: [take([0], [5]), take([], [0]), take([5], [])] };
  }
  out.once = once;
}

// ---- the copies of an SVG reel: the same code hovers them and the reacts above ----
{ // two copies of p1, with a copy of p2 inside each, loop while the pointer is over them; p3 plays once at a click
  const h = mount({ keys: false, sound: false }), seen = [];
  const part = (turn, name, n, inside = "") => ({ turn, fps: 10, frames: Array.from({ length: n }, (_, i) => name + i + inside) });
  const copy = (id, n, parentNode = h.content) => Object.assign(element("g"), { parentNode, attributes: { "data-asobi-part": id, "data-asobi-n": n } });
  const words = (html) => html.replace(/<[^>]*>/g, " ").trim().split(/ +/);
  const go = (e, ms, type = "pointermove") => {
    document.elementFromPoint = () => e;
    h.root.listeners[type].forEach((fn) => fn({ clientX: 9, clientY: 9, target: e, pointerId: 1, pointerType: "mouse" }));
    run(ms);
    seen.push(shown.join(" "));
  };
  h.player.update(motion("svg", 1, { frames: ["<!--asobi:p1--><!--asobi:p1--><!--asobi:p3--><!--asobi:p3-->"],
    parts: { p1: part("hover", "a", 4, "<!--asobi:p2-->"), p2: part("hover", "b", 9), p3: part("click", "c", 3) } }));
  run(50);
  const outer = copy("p1", 1), shown = words(h.content.innerHTML); // then the player writes into the copies that change, each with those inside it
  h.content.querySelectorAll = () => shown.map((_, i) => ({ set innerHTML(html) { words(html).forEach((w, j) => { shown[i + j] = w; }); } }));
  go(h.content, 50); go(copy("p2", 1, outer), 160); go(outer, 100); go(outer, 300); go(outer, 50, "pointerleave");
  go(copy("p3", 0), 160, "pointerdown"); go(h.content, 200);
  out.copies = seen;
  delete document.elementFromPoint;
}

// ---- 10. photos: read where the page says, drawn when they come ----
{
  const web = path.dirname(process.argv[2]), images = [], made = [], create = document.createElement;
  frameQueue = []; // the players above are over
  for (const name of ["check.js", "paint.js"]) vm.runInContext(fs.readFileSync(path.join(web, name), "utf8"), sandbox);
  sandbox.Image = class {
    constructor() { this.heard = { load: new Set, error: new Set }; images.push(this); }
    addEventListener(name, f) { if (f) this.heard[name].add(f); }
    tell(type) { this.over = true; this["on" + type](); this.heard[type].forEach((f) => f({ type, target: this })); }
  };
  const asks = (src) => images.filter((i) => i.src === src && !i.over);
  const came = (src) => asks(src).forEach((i) => { i.width = 80; i.height = 40; i.tell("load"); });
  const failed = (src) => asks(src).forEach((i) => i.tell("error"));
  // Every canvas made from now on counts the photos drawn on it, and how often it was cleared or filled.
  document.createElement = (tag) => {
    const e = create(tag);
    if (tag !== "canvas") return e;
    const ctx = e.getContext(), { drawImage, fillRect } = ctx;
    e.photos = e.draws = 0;
    ctx.drawImage = (...a) => { if (a.length === 5) e.photos++; drawImage(...a); };
    ctx.fillRect = (...a) => { e.draws++; fillRect(...a); };
    made.push(e);
    return e;
  };
  const id = (n) => String(n).padStart(12, "0"), src = (n) => "user/" + id(n);
  const reel = (n, extra) => ({ asobi: "canvas", v: 1, view: [-40, -40, 80, 80], background: [255, 255, 255, 1], fps: 60, images: [{ id: id(n), src: src(n) }],
    colors: [], gradients: [], looks: [{ own: true }], shapes: [["image", 0, 40, 20]], fonts: [], shared: [], scene: ["draw", 0, 0], code: null, error: null, ...extra });
  const spin = { scene: ["word", { is: "spin", every: 4 }, ["draw", 0, 0], [-30, -30, 60, 60]] };
  const show = (n, options, extra) => {
    const p = mount(options), paper = p.root.children.find((c) => c.tagName === "CANVAS");
    p.player.update(reel(n, extra));
    run(100);
    p.seen = () => [paper.draws, paper.photos];
    return p;
  };
  const key = (k) => (docListeners.keydown || []).forEach((fn) => fn({ key: k, target: { tagName: "BODY" } }));
  const photos = {}, asked = [], blob = { image: (s) => (asked.push(s), "blob:" + s), grain: false };
  { // a still picture: drawn without it, and once more when it comes
    const p = show(1, blob), before = p.seen();
    run(500);
    const waiting = p.seen();
    came("blob:" + src(1)); run(500);
    photos.still = { before, waiting, after: p.seen(), asked: asked.slice(), src: images[0].src };
    p.player.update(reel(1, { code: "saved again" })); run(500);
    photos.saved = { read: images.length, after: p.seen() }; // the same photo: not read again, there at once
  }
  { // paused: it comes all the same, and the clock stands
    const p = show(2, { grain: false, sound: false }, spin);
    key("p"); run(100);
    const before = p.seen();
    came(src(2)); run(500);
    photos.paused = { src: images.at(-1).src, before, after: p.seen() };
    key("p");
  }
  { // null: nothing to read, and the rest of the picture
    const p = show(3, { image: () => null, grain: false });
    photos.none = { asked: "src" in images.at(-1), seen: p.seen(), error: state(p).error };
  }
  { // a recording: the photo of the screen, not read again; and one that comes while it runs
    const film = (n, extra) => {
      const p = show(n, blob, extra), read = images.length;
      if (n < 5) came("blob:" + src(n));
      made.length = 0;
      p.controls.children[1].listeners.click.forEach((fn) => fn({}));
      run(100);
      const at = () => made.filter((c) => c.width === 1080).reduce((sum, c) => sum + c.photos, 0) > 0, early = at();
      came("blob:" + src(n)); run(100);
      return { early, late: at(), read: images.length - read };
    };
    photos.films = { still: film(4), moving: film(4, spin), comes: film(5, spin) };
  }
  document.createElement = create;
  out.photos = photos;

  // ---- 11. a photo that cannot be read: the player says so, once ----
  const lost = {}, told = warned.length, plain = { asobi: "canvas", v: 1, view: [0, 0, 9, 9], background: [0, 0, 0, 1], fps: 60, colors: [], gradients: [], looks: [], shapes: [], fonts: [], shared: [], scene: ["group", []], code: null, error: null };
  // A player that shows photo n: what its note says from now on (said), and whether anything lit up (lit).
  const watched = (n, options, extra) => {
    const p = mount(options), note = p.controls.children[0], corner = p.root.children.find((c) => c.classList.contains("asobi-corner"));
    p.said = []; p.lit = () => [p.controls, corner.children[1]].some((c) => c.classList.contains("asobi-on"));
    Object.defineProperty(note, "textContent", { set: (words) => p.said.push(words) });
    p.show = (m, more) => { p.player.update(reel(m, { ...extra, ...more })); run(50); };
    p.show(n);
    return p;
  };
  const answer = (p) => ({ said: p.said.slice(), lit: p.lit(), lost: [...p.player.lost] });
  { // the sketch is saved again before and after; then another file, and the first one again (it is read again)
    const p = watched(11), waiting = answer(p);
    p.show(11, { code: "saved" }); failed(src(11)); run(100);
    const first = answer(p);
    p.show(11, { code: "saved again" }); run(5000); p.show(11);
    const again = answer(p), read = images.length;
    p.show(12); failed(src(12));
    const other = answer(p);
    p.show(11); failed(src(11));
    lost.once = { waiting, first, again, other, back: answer(p), read: images.length - read, error: state(p).error };
  }
  { // one that comes; two, one of which does not
    const p = watched(13);
    came(src(13));
    lost.good = answer(p);
    p.show(14, { images: [{ id: id(14), src: src(14) }, { id: id(15), src: src(15) }] });
    came(src(14)); failed(src(15));
    lost.oneOfTwo = answer(p);
  }
  { // the picture has gone by, for one without photos, one with others, an SVG reel; with the photo in it as well: said
    const gone = (next) => { const n = images.length + 100, p = watched(n); p.player.update(next(n)); run(50); failed(src(n)); return answer(p); };
    lost.gone = [() => plain, () => reel(99), () => motion("w", 2)].map(gone);
    lost.stays = gone((n) => reel(n, { code: "newer" })).said;
    // held back by an error: the picture with the hole is still there
    lost.error = gone(() => ({ error: "NameError", code: "x" })).said;
  }
  // nothing where there are no buttons (nor do the sliders light up), and nothing on a stage; Japanese
  const slider = { values: { sliders: ["size"] }, scene: ["react", { turn: "value", slider: "size" }, spin.scene] }, fails = (n, options, extra, act) => {
    const p = watched(n, options, extra);
    if (act) act(p);
    failed(src(n));
    return answer(p);
  };
  lost.quiet = {
    noControls: fails(21, { controls: false }), stage: fails(22, { controls: false, keys: false, sound: false }), knobs: fails(23, { controls: false, knobs: true }, slider),
    reel: fails(24, {}, { controls: false, ...slider }),
    follower: fails(25, {}, {}, (p) => p.player.follow({ type: "clock", id: "lead", origin: now, paused: null, hidden: false }))
  };
  lost.ja = fails(26, { language: "ja" }).said;
  lost.warned = warned.splice(told);
  out.lost = lost;
}

console.log(JSON.stringify(out));
