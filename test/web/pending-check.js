// Checks how the player (lib/asobi/web/player.js) takes new Reels while a
// motion is being made, in plain Node, on a tiny pretend page: a motion's
// quick first look ("pending": true) shows at once over nothing, but over a
// whole Reel it is held back (the picture, its parts and its song go on, only
// the wait dot lights) until the whole Reel comes; an error puts the dot out
// and keeps the picture moving; a first look after an error takes the error
// away. Also the options and calls the live view's pages use: sound: false,
// code: false, takes(key), hold(markup).
//
//   node test/web/pending-check.js lib/asobi/web/player.js
//
// Prints a JSON object; test/live_test.rb runs it and checks the answers.
"use strict";
const fs = require("fs");
const vm = require("vm");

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
    getBoundingClientRect() { return { left: 0, top: 0, width: 800, height: 600 }; }
  };
  node.classList = classList(node);
  Object.defineProperty(node, "className", { get: () => node.classList.toString(), set: (v) => String(v).split(/\s+/).filter(Boolean).forEach(node.classList.add) });
  let html = "";
  Object.defineProperty(node, "innerHTML", { get: () => html, set: (v) => { html = String(v); node.writes = (node.writes || 0) + 1; } });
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
const sandbox = {
  document, navigator: { language: "en" }, console,
  performance: { now: () => now },
  requestAnimationFrame: (fn) => { frameQueue.push(fn); return frameQueue.length; },
  cancelAnimationFrame() {}, setTimeout: () => 0, clearTimeout() {}, setInterval: () => 0, clearInterval() {}
};
sandbox.window = sandbox;
vm.createContext(sandbox);
vm.runInContext(fs.readFileSync(process.argv[2], "utf8"), sandbox);
const AsobiPlayer = sandbox.AsobiPlayer;

// Let time pass: ms in steps of one animation frame (60 a second).
function run(ms) {
  for (const end = now + ms; now < end;) {
    now += 1000 / 60;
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

console.log(JSON.stringify(out));
