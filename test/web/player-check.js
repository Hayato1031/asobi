// Checks the plain parts of the player (lib/asobi/web/player.js) in plain
// Node, without a browser: markers and copy numbers, where copies stop,
// value -> frame, the sound levels and the beat detector on made-up series.
//
//   node test/web/player-check.js lib/asobi/web/player.js [nested.json] [kept.json]
//
// nested.json ([{ name, reel }]): Reels with reacting parts inside reacting
// parts, made by asobi; every copy in them must be drawn.
// kept.json ({ name: { reels, on } }): Canvas reels shown one after another
// (as saves are in the live view), the reacts +on+ of the first switched on:
// out.kept says how far each react is in the next ones (paint.js, beside
// player.js, says which reacts they are).
// Prints a JSON object; test/site_test.rb runs it and checks the answers (out.beat's: test/beat_clock_test.rb;
// out.midi's: test/midi_player_test.rb).
//
// Stage 3 (手元, DESIGN.md section 16) runs players on pretend pages (out.hand):
// values and their speeds, switches, toggles stopping after their round, P, the
// sliders' places, the meter's rows, takes(), follow() refusing bad messages and
// lead -> follow drawing the same (also paused, the sound moving every frame, and on
// a beat's frame). The painter there is a stub standing in for paint.js (it hands over
// the reel's own `reacts` and writes down each draw's t, drive and halt, its size and
// canvas), so these checks need nothing of paint.js's stage 3.
//
// Stage 4 (画面効果, DESIGN.md section 16, ④ の細部) loads screen.js (beside
// player.js) on such pages (out.screen): the strengths from values, glitch's step,
// when it draws again (paused, also by the mic), the size it works at, the fallback
// and its notice, a recording's own target, lead -> follow giving the same strengths
// and steps.
"use strict";
const fs = require("fs");
const path = require("path");
const vm = require("vm");

const sandbox = {};
sandbox.window = sandbox;
vm.createContext(sandbox);
vm.runInContext(fs.readFileSync(process.argv[2], "utf8"), sandbox);
const P = sandbox.AsobiPlayer._internals;
const out = {};

// ---- composing a frame ------------------------------------------------------
// Top frame: two copies of p1, then one p2 that holds a p1 inside (nesting).
const reel = {
  frames: ["<a/><!--asobi:p1--><!--asobi:p1--><!--asobi:p2--><!--asobi:p9--><b/>"],
  parts: {
    p1: { frames: ["<i0/>", "<i1/>", "<i2/>"], fps: 30, turn: "click" },
    p2: { frames: ["<o0><!--asobi:p1--></o0>", "<o1><!--asobi:p1--></o1>"], turn: "value", from: "mic", what: "low" }
  }
};
const prep = P.prepare(reel);
// Copy k of p1 shows frame k; p2 shows frame 1.
const c = P.compose(prep, 0, (id, k) => (id === "p1" ? k : 1));
out.compose = {
  html: c.pieces.join(""),
  copies: c.copies.map((x) => [x.id, x.k, x.idx, x.parent]),
  inner: c.copies.map((x) => c.pieces.slice(x.from + 1, x.to - 1).join("")),
  // a frame index out of range shows frame 0
  outOfRange: P.compose(prep, 0, () => 7).pieces.join(""),
  has: prep.has,
  noParts: P.prepare({ frames: ["<g/>"] }),
  sameShape: P.sameShape(c, P.compose(prep, 0, () => 0)),
  // a cycle (p1 holds p1) stops at the depth limit instead of hanging
  cycle: P.compose(P.prepare({ frames: ["<!--asobi:p1-->"], parts: { p1: { frames: ["x<!--asobi:p1-->"], turn: "click" } } }), 0, () => 0).copies.length
};

// ---- where copies stop ------------------------------------------------------
// The copies of parts add at most 200,000 elements and 20,000,000 characters
// to a frame (the playground's checker refuses more; a saved page and the
// live view do not check): from there on, markers are left as they are.
function drawn(reel, pick) {
  const c = P.compose(P.prepare(reel), 0, pick || (() => 0));
  const html = c.pieces.join("");
  return { copies: c.copies.length, elements: (html.match(/<[A-Za-z]/g) || []).length, left: (html.match(/<!--asobi:/g) || []).length,
           // the text the copies add, besides each copy's own <g> (at most 60 characters)
           textOk: html.length <= 20000000 + 60 * c.copies.length + String(reel.frames[0]).length };
}
const marks = (id, n) => `<!--asobi:${id}-->`.repeat(n);
const part = (frames) => ({ frames, turn: "click" });
const doubling = { p0: part(['<circle r="1"/>']) };
for (let k = 1; k <= 20; k++) doubling["p" + k] = part([marks("p" + (k - 1), 2)]);
const longPath = `<path d="${"M 0 0".padEnd(999988, " ")}"/>`;
out.budget = {
  doubling: drawn({ frames: [marks("p20", 1)], parts: doubling }),
  wide: drawn({ frames: [marks("p3", 100)], parts: { p1: part(['<circle r="1"/>'.repeat(100)]), p2: part([marks("p1", 100)]), p3: part([marks("p2", 100)]) } }),
  longText: drawn({ frames: [marks("p1", 100)], parts: { p1: part([longPath]) } }),
  // right at the limits every copy is drawn; one copy more and that one is left
  elements: [100000, 100001].map((n) => drawn({ frames: [marks("p1", n)], parts: { p1: part(['<circle r="1"/>']) } }).left),
  text: [20, 21].map((n) => drawn({ frames: [marks("p1", n)], parts: { p1: part([longPath]) } }).left),
  // the frame a copy shows now is what counts: 1,000 circles fit, 1,000 x 300 do not
  shown: [0, 1].map((f) => drawn({ frames: [marks("p1", 1000)], parts: { p1: part(['<circle r="1"/>', '<circle r="1"/>'.repeat(300)]) } }, () => f).left),
  // n parts, each holding the next: 32 deep are drawn, the 33rd is left
  depth: [32, 33].map((n) => {
    const parts = {};
    for (let k = 1; k <= n; k++) parts["p" + k] = part([k < n ? marks("p" + (k + 1), 1) : '<circle r="1"/>']);
    return drawn({ frames: [marks("p1", 1)], parts }).left;
  })
};

// ---- reacting parts inside reacting parts, made by asobi: drawn whole ---------
if (process.argv[3]) {
  out.nested = { count: 0, cut: [] };
  for (const { name, reel } of JSON.parse(fs.readFileSync(process.argv[3], "utf8"))) {
    const prep = P.prepare(reel);
    const first = () => 0, last = (id, k, d) => d.frames.length - 1;
    const whole = reel.frames.every((_, i) => [first, last].every((pick) => !P.compose(prep, i, pick).pieces.join("").includes("<!--asobi:")));
    out.nested.count++;
    if (!whole) out.nested.cut.push(name);
  }
}

// ---- numbers -> frames ------------------------------------------------------
out.valueIndex = [-1, 0, 0.24, 0.26, 0.5, 0.99, 1, 2, NaN].map((v) => P.valueIndex(v, 5));
out.onceIndex = [0, 33, 66, 99, 100, 140].map((ms) => P.onceIndex(1000, 1000 + ms, 30, 3));

// ---- beats on an onset series (dB the low bins rose, 60 frames a second, 10 s) --
function beats(onset) {
  const detect = P.makeBeat();
  let n = 0;
  for (let i = 0; i < 600; i++) if (detect(onset(i / 60, i), i / 60)) n++;
  return n;
}
let seed = 1;
const rnd = () => (seed = (seed * 16807) % 2147483647) / 2147483647;
const jitter = () => (rnd() - 0.5) * 0.06;
const kickAt = (i, every) => i % every === 0; // a kick on this frame
out.beats = {
  kicks120: beats((t, i) => (kickAt(i, 30) ? 28 : kickAt(i - 1, 30) ? 10 : 1)),
  // kicks with hats between them (onset 7) and small wobbles
  withHats: beats((t, i) => (kickAt(i, 30) ? 25 : kickAt(i - 15, 30) ? 7 : rnd() * 3)),
  silence: beats(() => 0),
  noise: beats(() => rnd() * 8),        // busy noise: wobbles only, no beats
  fast: beats((t, i) => (kickAt(i, 6) ? 30 : 0)) // 600 BPM: never closer than 0.2 s
};

// ---- the listener: dB series in, 0..1 out ------------------------------------
function listen(series, seconds) {
  const L = P.makeListener();
  const trace = [];
  for (let i = 0; i < seconds * 60; i++) {
    const t = i / 60;
    L.step(series(t), t, 1 / 60);
    trace.push({ volume: L.volume, low: L.low, mid: L.mid, high: L.high, pitch: L.pitch, beats: L.beats });
  }
  return trace;
}
const last = (trace) => trace[trace.length - 1];
const silent = { volume: -Infinity, low: -Infinity, mid: -Infinity, high: -Infinity, centre: 0, onset: 0 };
const loud = { volume: -12, low: -14, mid: -20, high: -30, centre: 300, onset: 1 };
out.listener = {
  silence: last(listen(() => silent, 3)),
  // music for 3 s, then silence: everything settles at exactly 0 except pitch,
  // which holds 2 s and then eases back to 0
  afterMusic: last(listen((t) => (t < 3 ? loud : silent), 3.5)),
  afterMusicLong: last(listen((t) => (t < 3 ? loud : silent), 8)),
  // a quiet room: noise around -62 dBFS with wobbles
  room: last(listen(() => { const n = -62 + jitter() * 60; return { volume: n, low: n - 3, mid: n - 4, high: n - 6, centre: 900, onset: rnd() * 8 }; }, 10)),
  // steady music: the volume sits high, the high band is weak but not 0
  steady: last(listen(() => loud, 3)),
  // attack is fast, release slower: frames to go from 0 to 0.9 and back to 0.1
  attack: (() => { const tr = listen((t) => (t < 1 ? silent : loud), 2); return tr.findIndex((x) => x.volume > 0.9) - 60; })(),
  release: (() => {
    const tr = listen((t) => (t < 2 ? loud : { volume: -40, low: -42, mid: -48, high: -58, centre: 300 }), 3);
    return tr.slice(120).findIndex((x) => x.volume < 0.1);
  })(),
  // a sweep 100 Hz -> 3000 Hz: pitch rises from near 0 to near 1
  sweep: (() => {
    const tr = listen((t) => ({ volume: -12, low: -12, mid: -12, high: -12, centre: 100 * Math.pow(30, t / 10) }), 10);
    return [0, 2, 4, 6, 8, 10].map((s) => +tr[Math.min(599, s * 60)].pitch.toFixed(2));
  })(),
  // 120 BPM kicks in the low band
  kickBeats: last(listen((t) => {
    const k = Math.exp(-((t % 0.5) / 0.12)), first = t % 0.5 < 1 / 60;
    const db = -10 + 20 * Math.log10(k);
    return { volume: db, low: db, mid: db - 15, high: -Infinity, centre: 60, onset: first ? 28 : 0 };
  }, 10)).beats,
  // the same kicks while the volume is below the room's noise: no beats
  quietKicks: last(listen((t) => ({ volume: -95, low: -95, mid: -99, high: -Infinity, centre: 60, onset: t % 0.5 < 1 / 60 ? 28 : 0 }), 10)).beats
};

// ---- bands (DESIGN.md section 16, 値): n of them from 40 Hz to 16 kHz -------
// bandDb on spectra of 4096 at 48 kHz (bins 11.7 Hz apart), then the listener's levels.
{
  const hz = 48000 / 4096;
  const spec = (f) => Float32Array.from({ length: 2048 }, (_, i) => f(i * hz, i));
  const db = (s, n) => {
    const e = Array.from({ length: n + 1 }, (_, k) => 40 * Math.pow(400, k / n)), o = [];
    P.bandDb(s, hz, e, -20, o);
    return o.map((v) => +v.toFixed(2));
  };
  const pink = spec((f) => (f > 0 ? -10 * Math.log10(f) - 20 : -Infinity)); // the same power in each octave
  const quiet = spec(() => -Infinity);
  // the levels of n bands after the series of spectra, as 0..1 (two decimals)
  const levels = (n, steps) => {
    const L = P.makeListener(), at = [];
    for (let j = 0; j < n; j++) at.push(L.band(n, j)); // asking makes them; they are measured from the next step on
    steps.forEach(([s, volume, seconds], k) => {
      for (let i = 0; i < seconds * 60; i++) L.step({ volume, low: volume, mid: volume, high: volume, centre: 1000, onset: 0, spec: s, hz }, k * 10 + i / 60, 1 / 60);
    });
    return { before: at, after: Array.from({ length: n }, (_, j) => +L.band(n, j).toFixed(2)) };
  };
  const tone = spec((f, i) => (i === 85 ? -20 : -Infinity)); // 996 Hz: band 4 of 8 (800 to 1692 Hz)
  out.bands = {
    spike: db(tone, 8),
    edge: db(spec((f, i) => (i === 68 ? -20 : -Infinity)), 8), // 791 to 803 Hz: bands 3 and 4 share it
    pink8: db(pink, 8),
    pink64: db(pink, 64),
    white: db(spec(() => -30), 8), // the same power at every frequency: more in the wider bands
    one: db(pink, 1),
    silence: db(quiet, 4),
    none: db(undefined, 4),
    tone: levels(8, [[tone, -20, 1]]),
    even: levels(8, [[pink, -20, 1]]),
    many: levels(64, [[pink, -20, 1]]),
    hushed: levels(8, [[pink, -20, 1], [quiet, -Infinity, 1]])
  };
}

// ---- a Canvas reel's reacts as parts (prepare's list) ------------------------
{
  const reacts = [{ turn: "click", length: 1 }, { turn: "hover", length: 1 }, { turn: "key", key: "a", length: 1 },
                  { turn: "beat", from: "music", sound: "pop", length: 1 }, { turn: "value", from: "mouse_y", length: 1 },
                  { turn: "value", from: "mic", band: 2, length: 1 }];
  const prep = P.prepare({ asobi: "canvas" }, reacts);
  out.reacts = { ids: prep.ids, has: prep.has, same: prep.parts === reacts, none: P.prepare({ asobi: "canvas" }, []) };
}

// ---- asobi's own sound: which parts sound, which song a Reel plays -----------
out.sound = {
  partSound: [
    { turn: "click", sound: "pop" }, { turn: "key", note: 60 }, { turn: "beat", from: "music", sound: "bell" },
    { turn: "value", from: "mic", sound: "pop" },      // value parts never sound
    { turn: "click", sound: "boom" },                  // not one of the six: silent
    { turn: "click", note: 200 }, { turn: "hover" }
  ].map((d) => P.partSound(d)),
  hasSound: [
    P.prepare({ frames: ["x"], parts: { p1: { frames: ["a"], turn: "click", sound: "kick" } } }).has.sound,
    P.prepare({ frames: ["x"], parts: { p1: { frames: ["a"], turn: "click" } } }).has.sound
  ],
  songOf: [
    { song: { id: "3f9a0c2b7d1e", src: "/song/3f9a0c2b7d1e", volume: 0.5 } },
    { song: { id: "3f9a0c2b7d1e", src: "data:audio/mpeg;base64,AAAA" } }, // volume absent: 1
    { song: { id: "a", src: "x.mp3", volume: 7 } },                       // clamped
    { song: { id: "a" } }, {}
  ].map((r) => P.songOf(r))
};

// ==== stage 3: the hand (手元) on pretend pages ===================================
const SOURCE = fs.readFileSync(process.argv[2], "utf8");

// A pretend page with its own clock (performance.now, timeOrigin) and frames.
// page.frame(ms) runs one animation frame at that time; page.key(k) presses k.
function page(timeOrigin) {
  const pg = { now: 0, queue: [], draws: [], doc: {}, win: {} };
  const listeners = (table) => ({
    addEventListener(type, fn) { (table[type] = table[type] || []).push(fn); },
    removeEventListener(type, fn) { table[type] = (table[type] || []).filter((f) => f !== fn); }
  });
  function classList() {
    const set = new Set();
    return { add: (c) => set.add(c), remove: (c) => set.delete(c), contains: (c) => set.has(c),
             toggle: (c, on) => { const want = on === undefined ? !set.has(c) : !!on; if (want) set.add(c); else set.delete(c); return want; },
             toString: () => [...set].join(" ") };
  }
  function element(tag) {
    const table = {};
    let text = "", html = "";
    const node = {
      tagName: tag.toUpperCase(), children: [], attributes: {}, style: { setProperty() {} }, parentNode: null,
      appendChild(child) { child.parentNode = node; node.children.push(child); return child; },
      removeChild(child) { node.children = node.children.filter((c) => c !== child); return child; },
      remove() { if (node.parentNode) node.parentNode.removeChild(node); },
      get firstChild() { return node.children[0] || null; },
      setAttribute(k, v) { node.attributes[k] = String(v); }, getAttribute(k) { return k in node.attributes ? node.attributes[k] : null; },
      removeAttribute(k) { delete node.attributes[k]; },
      matches() { return false; }, querySelector() { return null; }, querySelectorAll() { return []; },
      getContext(kind) { return kind === "webgl" ? null : node.ctx || (node.ctx = { canvas: node }); }, // no WebGL here
      captureStream: (fps) => ({ fps, addTrack() {} }), getBoundingClientRect() { return { left: 0, top: 0, width: 800, height: 600 }; },
      addEventListener(type, fn) { (table[type] = table[type] || []).push(fn); },
      removeEventListener(type, fn) { table[type] = (table[type] || []).filter((f) => f !== fn); },
      fire(type, e) { (table[type] || []).forEach((fn) => fn(e)); },
      // textContent "" empties an element (as in a browser)
      get textContent() { return text; }, set textContent(v) { text = String(v); if (text === "") node.children = []; },
      get innerHTML() { return html; }, set innerHTML(v) { html = String(v); }
    };
    node.classList = classList();
    Object.defineProperty(node, "className", { get: () => node.classList.toString(), set: (v) => String(v).split(/\s+/).filter(Boolean).forEach(node.classList.add) });
    return node;
  }
  const document = Object.assign(listeners(pg.doc), {
    head: element("head"), documentElement: element("html"), hidden: false,
    createElement: element, createElementNS: (ns, tag) => element(tag), getElementById: () => null
  });
  const sb = Object.assign(listeners(pg.win), {
    document, navigator: { language: "en" }, console, performance: { now: () => pg.now, timeOrigin },
    requestAnimationFrame: (fn) => { pg.queue.push(fn); return pg.queue.length; }, cancelAnimationFrame() {},
    setTimeout: () => 0, clearTimeout() {}, setInterval: () => 0, clearInterval() {}
  });
  sb.window = sb;
  // The painter stub: the reel's own reacts; every draw written down (hit takes
  // the pixels of the last draw, W by H, as paint.js's does).
  sb.AsobiCheck = { reel: (r) => r };
  sb.AsobiPaint = { prepare: (r) => ({ moving: !!r.moving, reacts: r.reacts, hit: (x) => (r.hit ? r.hit(x) : []),
    draw(ctx, w, h, o) {
      this.W = w; this.H = h;
      pg.draws.push({ t: o.t, drive: Array.from(o.drive || []), halt: Array.from(o.halt || []), at: pg.now, w, h, canvas: ctx.canvas,
                      beat: o.beat && { t: o.beat.t, drive: Array.from(o.beat.drive || []), halt: Array.from(o.beat.halt || []) } });
    } }) };
  vm.createContext(sb);
  vm.runInContext(SOURCE, sb);
  pg.sb = sb; pg.document = document; pg.element = element;
  pg.frame = (ms) => { pg.now = ms; const q = pg.queue; pg.queue = []; q.forEach((fn) => fn(ms)); };
  pg.run = (from, to) => { for (let t = from; t <= to + 1e-9; t += 1000 / 60) pg.frame(t); };
  pg.key = (key, extra) => (pg.doc.keydown || []).forEach((fn) => fn(Object.assign({ key, repeat: false, target: { tagName: "BODY" } }, extra)));
  pg.last = () => pg.draws[pg.draws.length - 1];
  pg.mount = (options) => {
    const host = element("div"), player = sb.AsobiPlayer.mount(host, options), root = host.children[0];
    const find = (cls, from = root) => from.children.find((c) => c.classList.contains(cls));
    const corner = find("asobi-corner"), paper = root.children.find((c) => c.tagName === "CANVAS");
    return { player, root, paper, badge: find("asobi-paused"), corner, meter: find("asobi-meter", corner), knobs: find("asobi-knobs", corner),
             controls: find("asobi-controls"),
             click: (x) => root.fire("pointerdown", { clientX: x, clientY: 10, target: paper, pointerType: "mouse" }),
             knob: (i, v) => { const input = find("asobi-knobs", corner).children[i].children[0]; input.value = String(v); input.oninput(); } };
  };
  return pg;
}
// A hand-written Canvas reel for the stub: its reacts as paint.js lists them.
const canvasReel = (reacts, values, extra) => Object.assign({ asobi: "canvas", v: 1, view: [0, 0, 100, 100], background: [0, 0, 0, 1],
  reacts: reacts.map((r) => Object.assign({ length: 1 }, r)), values: values || {}, code: null, error: null }, extra);
const near = (a, b) => Math.abs(a - b) < 1e-9;
const hand = {};

// ---- values and their speeds (値 → 速さ) -------------------------------------
{
  const pg = page(1e12), h = pg.mount();
  h.player.update(canvasReel([{ turn: "value", key: "v" }, { turn: "value", key: "t", toggle: true },
                              { turn: "value", beat: "mic" }, { turn: "value", slider: "size" }],
                             { sliders: ["size"], toggles: ["t"] }));
  pg.frame(0);
  const at = (i, ms) => (pg.frame(ms), pg.last().drive[i]);
  const taus = [0, 250, 500, 600];
  pg.now = 1000; pg.key("v");
  const pressed = taus.map((ms) => at(0, 1000 + ms));
  pg.now = 2000; pg.key("t");
  const switched = taus.map((ms) => at(1, 2000 + ms));
  pg.frame(2900); pg.sb.AsobiPlayer._internals.feed("mic", { volume: 0.5, beat: true });
  const beat = taus.map((ms) => at(2, 3000 + ms));
  pg.sb.AsobiPlayer._internals.feed("mic", null);
  // the switch back after 0.2 s: from where it is, never a jump
  pg.frame(4000); pg.key("t"); // off (it was on)
  pg.run(4000 + 1000 / 60, 4800);
  pg.now = 5000; pg.key("t"); // on
  const trace = [];
  for (let ms = 5000; ms <= 5900; ms += 1000 / 60) {
    if (Math.abs(ms - 5200) < 1e-6 || (ms > 5200 && trace.length && trace[trace.length - 1][0] < 5200)) { pg.now = 5200; pg.key("t"); } // off again
    trace.push([ms, at(1, ms)]);
  }
  let step = 0;
  for (let i = 1; i < trace.length; i++) step = Math.max(step, Math.abs(trace[i][1] - trace[i - 1][1]));
  const top = Math.max(...trace.map((x) => x[1]));
  h.knob(0, 0.7); pg.frame(6000);
  const slider = pg.last().drive[3];
  h.knob(0, 3); pg.frame(6100); // a range input never gives more than its max; 0..1 anyway
  hand.values = { pressed, switched, beat, back: { step, top, end: trace[trace.length - 1][1] }, slider, clamped: pg.last().drive[3] };
}

// ---- switches: one a key, together, kept across a new Reel ------------------
{
  const pg = page(1e12), h = pg.mount();
  const reacts = [{ turn: "key", key: "1", toggle: true, everys: [2], length: 2 }, { turn: "value", key: "1", toggle: true },
                  { turn: "key", key: "1", toggle: true, everys: [1] }, { turn: "key", key: "1", length: 1 }];
  h.player.update(canvasReel(reacts, { toggles: ["1"] }));
  pg.frame(0);
  pg.now = 500; pg.key("1");
  pg.frame(1000);
  const on = pg.last();
  h.player.update(canvasReel(reacts.concat([{ turn: "key", key: "1", toggle: true, everys: [0.5] }]), { toggles: ["1"] })); // a new Reel, one more react
  pg.frame(1100);
  const kept = pg.last();
  pg.now = 1200; pg.key("1", { repeat: true }); // held: not a press
  pg.frame(1300);
  const held = pg.last();
  pg.now = 1400; pg.key("1"); // off: each goes on to the end of its round
  pg.frame(1500);
  const off = pg.last();
  pg.run(1500, 3000);
  hand.switches = {
    on: { drive: on.drive, halt: on.halt },
    kept: { drive: kept.drive, halt: kept.halt }, held: held.drive,
    off: { drive: off.drive, halt: off.halt }, rest: pg.last().drive, restHalt: pg.last().halt
  };
}

// ---- pressed again while stopping: 1,000 seeded presses against the rules ----
// A toggle react with two words (every 1.5 s and 2 s, D12). Each frame the
// player's drive and halt must be what the rules give, and each word's motion
// (paint.js's q) must move on smoothly or rest, never jump.
{
  const pg = page(1e12), h = pg.mount(), E = [1.5, 2];
  h.player.update(canvasReel([{ turn: "key", key: "1", toggle: true, everys: E, length: 2 }], { toggles: ["1"] }));
  let s = 7;
  const rand = () => (s = (s * 16807) % 2147483647) / 2147483647;
  const presses = [];
  for (let t = 0.3, i = 0; i < 1000; i++) presses.push(t += 0.05 + rand() * 1.2); // seconds
  // the rules (DESIGN.md section 16, トグル): rest | on(start) | stopping(start, h, again)
  let st = { on: false }, frame = 0, bad = 0, worst = 0, jumps = 0, rests = 0;
  const end = (x) => Math.max(...E.map((e) => Math.ceil(x / e - 1e-9) * e));
  const settle = (t) => {
    if (st.on && st.h !== undefined && t - st.start >= end(st.h - st.start)) {
      st = st.again ? { on: true, start: st.start + end(st.h - st.start) } : { on: false };
    }
  };
  const want = (t) => (settle(t), st.on ? [t - st.start, st.h === undefined ? Infinity : st.h - st.start] : [0, Infinity]);
  const q = (v, hh, e) => ((v < Math.ceil(hh / e - 1e-9) * e ? v : 0) / e) % 1; // a word's place in its round (0..1)
  let prev = null, p = 0;
  const last = presses[presses.length - 1] + 6;
  for (let t = 0; t <= last; t += 1 / 60, frame++) {
    while (p < presses.length && presses[p] <= t) {
      const tp = presses[p++];
      settle(tp);
      if (!st.on) st = { on: true, start: tp };
      else if (st.h === undefined) st.h = tp, st.again = false;
      else st.again = !st.again;
      pg.now = tp * 1000; pg.key("1");
    }
    pg.frame(t * 1000);
    const d = pg.last(), [v, hh] = want(t);
    const err = Math.abs(d.drive[0] - v) + (d.halt[0] === hh ? 0 : Math.abs(d.halt[0] - hh) || 1);
    worst = Math.max(worst, err);
    if (err > 1e-6) bad++;
    const places = E.map((e) => q(d.drive[0], d.halt[0], e));
    if (prev) places.forEach((x, k) => {
      const moved = (x - prev[k] + 1) % 1; // forward, a round wraps
      if (x === 0 && prev[k] !== 0) { if (prev[k] < 1 - 2 / 60 / E[k] && prev[k] > 2 / 60 / E[k]) jumps++; else rests++; } // rests only at the end of its round
      else if (x !== 0 && moved > 1.5 / 60 / E[k] + 1e-9) jumps++;
    });
    prev = places;
  }
  hand.repress = { presses: presses.length, frames: frame, bad, worst, jumps, rests };
}

// ---- P: the whole picture stops; only sliders move it -------------------------
{
  const pg = page(1e12), h = pg.mount();
  const reel = canvasReel([{ turn: "value", slider: "a" }, { turn: "value", from: "mouse_x" }, { turn: "click" }, { turn: "key", key: "k" },
                           { turn: "value", beat: "mic" }, { turn: "value", from: "mic" }, { turn: "value", key: "v" },
                           { turn: "key", key: "1", toggle: true, everys: [1] }, { turn: "value", key: "1", toggle: true }],
                          { sliders: ["a"], toggles: ["1"] }, { moving: true, hit: () => [2] });
  h.player.update(reel);
  pg.run(0, 1000);
  // P comes 10 ms after the frame at 1 s: the picture as it is on screen, 1 s. (A frame's time,
  // Chrome's, can even be before a key handled ahead of that frame: the clock is the frames'.)
  pg.frame(1000); pg.now = 1010; pg.key("p");
  const n = pg.draws.length;
  pg.frame(1000 + 1000 / 60);
  const frozen = pg.last();
  const before = JSON.stringify(frozen.drive);
  h.click(10); pg.key("k"); pg.key("v"); pg.key("1");
  h.root.fire("pointermove", { clientX: 700, clientY: 10 }); // the mouse moves (mouse_x 1 once going again)
  pg.sb.AsobiPlayer._internals.feed("mic", { volume: 0.9, beat: true });
  pg.run(1100, 2000);
  const still = { draws: pg.draws.length - n, drive: JSON.stringify(pg.last().drive) === before, t: pg.last().t };
  h.knob(0, 0.6); pg.frame(2100);
  const slid = pg.last().drive;
  // a new Reel while paused: drawn at the paused moment, still paused
  h.player.update(reel); pg.frame(2200);
  const rebuilt = { t: pg.last().t, paused: !h.badge.hidden };
  pg.sb.AsobiPlayer._internals.feed("mic", null);
  pg.frame(3000); pg.now = 3020; pg.key("P"); // on again 20 ms after the frame at 3 s, later than the next frame's time
  pg.frame(3000 + 1000 / 60);
  const next = pg.last().t; // that frame: one frame on from 1 s, never back
  pg.frame(3500);
  const after = pg.last(), badgeAfter = !h.badge.hidden;
  // on a slider, the arrows (and Home, End, Page) are the slider's; 1 and P are still the player's
  const knob = h.knobs.children[0].children[0];
  pg.now = 3600; pg.key("ArrowRight", { target: knob }); pg.key("Home", { target: knob }); pg.key("1", { target: knob });
  pg.frame(4100);
  const onKnob = pg.last().drive.slice(7);
  pg.key("p", { target: knob });
  const knobPaused = !h.badge.hidden;
  const ja = page(1e12).mount({ language: "ja" }).badge.textContent;
  hand.pause = { text: [h.badge.textContent, ja], badge: rebuilt.paused, frozenT: frozen.t, still, slid, rebuilt, next, after: { t: after.t, drive: after.drive },
                 badgeAfter, onKnob, knobPaused };
}

// ---- the sliders' places, by name: rebuilds, gone and back, the 65th ----------
{
  const pg = page(1e12), h = pg.mount();
  const reel = (...names) => canvasReel(names.map((n) => ({ turn: "value", slider: n })), { sliders: names });
  const places = () => (pg.frame(pg.now + 20), pg.last().drive.slice());
  h.player.update(reel("a", "b")); pg.frame(0);
  h.knob(0, 0.3); h.knob(1, 0.6);
  const first = places();
  h.player.update(reel("b", "c"));
  const swapped = places();
  const labels = h.knobs.children.map((l) => [l.textContent, l.children[0].getAttribute("aria-label"), l.children[0].type, l.children[0].max]);
  h.player.update(reel("a"));
  const back = places();
  h.knob(0, 0.9);
  for (let i = 1; i <= 64; i++) h.player.update(reel("x" + i)); // a is the 64th gone name now: kept
  h.player.update(reel("a"));
  const kept = places();
  for (let i = 1; i <= 65; i++) h.player.update(reel("y" + i)); // a is the 65th: forgotten
  h.player.update(reel("a"));
  const forgotten = places();
  hand.sliders = { first, swapped, labels, back, kept, forgotten };
}

// ---- where the sliders start (0.5.0, DESIGN.md section 18): as each new Reel says, but one that
// was moved stays where it is; forgotten, it starts anew. A stage window shows the same at each step
{
  const pg = page(1e12), h = pg.mount(), sp = page(1e12), st = sp.mount({ controls: false, keys: false, sound: false }), apart = [];
  const save = (names, starts) => {
    const reel = canvasReel(names.map((n) => ({ turn: "value", slider: n })), Object.assign({ sliders: names }, starts && { starts }));
    [h, st].forEach((one) => one.player.update(reel));
    return places();
  };
  const places = () => {
    [pg, sp].forEach((one) => one.frame(one.now + 20));
    const drive = pg.last().drive.slice(), inputs = h.knobs.children.map((l) => +l.children[0].value);
    if (String(drive) !== String(sp.last().drive)) apart.push([drive, sp.last().drive.slice()]);
    return String(drive) === String(inputs) ? drive : { drive, inputs };
  };
  save(["a", "b"], [0.5, 0]);
  const alone = [pg, sp].map((one) => one.last().drive.slice()); // the stage window has no lead yet
  h.player.lead((m) => st.player.follow(structuredClone(m)));
  const opened = places(), changed = save(["a", "b"], [0.7, 0.2]);
  h.knob(0, 0.9);
  const moved = save(["a", "b"], [0.1, 0.4]), without = save(["a", "b"]);
  h.knob(1, 0); // moved to where it is
  const same = save(["a", "b"], [0.1, 0.6]), other = save(["c"], [1]), back = save(["a", "c"], [0.3, 0.8]);
  for (let i = 1; i <= 65; i++) save(["z" + i], [0.5]);
  const forgotten = save(["a"], [0.3]), again = save(["a"], [0.6]);
  hand.starts = { alone, opened, changed, moved, without, same, other, back, forgotten, again, apart };
}

// ---- a value read along its curve (0.5.0, DESIGN.md section 18): a line of 2 numbers, of 3
// and of 61, none; of a slider (paused too), and of a key, which falls the other way round
{
  const pg = page(1e12), h = pg.mount();
  const curves = [[0, 0.5], [1, 0], [0.25, 0.25], [0, 1, 0.5], Array.from({ length: 61 }, (_, i) => Math.pow(i / 60, 2)), undefined];
  const of = (source, curve) => Object.assign({ turn: "value" }, source, curve && { curve });
  h.player.update(canvasReel(curves.map((curve) => of({ slider: "s" }, curve)).concat(of({ key: "v" }, [1, 0])), { sliders: ["s"] }));
  pg.frame(0);
  const at = (v) => (h.knob(0, v), pg.frame(pg.now + 20), pg.last().drive.slice(0, -1));
  const slid = [0, 0.125, 0.5, 0.75, 0.999, 1].map((v) => [v, at(v)]);
  pg.now = 1000; pg.key("v");
  const pressed = [0, 250, 500, 600].map((ms) => (pg.frame(1000 + ms), pg.last().drive[curves.length]));
  pg.key("p");
  hand.curves = { curves, slid, pressed, paused: at(0.5) };
}

// ---- sliders on show: the Reel's controls: false keeps them, the page's hides them
{
  const pg = page(1e12);
  const reel = canvasReel([{ turn: "value", slider: "s" }], { sliders: ["s"] }, { controls: false });
  const shown = pg.mount(), hidden = pg.mount({ controls: false });
  shown.player.update(reel); hidden.player.update(reel);
  shown.root.fire("mousemove", {}); hidden.root.fire("mousemove", {});
  hand.controls = { reelOff: { knobs: shown.knobs.children.length, on: shown.knobs.classList.contains("asobi-on"), buttons: shown.controls.classList.contains("asobi-on") },
                    pageOff: { knobs: hidden.knobs.children.length, on: hidden.knobs.classList.contains("asobi-on") } };
}

// ---- knobs: true: the sliders alone when the page hides the controls (stage 6, T4)
{
  const pg = page(1e12);
  const reel = canvasReel([{ turn: "value", slider: "s" }], { sliders: ["s"] }, { moving: true });
  const shape = (h) => { h.root.fire("mousemove", {}); return { knobs: h.knobs.children.length, on: h.knobs.classList.contains("asobi-on"), buttons: h.controls.classList.contains("asobi-on"), hidden: h.controls.style.display === "none" }; };
  const pq = page(1e12), alone = pq.mount({ controls: false, knobs: true });
  alone.player.update(reel);
  const only = pg.mount({ controls: false, knobs: true }), off = pg.mount({ controls: false }), on = pg.mount({ controls: true, knobs: true }), plain = pg.mount();
  [only, off, on, plain].forEach((h) => h.player.update(reel));
  const seen = { only: shape(only), off: shape(off), on: shape(on), plain: shape(plain) };
  pq.frame(0); alone.knob(0, 0.4); pq.frame(6000);
  const moved = pq.last().drive[0];
  alone.knob(0, 0.9); pq.frame(12000);
  hand.knobsOnly = Object.assign(seen, { moved, again: pq.last().drive[0] });
}

// ---- the meter's rows (L) -----------------------------------------------------
{
  const rows = (reacts, options) => {
    const pg = page(1e12), h = pg.mount(options);
    h.player.update(canvasReel(reacts));
    pg.frame(0); pg.key("l"); pg.frame(20);
    const out = { on: h.meter.classList.contains("asobi-on"), rows: h.meter.children.map((r) => [r.textContent, r.children.length]) };
    pg.key("L"); pg.frame(40);
    out.off = !h.meter.classList.contains("asobi-on");
    return out;
  };
  hand.meter = {
    mic: rows([{ turn: "value", from: "mic" }]), music: rows([{ turn: "beat", from: "music" }]),
    both: rows([{ turn: "value", beat: "mic" }, { turn: "value", from: "music", what: "low" }]), none: rows([{ turn: "click" }]),
    ja: rows([{ turn: "click" }], { language: "ja" }).rows[0][0]
  };
  // L never starts the microphone: "click to listen" stays (another key starts it; this page has none)
  const pg = page(1e12), h = pg.mount();
  h.player.update(canvasReel([{ turn: "value", from: "mic" }]));
  const hint = () => (pg.frame(pg.now + 20), h.root.children.find((c) => c.classList.contains("asobi-listen")).textContent);
  const before = hint();
  pg.key("l");
  const afterL = hint();
  pg.key("x");
  hand.meter.hint = { before, afterL, afterX: hint() };
}

// ---- takes(): a key the code names is the code's, P and L too ----------------
{
  const pg = page(1e12), h = pg.mount();
  h.player.update(canvasReel([{ turn: "value", key: "p" }, { turn: "key", key: "1", toggle: true, everys: [1] }], { toggles: ["1"] }));
  pg.frame(0);
  const takes = ["p", "P", "1", "l", "x"].map((k) => h.player.takes(k));
  pg.key("p"); pg.frame(20);
  hand.takes = { takes, paused: !h.badge.hidden };
}

// ---- a stage: lead -> follow draws the same; bad messages are dropped ---------
// The hand's page opened 2.5 s before the stage's (another timeOrigin); each
// message goes over as a structured clone, at once, as BroadcastChannel's would.
{
  const A = 1e12, B = A + 2500;
  const hp = page(A), sp = page(B);
  const hand0 = hp.mount(), stage = sp.mount({ controls: false, keys: false, sound: false });
  const reacts = [{ turn: "click", toggle: true, everys: [2] }, { turn: "key", key: "1", toggle: true, everys: [1, 1.5] },
                  { turn: "value", key: "1", toggle: true }, { turn: "value", key: "v" }, { turn: "value", slider: "s" },
                  { turn: "value", from: "mouse_x" }, { turn: "hover" }, { turn: "beat", from: "mic" }, { turn: "value", from: "mic", band: 1 },
                  { turn: "value", beat: "mic" }, { turn: "key", key: "k" }];
  const reel = () => canvasReel(reacts, { sliders: ["s"], toggles: ["1"], bands: 4 }, { moving: true, hit: (x) => (x < 400 ? [0] : [6]) });
  hand0.player.update(reel()); stage.player.update(reel());
  const sent = [];
  const deliver = (m) => { sent.push(m.type); stage.player.follow(structuredClone(m)); };
  const FR = 1000 / 60, OPEN = 150; // the stage opens on the hand's frame 150 (2.5 s)
  let f = 0, worst = 0, frames = 0, differ = 0;
  const step = (n) => {
    for (const end = f + n; f < end; f++) {
      if (f >= OPEN && (f - OPEN) % 120 === 0) hand0.player.lead(deliver); // hello as it opens, then every 2 s
      hp.frame(f * FR); if (f >= OPEN) sp.frame(f * FR - 2500);
      const a = hp.last(), b = sp.last();
      if (f >= OPEN) {
        frames++;
        const d = Math.max(Math.abs(a.t - b.t), ...a.drive.map((x, i) => Math.abs(x - b.drive[i])),
                           ...a.halt.map((x, i) => (x === b.halt[i] ? 0 : Math.abs(x - b.halt[i]) || 1)));
        worst = Math.max(worst, d);
        if (d > 1e-6) differ++;
      }
    }
  };
  const now = () => (hp.now = (f - 0.5) * FR); // an event between two frames
  step(180);
  now(); hand0.click(10);                             // the pad on
  step(24); now(); hp.key("1");                       // the key's switch on
  step(18); now(); hp.key("v");                       // a pressed value
  step(18); hand0.knob(0, 0.42);                      // a slider
  hand0.root.fire("pointermove", { clientX: 600, clientY: 10 }); // the mouse, and over the hover react
  hp.sb.AsobiPlayer._internals.feed("mic", { volume: 0.5, low: 0.2, mid: 0.3, high: 0.4, pitch: 0.5, bands: [0.1, 0.2, 0.3, 0.4], beat: true });
  step(30);
  hp.sb.AsobiPlayer._internals.feed("mic", { volume: 0.6, low: 0.25, mid: 0.35, high: 0.45, pitch: 0.55, bands: [0.4, 0.3, 0.2, 0.1] });
  step(30); now(); hp.key("1");                       // the switch off: rounds end
  step(42); now(); hp.key("1");                       // on again while stopping
  step(24); now(); hand0.click(10);                   // the pad off (the mouse leaves the hover react)
  step(36); now(); hp.key("p");                       // pause
  step(48); hand0.knob(0, 0.8); step(18);             // a slider while paused
  now(); hp.key("p");                                 // on again
  step(90);
  const wall = A + f * FR;
  const same = { frames, differ, worst, types: [...new Set(sent)].sort() };

  // ---- 50 kinds of bad messages: all dropped, nothing changed --------------------
  let lead = null;
  hand0.player.lead((m) => { if (!lead) lead = m.id; });
  const good = {
    clock: { type: "clock", id: lead, origin: A, paused: null, hidden: false },
    values: { type: "values", id: lead, sliders: { s: 0.5 }, mouse: [0.5, 0.5] },
    sound: { type: "sound", id: lead, mic: { volume: 0.5, low: 0.5, mid: 0.5, high: 0.5, pitch: 0.5, bands: [0, 0, 0, 0], beat: 1 }, music: null },
    react: { type: "react", id: lead, n: reacts.length, plays: [[0, 1, null, false]], hovers: [[6, 1]], switches: { 1: [true, 1, 1] }, presses: { v: 1 } }
  };
  const bad = [
    null, 7, "clock", [], {}, { type: "clock" }, { type: "nope", id: lead }, { type: "hello" }, { type: "picture", id: lead, markup: "<g/>" },
    Object.assign({}, good.clock, { id: "x".repeat(33) }), Object.assign({}, good.clock, { id: 5 }), Object.assign({}, good.clock, { origin: "1" }),
    Object.assign({}, good.clock, { origin: NaN }), Object.assign({}, good.clock, { origin: Infinity }), Object.assign({}, good.clock, { paused: "1" }),
    Object.assign({}, good.clock, { paused: -Infinity }), Object.assign({}, good.clock, { paused: undefined }), Object.assign({}, good.clock, { hidden: "no" }),
    Object.assign({}, good.values, { sliders: { s: "0.5" } }), Object.assign({}, good.values, { sliders: { s: NaN } }), Object.assign({}, good.values, { mouse: [1] }),
    Object.assign({}, good.values, { mouse: ["1", 0] }), Object.assign({}, good.values, { mouse: undefined }), Object.assign({}, good.values, { sliders: null }),
    Object.assign({}, good.values, { id: "someone-else" }),
    Object.assign({}, good.sound, { mic: { volume: 0.5 } }), Object.assign({}, good.sound, { mic: 0.5 }), Object.assign({}, good.sound, { music: undefined }),
    Object.assign({}, good.sound, { mic: Object.assign({}, good.sound.mic, { beat: null }) }), Object.assign({}, good.sound, { mic: Object.assign({}, good.sound.mic, { pitch: Infinity }) }),
    Object.assign({}, good.sound, { mic: Object.assign({}, good.sound.mic, { bands: [0, 0, 0, "x"] }) }),
    Object.assign({}, good.react, { n: 3 }), Object.assign({}, good.react, { plays: [[99, 1, null, false]] }), Object.assign({}, good.react, { plays: [["0", 1, null, false]] }),
    Object.assign({}, good.react, { plays: [[0.5, 1, null, false]] }), Object.assign({}, good.react, { plays: [[3, 1, null, false]] }),  // a value react
    Object.assign({}, good.react, { plays: [[6, 1, null, false]] }),                                                                   // a hover react
    Object.assign({}, good.react, { plays: [[7, 1, 2, false]] }),                                                                      // a halt on no toggle
    Object.assign({}, good.react, { plays: [[0, "1", null, false]] }), Object.assign({}, good.react, { plays: [[0, NaN, null, false]] }),
    Object.assign({}, good.react, { hovers: [[0, 1]] }), Object.assign({}, good.react, { hovers: [[6, Infinity]] }),
    Object.assign({}, good.react, { plays: new Array(reacts.length + 1).fill([0, 1, null, false]) }),
    Object.assign({}, good.react, { switches: { 1: [true, "1", 1] } }), Object.assign({}, good.react, { switches: { 1: 5 } }),
    Object.assign({}, good.react, { switches: null }), Object.assign({}, good.react, { presses: { v: "now" } }), Object.assign({}, good.react, { plays: null }),
    Object.assign({}, good.react, { plays: [null] }),
    JSON.parse('{"type":"values","id":"' + lead + '","sliders":{"__proto__":{"polluted":1},"constructor":{"prototype":{"polluted":1}}},"mouse":"ab"}'),
    JSON.parse('{"type":"react","id":"' + lead + '","n":11,"plays":[],"hovers":[],"switches":{"__proto__":[true,1,1]},"presses":{"__proto__":{"polluted":1},"v":"x"}}')
  ];
  const T = wall - B + 20, look = () => (sp.frame(T), JSON.stringify([sp.last().t, sp.last().drive, sp.last().halt]));
  const drawnBefore = look();
  const answers = bad.map((m) => { try { return stage.player.follow(m); } catch (e) { return "threw"; } });
  hand.stage = {
    same, bad: bad.length, dropped: answers.filter((a) => a === false).length, threw: answers.filter((a) => a === "threw").length,
    unchanged: look() === drawnBefore,
    prototype: [({}).polluted, Object.prototype.polluted, vm.runInContext("({}).polluted", sp.sb), Object.keys(Object.prototype).length],
    good: Object.keys(good).map((k) => stage.player.follow(structuredClone(good[k])))
  };
}

// ---- which lead a stage follows, and when it lets go --------------------------
{
  const A = 1e12, sp = page(A + 1000), st = sp.mount({ controls: false, keys: false, sound: false });
  st.player.update(canvasReel([{ turn: "value", slider: "s" }, { turn: "hover" }, { turn: "value", from: "mic" }, { turn: "click" }],
                              { sliders: ["s"] }, { moving: true }));
  sp.frame(0);
  const clock = (id, origin, extra) => st.player.follow(Object.assign({ type: "clock", id, origin, paused: null, hidden: false }, extra));
  const t = () => (sp.frame(sp.now + 20), sp.last().t);
  const answers = {};
  answers.hiddenFirst = clock("a", A, { hidden: true });          // a hidden lead: not followed
  answers.first = clock("a", A);                                  // the first visible: followed
  const t1 = t();
  answers.other = clock("b", A - 50000);                          // another visible: not followed
  const t2 = t();
  answers.values = st.player.follow({ type: "values", id: "a", sliders: { s: 0.25 }, mouse: null });
  answers.sound = st.player.follow({ type: "sound", id: "a", mic: { volume: 0.7, low: 0, mid: 0, high: 0, pitch: 0, bands: [], beat: 0 }, music: null });
  answers.react = st.player.follow({ type: "react", id: "a", n: 4, plays: [[3, t2 - 0.1, null, false]], hovers: [[1, t2]], switches: {}, presses: {} });
  sp.frame(sp.now + 20);
  const attached = sp.last().drive.slice();
  sp.frame(sp.now + 600);                                         // no sound for 0.6 s: silence
  const quiet = sp.last().drive[2];
  answers.otherValues = st.player.follow({ type: "values", id: "b", sliders: { s: 1 }, mouse: null }); // not its lead
  answers.hides = clock("a", A, { hidden: true });                // its lead hides...
  answers.switch = clock("b", A - 50000);                         // ...and another shows: that one
  const t3 = t();
  answers.byeOther = st.player.follow({ type: "bye", id: "a" });  // not its lead any more
  answers.pause = clock("b", A - 50000, { paused: 77 });          // its lead paused at 77 s
  const t4 = t(); sp.frame(sp.now + 1000); const t5 = sp.last().t;
  const F = sp.now; sp.now = F + 20;                              // the bye comes 20 ms after the frame on screen:
  answers.bye = st.player.follow({ type: "bye", id: "b" });       // gone: goes on from 77 s by itself, from that frame
  sp.frame(F + 1000 / 60); const byeNext = sp.last().t;           // the next frame (its time before the bye's): never back
  sp.frame(F + 1000);
  const left = sp.last();
  answers.again = clock("c", A);                                  // a new lead: its clock (one jump)
  const t6 = t();
  sp.frame(sp.now + 5100);                                        // 5 s without a word: let go
  answers.afterQuiet = st.player.follow({ type: "values", id: "c", sliders: { s: 0.5 }, mouse: null });
  // a closed channel throws on send: the hand goes on drawing, and stops sending
  const hp = page(A), h = hp.mount();
  h.player.update(canvasReel([{ turn: "value", slider: "s" }], { sliders: ["s"] }, { moving: true }));
  let tries = 0;
  h.player.lead(() => { tries++; throw new Error("closed"); });
  hp.run(0, 500);
  const drawn = hp.draws.length;
  hand.leads = { answers, t1, t2, t3, t4, t5, byeNext, attached, quiet, left: { t: left.t, drive: left.drive }, t6, closed: { drawn, tries } };
}

// ---- P while the sound changes every frame: the hand stays on the sound of the frame on
// screen, and its stage draws the same (DESIGN.md section 16, D14; paused, the canvases the
// same). Only the slider moves them. A new Reel while paused keeps that sound; its bands
// only for as many bands (another number: none, as the stage takes them).
{
  const A = 1e12, hp = page(A), sp = page(A); // one timeOrigin: the two clocks the same to the last bit (a beat's frame too)
  const hand1 = hp.mount(), stage = sp.mount({ controls: false, keys: false, sound: false });
  const reacts = [{ turn: "value", from: "mic" }, { turn: "value", from: "mic", what: "low" }, { turn: "value", from: "mic", band: 2 },
                  { turn: "value", from: "music", what: "pitch" }, { turn: "value", from: "music", band: 0 }, { turn: "value", slider: "s" },
                  { turn: "value", beat: "mic" }, { turn: "value", key: "v" }, { turn: "value", key: "1", toggle: true }, { turn: "value", from: "mouse_x" }];
  const reel = (bands) => canvasReel(reacts, { sliders: ["s"], toggles: ["1"], bands }, { moving: true });
  const I = hp.sb.AsobiPlayer._internals, FR = 1000 / 60;
  // What the analysis gives in frame f (measured as the frame begins): every value moves every frame, a beat every 20 frames.
  const heard = (f, k) => {
    const v = (i) => 0.05 + ((f * 7 + i * 3 + k) % 19) / 20;
    return { volume: v(0), low: v(1), mid: v(2), high: v(3), pitch: v(4), bands: [v(5), v(6), v(7), v(8)], beat: f % 20 === 0 };
  };
  hand1.player.update(reel(4)); stage.player.update(reel(4));
  let f = 0, frames = 0, differ = 0, worst = 0;
  const step = (n) => {
    for (const end = f + n; f < end; f++) {
      I.feed("mic", heard(f, 0)); I.feed("music", heard(f, 7));
      if (f % 120 === 0) hand1.player.lead((m) => stage.player.follow(structuredClone(m))); // hello every 2 s
      hp.frame(f * FR); sp.frame(f * FR);
      const a = hp.last(), b = sp.last(), d = Math.max(Math.abs(a.t - b.t), ...a.drive.map((x, i) => Math.abs(x - b.drive[i])));
      frames++; worst = Math.max(worst, d); if (d > 1e-9) differ++;
    }
  };
  const between = () => (hp.now = (f - 0.5) * FR); // an event between two frames
  const both = () => ({ hand: hp.last().drive, stage: sp.last().drive });
  const update = (bands) => { hand1.player.update(reel(bands)); stage.player.update(reel(bands)); step(2); return both(); };
  step(40); between(); hp.key("1");                     // the switch on
  step(12); between(); hp.key("v");                     // a pressed value
  hand1.root.fire("pointermove", { clientX: 200, clientY: 10 });
  step(10);
  const onScreen = hp.last();
  between(); hp.key("p");                               // P after the frame on screen (onScreen), before the next frame's sound
  step(1);
  const paused = hp.last(), n0 = hp.draws.length;
  hand1.root.fire("pointermove", { clientX: 700, clientY: 10 });
  between(); hp.key("v"); hp.key("1");                  // paused: keys, the mouse, the sound and its beats change nothing
  step(60);
  const still = { draws: hp.draws.length - n0, drive: hp.last().drive };
  hand1.knob(0, 0.7); step(2);
  const slid = both();
  const rebuilt = update(4), eight = update(8), back = update(4); // new Reels while paused (8 bands, then 4 again)
  between(); hp.key("p"); step(2);                      // on again: the sound as heard now
  const live = { hand: hp.last().drive[0], heard: heard(f - 1, 0).volume };
  step(30);
  hand.pausedSound = { onScreen: { t: onScreen.t, drive: onScreen.drive }, paused: { t: paused.t, drive: paused.drive }, still, slid,
                       rebuilt, eight, back, live, same: { frames, differ, worst } };
}

// ---- a beat's frame on a stage of another timeOrigin (opened 0.7 s before the hand's):
// its clock there may be a hair (1e-16 s) under the hand's. A since within 1e-9 s under 0
// counts as 0, as the part clock's phase does (DESIGN.md section 16), so both show the hit.
{
  const A = 1e12, hp = page(A), sp = page(A - 700), FR = 1000 / 60;
  const h = hp.mount(), st = sp.mount({ controls: false, keys: false, sound: false });
  const reel = () => canvasReel([{ turn: "value", beat: "mic" }], {}, { moving: true });
  h.player.update(reel()); st.player.update(reel());
  let beats = 0, both = 0, differ = 0;
  for (let f = 0; f < 3600; f++) {
    if (f % 120 === 0) h.player.lead((m) => st.player.follow(structuredClone(m))); // hello every 2 s
    hp.sb.AsobiPlayer._internals.feed("mic", { volume: 0.5, low: 0.5, mid: 0.5, high: 0.5, pitch: 0.5, bands: [], beat: f % 7 === 3 });
    hp.frame(f * FR); sp.frame(f * FR + 700);
    const a = hp.last().drive[0], b = sp.last().drive[0];
    if (a === 1) beats++, both += b > 1 - 1e-9;
    differ += Math.abs(a - b) > 1e-9;
  }
  hand.beatFrame = { beats, both, differ };
}

out.hand = hand;

// ==== stage 4: the screen effects (画面効果) on pretend pages ======================
// screen.js on the page; its targets are stand-ins writing down each draw (the
// source's size, the canvas filled, the strengths, t, glitch's step, the frame)
// and answering pg.ok (screen-check.mjs checks the effects' pixels in Chrome).
const SCREEN = fs.readFileSync(path.join(path.dirname(process.argv[2]), "screen.js"), "utf8");
function screenPage(timeOrigin, standIns) {
  const pg = page(timeOrigin);
  vm.runInContext(SCREEN, pg.sb);
  pg.fx = []; pg.targets = []; pg.ok = true;
  if (standIns !== false) pg.sb.AsobiScreen.target = () => {
    const T = { id: pg.targets.length, resets: 0, freed: false, reset() { T.resets++; }, free() { T.freed = true; },
      draw(src, out, L, t, step, frame) {
        pg.fx.push({ id: T.id, w: src.width, h: src.height, out: out.canvas, L: Object.assign({}, L), t, step, frame });
        return pg.ok;
      } };
    pg.targets.push(T);
    return T;
  };
  pg.lastFx = () => pg.fx[pg.fx.length - 1];
  return pg;
}
const fxReel = (screen, values, extra) => canvasReel([], values, Object.assign({ screen }, extra));
const HEADS = { feedback: { turn: "value", from: "mouse_x" }, pixelated: { turn: "value", slider: "pix" }, glitch: { turn: "value", beat: "mic" },
                chromatic: { turn: "value", key: "c", toggle: true }, crt: { turn: "value", key: "v" } };
const fx = {};

// ---- strengths from values, glitch's step, what the heads make the player hear --
{
  const pg = screenPage(1e12), h = pg.mount();
  h.player.update(fxReel(HEADS, { sliders: ["pix"], toggles: ["c"] }));
  pg.frame(0); // all 0: no effects, the picture as it is
  const first = { targets: pg.fx.length, painted: pg.draws.length, onPaper: pg.draws.every((d) => d.canvas === h.paper && d.w === 800) };
  const L = (name, ms) => (pg.frame(ms), pg.lastFx().L[name]);
  const taus = [0, 250, 500];
  h.knob(0, 0.42);
  const slider = L("pixelated", 500);
  pg.now = 1000; pg.key("v");
  const pressed = taus.map((ms) => L("crt", 1000 + ms));
  pg.now = 2000; pg.key("c");
  const switched = taus.map((ms) => L("chromatic", 2000 + ms));
  h.root.fire("pointermove", { clientX: 600, clientY: 10 });
  const mouse = L("feedback", 3100);
  pg.frame(3900); pg.sb.AsobiPlayer._internals.feed("mic", { volume: 0.5, beat: true });
  const beat = taus.map((ms) => L("glitch", 4000 + ms));
  const steps = [];
  pg.frame(4000 + 1000 / 60); steps.push(pg.lastFx().step);
  pg.sb.AsobiPlayer._internals.feed("mic", { volume: 0.5, beat: true });
  pg.frame(4600); steps.push(pg.lastFx().step);
  pg.sb.AsobiPlayer._internals.feed("mic", null);
  pg.key("l"); pg.frame(4700);
  const rows = h.meter.children.map((r) => [r.textContent, r.children.length]);
  const takes = ["c", "C", "v", "x"].map((k) => h.player.takes(k));
  const last = pg.lastFx();
  // glitch by a number: 12 patterns a second, from the clock
  const pg2 = screenPage(1e12), h2 = pg2.mount();
  h2.player.update(fxReel({ glitch: 0.5 }));
  const clockSteps = [0, 500, 1000, 1040, 2500].map((ms) => (pg2.frame(ms), pg2.lastFx().step));
  fx.values = { first, pressed, switched, slider, mouse, beat, steps, rows, takes,
                frame: { under: last.frame.under, side: last.frame.side, size: [last.w, last.h], paper: last.out === h.paper }, clockSteps };
}

// ---- when it draws: a still picture; glitch, feedback and crt; paused -----------
{
  // calm: the page prefers reduced motion (screen.js asks matchMedia once, when it first needs to know)
  const count = (screen, values, run, calm) => {
    const pg = screenPage(1e12);
    if (calm) pg.sb.matchMedia = (q) => ({ matches: q === "(prefers-reduced-motion: reduce)" });
    const h = pg.mount();
    h.player.update(fxReel(screen, values));
    pg.frame(0);
    const n = pg.fx.length;
    run = run || ((pg) => pg.run(1000 / 60, 1000));
    run(pg, h);
    return { first: n, then: pg.fx.length - n, painted: pg.draws.length };
  };
  fx.redraw = {
    crt: count({ crt: 0.6 }),                         // its band moves: every frame
    crtCalm: count({ crt: 0.6 }, null, null, true),   // no band when calm: once
    glitch: count({ glitch: 0.5, crt: 0.6 }),
    feedback: count({ feedback: 0.3 }),
    zero: count({ crt: 0 }),
    paused: count({ glitch: 0.5 }, null, (pg) => { pg.frame(100); pg.key("p"); pg.run(120, 1100); }),
    // a strength from the mic, its volume moving every frame: P after frame 30 keeps the strength of that frame
    pausedMic: count({ chromatic: { turn: "value", from: "mic" } }, null, (pg) => {
      for (let i = 1; i <= 60; i++) { pg.sb.AsobiPlayer._internals.feed("mic", { volume: 0.1 + (i % 7) / 10 }); pg.frame(i * 1000 / 60); if (i === 30) pg.key("p"); }
    }),
    pausedSlider: count({ crt: { turn: "value", slider: "k" }, feedback: 0.4 }, { sliders: ["k"] }, (pg, h) => {
      pg.frame(100); pg.key("p"); pg.run(120, 600);
      h.knob(0, 0.5); pg.run(620, 1100);
    }),
    slider: count({ chromatic: { turn: "value", slider: "k" } }, { sliders: ["k"] }, (pg, h) => { pg.run(20, 500); h.knob(0, 0.5); pg.run(520, 1000); })
  };
  // paused at the same t: drawn again only when a strength moves, at that t
  const pg = screenPage(1e12), h = pg.mount();
  h.player.update(fxReel({ crt: { turn: "value", slider: "k" }, feedback: 0.4 }, { sliders: ["k"] }));
  pg.run(0, 500); pg.key("p"); pg.run(520, 700);
  const n = pg.fx.length;
  h.knob(0, 0.7); pg.run(720, 900);
  fx.redraw.pausedAt = { draws: pg.fx.length - n, t: pg.fx.slice(n).map((d) => d.t), crt: pg.lastFx().L.crt };
}

// ---- a strength read along its curve (0.5.0) ---------------------------------
{
  const pg = screenPage(1e12), h = pg.mount();
  h.player.update(fxReel({ chromatic: { turn: "value", slider: "k", curve: [1, 0.5] } }, { sliders: ["k"] }));
  fx.curve = [0, 0.5, 1].map((v) => (h.knob(0, v), pg.frame(pg.now + 20), pg.lastFx().L.chromatic));
}

// ---- the size the effects work at: at most 1920 x 1080's pixels ----------------
{
  const pg = screenPage(1e12), S = pg.sb.AsobiScreen;
  const reel = fxReel({ crt: 0.6 }, {}, { view: [0, 0, 200, 100], background: [10, 20, 30, 1] });
  const pic = pg.sb.AsobiPaint.prepare(reel), out = pg.element("canvas");
  const at = (w, h, view) => {
    out.width = w; out.height = h;
    S.player(() => 0, {}, "en").paint(out.getContext("2d"), w, h, pic, { t: 1, view }, reel, true, true);
    const d = pg.lastFx(), p = pg.draws[pg.draws.length - 1];
    return { source: [d.w, d.h], painted: [p.w, p.h], side: +d.frame.side.toFixed(3), out: d.out === out };
  };
  fx.size = { uhd: at(3840, 2160), retina: at(3024, 1964), small: at(1280, 720), wide: at(1600, 600, [-50, 0, 300, 100]) };
}

// ---- no WebGL, or a draw that fails: the picture as it is, a notice once ---------
{
  const fallback = (options, standIns) => {
    const pg = screenPage(1e12, standIns), h = pg.mount(options);
    pg.ok = false;
    h.player.update(fxReel({ glitch: 0.5 }));
    pg.run(0, 300);
    const note = h.controls.children[0], first = note.textContent;
    note.textContent = "";
    pg.run(320, 600);
    return { note: first, again: note.textContent, tried: pg.fx.length, painted: pg.draws.length,
             onPaper: pg.draws.filter((d) => d.canvas === h.paper && d.w === 800).length };
  };
  fx.fallback = { failed: fallback(), noWebgl: fallback(undefined, false), ja: fallback({ language: "ja" }).note };
  // the page without screen.js: the picture as it is, no notice
  const pg = page(1e12), h = pg.mount();
  h.player.update(fxReel({ glitch: 0.5 }));
  pg.run(0, 300);
  fx.fallback.noScript = { painted: pg.draws.length, note: h.controls.children[0].textContent };
}

// ---- a recording: its own target, freed when it stops; the player's on destroy ---
{
  const pg = screenPage(1e12), h = pg.mount(), recorders = [];
  pg.sb.MediaRecorder = class {
    constructor(stream, o) { this.stream = stream; this.state = "inactive"; recorders.push(this); }
    start() { this.state = "recording"; }
    stop() { this.state = "inactive"; }
    static isTypeSupported(m) { return m === "video/webm"; }
  };
  h.player.update(fxReel({ crt: 0.6 }, {}, { view: [0, 0, 160, 90] }));
  pg.run(0, 200);
  pg.key("r");
  const from = pg.fx.length;
  pg.run(220, 1220);
  const film = pg.fx.slice(from).filter((d) => d.id === 1);
  pg.key("r");
  const freed = pg.targets.map((T) => T.freed);
  h.player.destroy();
  fx.recording = { fps: recorders[0].stream.fps, frames: film.length, sizes: [...new Set(film.map((d) => d.w + "x" + d.h))],
                   notPaper: film.every((d) => d.out !== h.paper), screen: pg.fx.slice(from).filter((d) => d.id === 0).length,
                   freed, destroyed: pg.targets.map((T) => T.freed) };
  // no MediaRecorder: the note says so (in its language)
  const q = page(1e12), g = q.mount(), j = q.mount({ language: "ja" });
  g.player.update(fxReel({ crt: 0.6 })); j.player.update(fxReel({ crt: 0.6 }));
  q.key("r");
  fx.recording.unavailable = [g.controls.children[0].textContent, j.controls.children[0].textContent];
}

// ---- a new reel, a jump in the clock: the feedback forgotten -------------------
{
  const pg = screenPage(1e12), h = pg.mount(), reel = fxReel({ feedback: 0.5 });
  h.player.update(reel);
  pg.run(0, 500);
  const T = pg.targets[0], r0 = T.resets;
  h.player.update(fxReel({ feedback: 0.5 }));
  pg.run(520, 700);
  const r1 = T.resets;
  pg.key("p"); pg.run(720, 900); pg.key("p"); pg.run(920, 1100); // P twice: the clock goes on, never jumps
  const r2 = T.resets;
  h.player.follow({ type: "clock", id: "lead", origin: 1e12 - 60000, paused: null, hidden: false }); // a lead's clock, a minute on
  pg.run(1120, 1300);
  // A stage's clock set a little back (as when its lead pauses a frame behind it): kept. A second back: forgotten.
  const r3 = T.resets, t3 = pg.lastFx().t;
  const lead = (ms) => h.player.follow({ type: "clock", id: "lead", origin: 1e12 - 60000 + ms, paused: null, hidden: false });
  lead(40); pg.run(1320, 1500);
  const r4 = T.resets, t4 = pg.fx.find((d, i) => i > 0 && d.t < pg.fx[i - 1].t).t - t3; // how far back it went
  lead(1040); pg.run(1520, 1700);
  fx.reset = { first: r0, newReel: r1 - r0, pause: r2 - r1, jump: r3 - r2, littleBack: r4 - r3, secondBack: T.resets - r4, back: Math.round(t4 * 1000) };
}

// ---- a stage: the lead's strengths and steps, from its messages -----------------
{
  const A = 1e12, B = A + 2500;
  const hp = screenPage(A), sp = screenPage(B);
  const hand = hp.mount(), stage = sp.mount({ controls: false, keys: false, sound: false });
  const reel = () => fxReel(HEADS, { sliders: ["pix"], toggles: ["c"] });
  hand.player.update(reel()); stage.player.update(reel());
  const deliver = (m) => stage.player.follow(structuredClone(m));
  const FR = 1000 / 60, OPEN = 150;
  let f = 0, frames = 0, differ = 0, worst = 0;
  const step = (n) => {
    for (const end = f + n; f < end; f++) {
      if (f >= OPEN && (f - OPEN) % 120 === 0) hand.player.lead(deliver);
      hp.frame(f * FR); if (f >= OPEN) sp.frame(f * FR - 2500);
      const a = hp.lastFx(), b = sp.lastFx();
      if (f >= OPEN + 1 && a && b) {
        frames++;
        const d = Math.max(Math.abs(a.t - b.t), Math.abs(a.step - b.step), ...Object.keys(HEADS).map((k) => Math.abs(a.L[k] - b.L[k])));
        worst = Math.max(worst, d);
        if (d > 1e-6) differ++;
      }
    }
  };
  const now = () => (hp.now = (f - 0.5) * FR);
  step(180);
  now(); hp.key("v");
  step(20); now(); hp.key("c");
  step(20); hand.knob(0, 0.6);
  hand.root.fire("pointermove", { clientX: 500, clientY: 10 });
  hp.sb.AsobiPlayer._internals.feed("mic", { volume: 0.5, beat: true });
  step(30);
  hp.sb.AsobiPlayer._internals.feed("mic", { volume: 0.5, beat: true });
  step(40);
  hp.sb.AsobiPlayer._internals.feed("mic", null);
  step(10); now(); hp.key("c");
  step(60);
  const seen = new Set(sp.fx.map((d) => d.step)).size;
  fx.stage = { frames, differ, worst, steps: seen, levels: Object.keys(HEADS).filter((k) => sp.fx.some((d) => d.L[k] > 0)) };
}

// ==== stage 6 (T4): mount's `song` function: where a Reel's song plays from (a Canvas ==
// reel after check.js passed it; an SVG reel as the page checked it, e.g. the playground's
// renderer: :svg). A refused reel never gets that far.
// A song's place in the page's sound state (the snapshot's song: id and src), with
// a check.js stub that refuses a reel marked `bad`.
{
  const song = { id: "s1", src: "assets/beat.wav", volume: 0.5 };
  const mountWith = (options) => {
    const pg = page(1e12), calls = [];
    pg.sb.AsobiCheck = { reel: (r) => { if (r.bad) throw new Error("refused"); return Object.assign({}, r); } };
    const opts = Object.assign({}, options);
    if (options && options.song) opts.song = (src) => { calls.push(src); return options.song(src); };
    const h = pg.mount(opts);
    return { pg, h, calls, heard: () => { const s = pg.sb.AsobiPlayer._internals.sound().song; return s && { id: s.id, src: s.src, volume: s.volume }; } };
  };
  const play = (m, reel) => (m.h.player.update(reel), m.pg.frame(0), m.heard());
  const none = mountWith(), url = mountWith({ song: (src) => "https://page.test/" + src });
  const nul = mountWith({ song: () => null }), empty = mountWith({ song: () => "" });
  const bad = mountWith({ song: () => "x.wav" }), svg = mountWith({ song: () => "x.wav" });
  const mute = mountWith({ sound: false, song: () => "x.wav" }), swap = mountWith({ song: (src) => "/p/" + src });
  const first = play(swap, canvasReel([], {}, { song }));
  const second = play(swap, canvasReel([], {}, { song: { id: "s2", src: "assets/other.wav" } }));
  out.song = {
    today: play(none, canvasReel([], {}, { song })),
    url: play(url, canvasReel([], {}, { song })),
    urlCalls: url.calls,
    null: play(nul, canvasReel([], {}, { song })),
    empty: play(empty, canvasReel([], {}, { song })),
    noSong: play(url, canvasReel([], {}, {})),
    noSongCalls: url.calls.length,
    refused: play(bad, canvasReel([], {}, { bad: true, song })),
    refusedCalls: bad.calls,
    svg: play(svg, { frames: ["<g/>"], fps: 1, view: [0, 0, 10, 10], background: "#000", song }),
    svgCalls: svg.calls,
    muted: play(mute, canvasReel([], {}, { song })),
    mutedCalls: mute.calls,
    switched: [first, second]
  };
}

out.screen = fx;

// ==== 0.4.1: OSC (DESIGN.md section 17) on pretend pages ===========================
// player.osc(m) as live.html hands it what /events sends ({ on }, { a, v }, { a },
// { a, v, was }): only an address the picture declares and a finite number; values
// 0..1 (in: lo..hi either way), on_osc's fall, a turn "osc" react played once with its
// sound, P, was, a stage by its lead's reacts, the meter, the screen effects. The sound
// graph is a stand-in (an AudioContext of no sound) so that the player's own
// record of the sounds it started (_internals.sound().played) can be read.
class ParamStub { constructor() { this.value = 0; } setValueAtTime() {} linearRampToValueAtTime() {} exponentialRampToValueAtTime() {} cancelScheduledValues() {} }
class NodeStub {
  constructor(ctx) {
    this.context = ctx; this.fftSize = 2048; this.frequencyBinCount = 1024;
    for (const k of ["gain", "frequency", "Q", "threshold", "knee", "ratio", "attack", "release"]) this[k] = new ParamStub();
  }
  connect() {} disconnect() {} start() {} stop() {}
  getFloatTimeDomainData(a) { a.fill(0); } getFloatFrequencyData(a) { a.fill(-100); }
}
class AudioStub {
  constructor() { this.currentTime = 0; this.sampleRate = 48000; this.state = "running"; this.destination = new NodeStub(this); }
  resume() { return Promise.resolve(); } close() {}
  createBuffer(c, n) { const d = new Float32Array(n); return { getChannelData: () => d }; }
}
for (const k of ["Gain", "DynamicsCompressor", "WaveShaper", "Analyser", "Oscillator", "BufferSource", "BiquadFilter"]) {
  AudioStub.prototype["create" + k] = function () { return new NodeStub(this); };
}
AudioStub.prototype.createMediaElementSource = function () { return new NodeStub(this); };

// ---- a song that cannot be played: each player that wants it says so, once ------------
// (a photo's: pending-check.js; in Chrome: test/notice_test.rb, which reads all of them)
{
  const lost = {}, song = (id) => ({ frames: ["<g/>"], fps: 1, view: [0, 0, 9, 9], song: { id, src: "/song/" + id } });
  const start = (...options) => {
    const pg = page(1e12), create = pg.document.createElement, audio = [];
    pg.sb.AudioContext = AudioStub; pg.sb.console = { warn: (w) => pg.warned.push(w) }; pg.warned = [];
    pg.document.createElement = (tag) => {
      const e = create(tag);
      // (on its way until it fails: stopped before it came, a browser says AbortError)
      if (tag === "audio") audio.push(Object.assign(e, { paused: true, plays: 0, play: () => { e.paused = false; e.plays++; return { then(came, not) { e.not = not; } }; },
        pause: () => { if (!e.paused) e.not({ name: "AbortError" }); e.paused = true; }, load() {} }));
      return e;
    };
    pg.fails = () => audio[audio.length - 1].fire("error", { type: "error" });
    pg.asked = () => audio.length;
    pg.plays = () => audio[audio.length - 1].plays;
    pg.players = [];
    pg.join = (o, id = "aaaa") => {
      const h = pg.mount(o), note = h.controls.children[0];
      h.said = [];
      Object.defineProperty(note, "textContent", { set: (words) => h.said.push(words) });
      pg.players.push(h);
      if (o.follows) h.player.follow({ type: "clock", id: "lead", origin: 1e12, paused: null, hidden: false });
      h.player.update(song(id));
      return h;
    };
    options.forEach((o) => pg.join(o).click(1));
    pg.answer = () => ({ said: pg.players.map((h) => h.said.slice()), lost: pg.players.map((h) => [...h.player.lost]), warned: pg.warned.slice() });
    return pg;
  };
  { // while it loads, nothing; once, saved again or clicked again; not again when it comes back; another file, again
    const pg = start({}), [h] = pg.players, waiting = pg.answer();
    pg.fails();
    h.player.update(song("aaaa")); h.click(2); pg.run(0, 500);
    const first = pg.answer(), asked = pg.asked();
    h.player.update({ frames: ["<g/>"] }); h.player.update(song("aaaa")); pg.fails();
    const back = pg.answer();
    h.player.update(song("bbbb")); pg.fails();
    lost.once = { waiting, first, asked, back, other: pg.answer() };
  }
  { // two players of one song, one with no buttons, one in Japanese; and one that follows another window
    const pg = start({}, { controls: false }, { language: "ja" }, { follows: true });
    pg.fails();
    lost.each = pg.answer();
  }
  { // the same players, but they come when it has failed: told as they come, not again by a click or a save; another song's is not
    const pg = start({});
    pg.fails();
    const late = [{}, { controls: false }, { language: "ja" }, { follows: true }].map((o) => pg.join(o));
    pg.join({}, "bbbb");
    const first = pg.answer();
    for (const h of late) { h.click(1); h.player.update(song("aaaa")); }
    pg.run(0, 500);
    const again = pg.answer(), asked = pg.asked();
    late[0].player.destroy(); late[0].player.update(song("aaaa"));
    lost.late = { first, again, asked, destroyed: pg.answer().said[1] };
  }
  { // it is another song's turn: what is heard of the last one is no matter
    const pg = start({}), [h] = pg.players, fails = pg.fails;
    h.player.update({ frames: ["<g/>"] }); fails();
    lost.gone = pg.answer().said;
  }
  { // P while it is on its way, and again; then it cannot be played, and P does nothing more to it
    const pg = start({}), plays = [pg.plays()];
    for (const ms of [100, 200]) { pg.now = ms; pg.key("p"); pg.frame(ms); plays.push(pg.plays()); }
    const still = pg.answer();
    pg.fails();
    for (const ms of [300, 400]) { pg.now = ms; pg.key("p"); pg.frame(ms); }
    lost.stopped = { plays, still, after: [pg.plays(), pg.answer().said] };
  }
  { // stopped with P, another song saved: it waits, then plays when the picture goes on. A key held down is one press
    const pg = start({}), [h] = pg.players, at = (ms, extra) => { pg.now = ms; pg.key("p", extra); pg.frame(ms); return [pg.asked(), pg.plays()]; };
    const stopped = at(100);
    h.player.update(song("bbbb"));
    const saved = [pg.asked(), pg.plays()], on = at(200), held = [300, 330, 360].map((ms, i) => at(ms, { repeat: i > 0 }) && !h.root.children.find((e) => /asobi-paused/.test(e.className)).hidden);
    lost.changed = { stopped, saved, on, held };
  }
  out.lostSong = lost;
}
// ---- a button that was clicked (detail: how often) keeps no focus, so Space does not press it again; one pressed by a key does
{
  const { controls } = page(1e12).mount();
  out.focus = [1, 2, 0].map((detail) => { let kept = true; if (controls.onclick) controls.onclick({ detail, target: { blur() { kept = false; } } }); return kept; });
}
// ---- the microphone: asked for by a click, refused once the picture on it is one with a song ---------
{
  const pg = page(1e12), h = pg.mount(), I = pg.sb.AsobiPlayer._internals, still = { frames: ["<g/>"], fps: 1, view: [0, 0, 9, 9] };
  let no, asked;
  pg.sb.AudioContext = AudioStub;
  pg.sb.navigator.mediaDevices = { getUserMedia: () => ({ then(yes, not) { asked = yes; no = not; } }) };
  h.player.update(canvasReel([{ turn: "value", from: "mic" }])); h.click(1);
  h.player.update(Object.assign({ song: { id: "aaaa", src: "/song/aaaa" } }, still)); no();
  const kept = I.sound(); h.click(1);
  out.mic = { refused: [kept.state, kept.song, I.sound().song] };
}
{ // open, then a still picture from the 1st second on, saved every 10 s
  const pg = page(1e12), h = pg.mount(), I = pg.sb.AsobiPlayer._internals, still = { frames: ["<g/>"], fps: 1, view: [0, 0, 9, 9] }, seen = [];
  let timer = null, stops = 0;
  pg.sb.AudioContext = AudioStub; AudioStub.prototype.createMediaStreamSource = function () { return new NodeStub(this); };
  pg.sb.setTimeout = (fn, ms) => { if (ms === 30000) timer = [fn, pg.now + ms]; return ms; }; pg.sb.clearTimeout = (id) => { if (id === 30000) timer = null; };
  pg.sb.navigator.mediaDevices = { getUserMedia: () => ({ then(yes) { yes({ getTracks: () => [{ stop() { stops++; } }] }); } }) };
  h.player.update(canvasReel([{ turn: "value", from: "mic" }])); h.click(1);
  for (pg.now = 1000; pg.now <= 41000; pg.now += 10000) {
    if (timer && timer[1] <= pg.now) { const [fn] = timer; timer = null; fn(); }
    seen.push([I.sound().state, stops]); h.player.update({ ...still });
  }
  h.player.update(canvasReel([{ turn: "value", from: "mic" }])); h.click(1);
  out.mic.saves = { seen, again: [I.sound().state, timer] };
}
const OSC = ["/bass", "/note", "/fader", "/kick", "/snare"];
// 0 by(:osc, "/bass"), 1 in: 0..127, 2 in: 1..0.5, 3 on_osc("/kick"), 4 and 5 two turn "osc" reacts of /kick (one
// sound), 6 a turn "osc" react of /snare (a note, 0.5 s)
const OSC_REACTS = [{ turn: "value", osc: "/bass" }, { turn: "value", osc: "/note", lo: 0, hi: 127 }, { turn: "value", osc: "/fader", lo: 1, hi: 0.5 },
                    { turn: "value", osc: "/kick", hit: true }, { turn: "osc", osc: "/kick", sound: "kick" }, { turn: "osc", osc: "/kick", sound: "kick" },
                    { turn: "osc", osc: "/snare", note: 60, length: 0.5 }];
const oscReel = (extra) => canvasReel(OSC_REACTS, { osc: OSC }, Object.assign({ moving: true }, extra));
const round = (list) => list.map((v) => Math.round(v * 1e9) / 1e9);
const osc = {};

// ---- values, in:, on_osc's fall, turn "osc" played once and its sound; bad messages --
{
  const pg = page(1e12), h = pg.mount(), I = pg.sb.AsobiPlayer._internals;
  pg.sb.AudioContext = AudioStub;
  h.player.update(oscReel());
  const drive = (ms) => (pg.frame(ms), round(pg.last().drive));
  const send = (ms, m) => { pg.now = ms; return h.player.osc(m); };
  const played = (from) => I.sound().played.filter((p) => p.at >= from).map((p) => [p.part, p.sound || p.note]);
  const rest = drive(0);
  // a number as it is (0..1); in: lo..hi (127..0 the other way); a message without one keeps it
  const at = { "/bass": 0, "/note": 1, "/fader": 2 }, values = [];
  let ms = 100;
  for (const [a, v] of [["/bass", 0.62], ["/bass", 2], ["/bass", -1], ["/bass", 0.25], ["/bass", undefined], ["/note", 63.5], ["/note", -10],
                        ["/note", 200], ["/note", 127], ["/fader", 0.75], ["/fader", 1], ["/fader", 0.5], ["/fader", 0]]) {
    send(ms += 20, v === undefined ? { a } : { a, v });
    values.push([a, v === undefined ? null : v, drive(ms += 10)[at[a]]]);
  }
  // on_osc and the turn "osc" reacts before any key or click in the player: they play, no sound yet
  send(1000, { a: "/kick" });
  const silent = { drive: drive(1250), played: played(0) };
  pg.frame(1600); pg.now = 1610; pg.key("x"); // a key in the player: its sound may start (browsers want a gesture)
  send(2000, { a: "/kick", v: 0.5 });
  const fall = [2000, 2250, 2500, 2600].map((t) => drive(t)[3]);
  const plays = [2250, 2600, 3100].map((t) => drive(t).slice(4));
  const kickSounds = played(2000);
  send(3200, { a: "/snare" });
  const snare = { drive: [3450, 3800].map((t) => drive(t)[6]), sounds: played(3200) };
  // was (sent again as a tab connects): the number only, nothing starts
  send(4000, { a: "/kick", was: 1 }); send(4000, { a: "/bass", v: 0.3, was: 1 });
  const was = { drive: drive(4100), sounds: played(4000) };
  // bad messages: dropped (an address the picture declares with a bad number: no number)
  const before = drive(4200), sounds = I.sound().played.length;
  const bad = [null, undefined, 7, "x", [], {}, { a: "/nope", v: 1 }, { a: "/Bass", v: 1 }, { a: "bass", v: 1 }, { a: "/bass ", v: 1 },
    { a: "/KICK" }, { a: "/kick/" }, { a: " /kick" }, { a: ["/bass"], v: 1 }, { a: ["/kick"] }, { a: { toString: () => "/kick" } }, { a: 1, v: 1 },
    { a: "/bass", v: "0.9" }, { a: "/bass", v: NaN }, { a: "/bass", v: Infinity }, { a: "/bass", v: -Infinity }, { a: "/bass", v: null },
    { a: "/bass", v: true }, { a: "/bass", v: [0.9] }, { a: "/bass", v: { valueOf: () => 0.9 } }, { a: "/bass", v: 1e999 }, { a: "/note", v: -1e999 },
    { v: 0.9 }, { on: "4568", a: "/x" }, { on: NaN }, { on: Infinity }, { on: [4568] },
    JSON.parse('{"a":"/bass","__proto__":{"v":0.9}}'), JSON.parse('{"__proto__":{"a":"/kick","v":0.9}}'),
    JSON.parse('{"a":"__proto__","v":0.9}'), JSON.parse('{"a":"constructor","v":0.9}'), JSON.parse('{"a":"toString"}')];
  const answers = bad.map((m) => { try { send(4210, m); return "ok"; } catch (e) { return "threw: " + e.message; } });
  osc.values = { rest, values, silent, fall, plays, kickSounds, snare, was,
                 bad: { count: bad.length, threw: answers.filter((a) => a !== "ok"), unchanged: JSON.stringify(drive(4300)) === JSON.stringify(before),
                        sounds: I.sound().played.length - sounds,
                        prototype: [({}).v, ({}).a, vm.runInContext("({}).v", pg.sb), Object.keys(Object.prototype).length] } };
  // a new Reel keeps the numbers by address; a turn "osc" react of another address stops its play
  send(5000, { a: "/kick" });
  drive(5100);
  h.player.update(oscReel());
  const kept = drive(5200);
  h.player.update(canvasReel(OSC_REACTS.map((d, i) => (i === 4 ? Object.assign({}, d, { osc: "/snare" }) : d)), { osc: OSC }, { moving: true }));
  osc.values.newReel = { kept, renamed: drive(5300) };
}

// ---- an address that goes away and comes back starts from 0, as in a window opened now; a mistake, a first
// look held back and a save that still uses it keep its number and its hit ---------------
{
  const x = (extra) => canvasReel([{ turn: "value", osc: "/x" }, { turn: "value", osc: "/x", hit: true }], { osc: ["/x"] }, Object.assign({ moving: true }, extra));
  const without = (extra) => canvasReel([{ turn: "value", osc: "/y" }], { osc: ["/y"] }, Object.assign({ moving: true }, extra));
  const run = (...saves) => {
    const pg = page(1e12), h = pg.mount(), at = (ms) => (pg.frame(ms), round(pg.last().drive));
    h.player.update(x()); pg.key("l"); pg.frame(0);
    pg.now = 100; h.player.osc({ a: "/x", v: 0.87 });
    const shown = saves.map((reel) => (h.player.update(reel), at(150)));
    return { shown, row: h.meter.children[1].textContent, next: (pg.now = 200, h.player.osc({ a: "/x", v: 0.5 }), at(200)) };
  };
  const svg = { frames: ["<g/>"], fps: 1, view: [0, 0, 10, 10] };
  osc.gone = { used: run(x()), mistake: run({ error: "broken" }, x()), held: run(without({ pending: true }), x()), first: run(x({ pending: true }), x()),
               back: run(without(), x()), svg: run(svg, x()).shown[1] };
}

// ---- P: by(:osc) moves the picture (drawn again at that moment), on_osc starts nothing ---
{
  const pg = page(1e12), h = pg.mount(), I = pg.sb.AsobiPlayer._internals;
  pg.sb.AudioContext = AudioStub;
  h.player.update(oscReel());
  pg.run(0, 500); pg.key("x");
  pg.frame(1000); pg.now = 1010; pg.key("p");
  pg.frame(1000 + 1000 / 60);
  const frozen = pg.last(), n0 = pg.draws.length, sounds = I.sound().played.length;
  pg.now = 1100; h.player.osc({ a: "/kick" }); pg.run(1110, 1500);
  const hit = { draws: pg.draws.length - n0, sounds: I.sound().played.length - sounds };
  pg.now = 1600; h.player.osc({ a: "/bass", v: 0.7 }); h.player.osc({ a: "/note", v: 31.75 }); pg.run(1610, 2000);
  const moved = { draws: pg.draws.length - n0, t: pg.last().t, drive: round(pg.last().drive) };
  pg.now = 2100; h.player.osc({ a: "/bass", v: 0.7 }); pg.run(2110, 2500);
  const same = pg.draws.length - n0;
  pg.frame(3000); pg.now = 3010; pg.key("p");
  pg.run(3000 + 1000 / 60, 3300);
  osc.pause = { frozenT: frozen.t, hit, moved, same, after: { t: Math.round(pg.last().t * 1e6) / 1e6, drive: round(pg.last().drive) },
                sounds: I.sound().played.length - sounds };
}

// ---- a stage window: its own numbers and on_osc from its own /events, the turn "osc" ---
// reacts as its lead played them (the lead's react message); alone, it plays them itself.
{
  const A = 1e12, B = A + 2500, hp = page(A), sp = page(B), lone = page(B);
  const hand1 = hp.mount(), stage = sp.mount({ controls: false, keys: false, sound: false }), alone = lone.mount({ controls: false, keys: false, sound: false });
  hand1.player.update(oscReel()); stage.player.update(oscReel()); alone.player.update(oscReel());
  const FR = 1000 / 60, OPEN = 150, sent = []; // the stage pages open on the hand's frame 150 (2.5 s)
  let f = 0, frames = 0, differ = 0, worst = 0;
  const deliver = (m) => { sent.push(m.type); stage.player.follow(structuredClone(m)); };
  // a message both windows' /events send at once, between two frames (the stage alone too)
  const both = (m) => {
    const t = (f - 0.5) * FR;
    hp.now = t; hand1.player.osc(structuredClone(m)); sp.now = t - 2500; stage.player.osc(structuredClone(m)); lone.now = t - 2500; alone.player.osc(structuredClone(m));
  };
  const step = (n) => {
    for (const end = f + n; f < end; f++) {
      if (f >= OPEN && (f - OPEN) % 120 === 0) hand1.player.lead(deliver);
      hp.frame(f * FR); if (f >= OPEN) sp.frame(f * FR - 2500), lone.frame(f * FR - 2500);
      if (f > OPEN) {
        const a = hp.last(), b = sp.last();
        const d = Math.max(Math.abs(a.t - b.t), ...a.drive.map((x, i) => Math.abs(x - b.drive[i])));
        frames++; worst = Math.max(worst, d); if (d > 1e-6) differ++;
      }
    }
  };
  step(OPEN + 30);
  both({ a: "/bass", v: 0.4 }); step(10);
  both({ a: "/kick" }); step(20);
  both({ a: "/note", v: 100 }); both({ a: "/snare" }); step(40);
  both({ a: "/kick", v: 1 }); step(10);
  both({ a: "/bass", v: 0.8, was: 1 }); both({ a: "/kick", was: 1 }); step(40);
  const same = { frames, differ, worst, types: [...new Set(sent)].sort() };
  // only the stage hears /kick (as when its /events is a moment ahead): its on_osc, none of its plays
  const t = (f - 0.5) * FR;
  sp.now = t - 2500; stage.player.osc({ a: "/kick" }); lone.now = t - 2500; alone.player.osc({ a: "/kick" });
  step(1);
  const own = { stage: round(sp.last().drive), hand: round(hp.last().drive), alone: round(lone.last().drive) };
  // the hand's window hidden: it draws nothing, but hears and answers the hello of each 2 s. The stage plays by its own ears, and goes on in what it is told
  hp.document.hidden = true; hp.doc.visibilitychange.forEach((fn) => fn()); step(10);
  const at = (ms) => { sp.frame(ms - 2500); return round(sp.last().drive).slice(4, 6); };
  const t0 = f * FR, hear = (m) => { hp.now = m; hand1.player.osc({ a: "/kick" }); sp.now = m - 2500; stage.player.osc({ a: "/kick" }); };
  hear(t0); const hidden = [at(t0 + 250)];
  hp.now = t0 + 300; hand1.player.lead(deliver); hidden.push(at(t0 + 500)); hear(t0 + 3000); hidden.push(at(t0 + 3250));
  osc.stage = { same, own, hidden, alonePlayed: lone.draws.filter((d) => d.drive[4] > 0).length };
}

// ---- the meter (L): OSC's rows under the sound's --------------------------------
{
  const rows = (h) => h.meter.children.map((r) => [r.textContent, r.children.length]);
  const pg = page(1e12), h = pg.mount();
  h.player.update(oscReel());
  pg.frame(0); pg.key("l"); pg.frame(20);
  const first = rows(h);
  pg.now = 30; h.player.osc({ on: 4568 }); h.player.osc({ a: "/bass", v: 0.625 }); h.player.osc({ a: "/kick" }); h.player.osc({ a: "/note", v: 100.004 });
  pg.frame(40);
  const lit = rows(h);
  pg.frame(200);
  const after = rows(h);
  const ja = page(1e12), j = ja.mount({ language: "ja" });
  j.player.update(oscReel()); ja.frame(0); ja.key("l"); ja.frame(20);
  const mic = page(1e12), m = mic.mount();
  m.player.update(canvasReel([{ turn: "value", from: "mic" }, { turn: "value", osc: "/x" }], { osc: ["/x"] }));
  mic.frame(0); mic.key("l"); mic.frame(20);
  const none = page(1e12), n = none.mount();
  n.player.update(canvasReel([{ turn: "click" }]));
  n.player.osc({ on: 4568 }); none.frame(0); none.key("l"); none.frame(20);
  osc.meter = { first, lit, after, ja: rows(j)[0][0], mic: rows(m), none: rows(n) };
}

// ---- no OSC here: no reel yet, an SVG Reel, a reel without OSC, after destroy ------
{
  const pg = page(1e12), h = pg.mount(), tries = [];
  const t = (m) => { try { h.player.osc(m); tries.push("ok"); } catch (e) { tries.push("threw: " + e.message); } };
  t({ on: 4568 }); t({ a: "/bass", v: 1 });
  h.player.update({ frames: ["<g/>"], fps: 1, view: [0, 0, 10, 10], background: "#000" }); pg.frame(0);
  t({ a: "/bass", v: 1 }); t(null);
  h.player.update(canvasReel([{ turn: "value", slider: "s" }], { sliders: ["s"] })); pg.frame(20);
  t({ a: "/bass", v: 1 }); t({ a: "/kick" });
  pg.frame(40);
  const drive = pg.last().drive;
  h.player.destroy(); t({ a: "/bass", v: 1 });
  osc.none = { tries, drive };
}

// ---- screen effects: glitch: on_osc("/kick"), crt: by(:osc, "/crt", in: 0..127) ------
{
  const pg = screenPage(1e12), h = pg.mount();
  h.player.update(fxReel({ glitch: { turn: "value", osc: "/kick", hit: true }, crt: { turn: "value", osc: "/crt", lo: 0, hi: 127 } }, { osc: ["/kick", "/crt"] }));
  const L = (ms) => (pg.frame(ms), pg.lastFx());
  pg.frame(0);
  const first = pg.fx.length;
  pg.now = 1000; h.player.osc({ a: "/kick" }); h.player.osc({ a: "/crt", v: 63.5 });
  const glitch = [1000, 1250, 1500].map((ms) => L(ms).L.glitch), crt = pg.lastFx().L.crt;
  const steps = [1000, 1100, 1250].map((ms) => L(ms).step);
  pg.key("p"); pg.run(1520, 1700);
  const n = pg.fx.length;
  pg.now = 1710; h.player.osc({ a: "/kick" }); pg.run(1720, 1900);
  const hitPaused = pg.fx.length - n;
  pg.now = 1910; h.player.osc({ a: "/crt", v: 127 }); pg.run(1920, 2100);
  osc.screen = { first, glitch, crt, steps, hitPaused, paused: pg.fx.slice(n).map((d) => [d.t, d.L.crt, d.L.glitch]) };
}

// ---- live.html (beside player.js): /events' "osc" messages to flat.player.osc only, on / and
// /stage alike; one not JSON, or before there is a player, dropped.
// Its module script run with stand-ins for the page (a ghost: any field, any call): its Flat,
// its EventSources, what it was given to play, its requests but /words, and a page to set (now,
// Date.now(); focus, whether the window has it). framed: it is in a frame of another page.
// Without write.js (as when it cannot be loaded): it is tried in Chrome, write-check.mjs.
function livePage(pathname, framed) {
  const html = fs.readFileSync(path.join(path.dirname(process.argv[2]), "live.html"), "utf8");
  const code = html.match(/<script type="module">([\s\S]*?)<\/script>/)[1].replace(/^\s*import .*$/gm, "").replace(/\(await import\(.*?null\)\)/, "null");
  const ghost = () => new Proxy(function () {}, {
    get: (t, k) => (k === Symbol.toPrimitive ? () => "" : k === "then" ? undefined : k in t ? t[k] : (t[k] = ghost())),
    apply: () => ghost(), construct: () => ghost()
  });
  const sources = [], played = [], posts = [], flat = { player: null, options: {} }, page = { now: 1e12, focus: true, plays: true };
  class Flat { constructor() { Object.assign(this, ghost()); this.reel = null; return Object.assign(flat, { play: (r) => (played.push(r), page.plays), side() {} }); } }
  class EventSource { constructor(url) { this.url = url; this.on = {}; sources.push(this); } addEventListener(t, f) { (this.on[t] ||= []).push(f); } }
  const document = ghost();
  document.hasFocus = () => page.focus;
  const fetch = (url, options) => { if (url !== "/words") posts.push({ url, ...options }); return page.down && url !== "/words" ? Promise.reject(new Error("down")) : new Promise(() => {}); };
  const ctx = vm.createContext({ Flat, Subtitles: function () { return ghost(); }, SideCode: function () { return ghost(); }, EventSource, fetch, document,
    location: { pathname, hash: "" }, navigator: { language: "en" }, history: ghost(), Date: { now: () => page.now },
    requestAnimationFrame() {}, setInterval() {}, addEventListener() {}, open() {}, performance, MutationObserver: function () { return ghost(); },
    BroadcastChannel: function () { return ghost(); }, JSON, Object, String, Error, self: page, top: framed ? null : page });
  vm.runInContext(code, ctx);
  return { flat, sources, played, posts, page, events: sources.find((x) => /^\/events\?w=/.test(x.url)) };
}
{
  const live = (pathname) => {
    const { flat, sources, played, events: s } = livePage(pathname), calls = [];
    const send = (data) => { try { s.on.osc.forEach((f) => f({ data })); return "ok"; } catch (e) { return "threw " + e.message; } };
    const tries = [send('{"a":"/bass","v":0.62}')]; // before a player: dropped
    flat.player = { osc: (m) => calls.push(m) };
    tries.push(send('{"on":4568}'), send('{"a":"/bass","v":0.62}'), send('{"a":"/kick"}'), send('{"a":"/bass","v":0.62,"was":1}'),
               send("not json"), send(""), send("{"), send("null"), send('{"__proto__":{"a":"/kick"}}'));
    flat.player = { osc: () => { throw new Error("no"); } };
    tries.push(send('{"a":"/kick"}'));
    return { sources: sources.map((x) => x.url), listeners: Object.keys(s.on), osc: s.on.osc.length, tries, calls: JSON.parse(JSON.stringify(calls)),
             played: played.length, protoKeys: Object.keys(calls[calls.length - 1] || {}) };
  };
  osc.live = { flat: live("/"), stage: live("/stage") };
}

out.osc = osc;

// ==== 0.5.0: what a picture sends over OSC (DESIGN.md section 18) ===================
// options.send(hit, rows, seconds, stands), each frame and as a react with "send" starts.
// 0 /click (the pointer), 1 /hover, 2 /key, 3 /pad (a toggle), 4 /beat, 5 /heard (on_osc), 6 a
// loop, 7 a send_osc (a slider, a number from OSC)
const X = { turn: "value", from: "mouse_x" }, Y = { turn: "value", from: "mouse_y" };
const SENDS = [["/click", X, Y], ["/hover"], ["/key", X], ["/pad"], ["/beat"], ["/heard"], ["/step"],
               ["/x", { turn: "value", slider: "s" }, { turn: "value", osc: "/in", lo: 0, hi: 10 }]];
const SEND_REACTS = [{ turn: "click", send: 0 }, { turn: "hover", send: 1 }, { turn: "key", key: "k", send: 2 }, { turn: "key", key: "k", send: 2 },
                     { turn: "key", key: "k" }, { turn: "key", key: "t", toggle: true, everys: [1], send: 3 }, { turn: "beat", from: "mic", send: 4 },
                     { turn: "osc", osc: "/in", send: 5 }, { turn: "osc", osc: "/in", send: 5 }, { turn: "click", toggle: true, everys: [1], send: 3 }];
const sendReel = (extra) => canvasReel(SEND_REACTS, { sliders: ["s"], toggles: ["t"], osc: ["/in"] },
                                       Object.assign({ sends: SENDS, hit: (x) => (x < 400 ? [0, 1] : x < 600 ? [9] : []) }, extra));
const sends = {};
{
  // sound: false, as on a stage: what is sent does not wait for a click, as sounds do
  const pg = page(1e12), told = [], h = pg.mount({ sound: false, send: (hit, rows, c, still) => told.push({ hit, rows, c: round([c])[0], still }) });
  const hits = () => told.splice(0).filter((m) => m.hit !== undefined).map((m) => m.rows[m.hit]);
  const state = () => { const all = told.splice(0).filter((m) => m.hit === undefined); return all[all.length - 1]; };
  pg.frame(0);
  const before = told.length; // no picture yet
  h.player.update(sendReel());
  pg.frame(20);
  const first = told.splice(0);
  pg.frame(40); pg.frame(60);
  const frames = told.splice(0).map((m) => m.c);
  // a finger: the press comes with no move before it (the view is 600 px wide, 100 px in)
  pg.now = 70; h.click(250);
  const click = hits();
  pg.frame(80); pg.frame(100); // the pointer is over react 1 since
  const hover = hits();
  pg.now = 110; pg.key("k"); pg.key("k", { repeat: true });
  const key = hits();
  pg.now = 120; pg.key("t");
  const on = hits();
  pg.frame(1000); hits(); pg.key("t");
  const off = hits();
  h.click(500); const pad = [hits()]; h.click(500); pad.push(hits());
  pg.sb.AsobiPlayer._internals.feed("mic", { volume: 0.5, beat: true }); pg.frame(1100); pg.frame(1120);
  const beat = hits();
  pg.now = 1130; h.player.osc({ a: "/in", v: 5 });
  const heard = hits();
  h.knob(0, 0.25); pg.frame(1140);
  const changed = state();
  // P: the clock stands, keys and OSC start nothing, a slider still moves
  pg.now = 1150; pg.key("p"); pg.key("k"); h.player.osc({ a: "/in", v: 10 }); h.knob(0, 1); pg.frame(1160); pg.frame(1300);
  const pausedHits = told.filter((m) => m.hit !== undefined).length, paused = state();
  pg.now = 1310; pg.key("p"); pg.frame(1320);
  const again = state();
  // a picture that sends nothing, an SVG reel, destroyed: not a word
  const quiet = [];
  h.player.update(canvasReel([{ turn: "key", key: "k" }])); pg.frame(1340); pg.key("k"); quiet.push(told.splice(0).length);
  h.player.update(sendReel()); pg.frame(1360); quiet.push(told.splice(0).length > 0);
  h.player.update({ frames: ["<g/>"], fps: 1, view: [0, 0, 10, 10], background: "#000" }); pg.frame(1380); quiet.push(told.splice(0).length);
  sends.player = { before, first: first.length, state: first[0], frames, click, hover, key, on, off, pad, beat, heard, changed, pausedHits, paused, again, quiet };
}
// ---- a key's own value sent with it: as the key has set it, in whatever order the parts are ----
{
  const hit = { turn: "key", key: "a", send: 0 }, by = { turn: "value", key: "a" }, pad = { turn: "key", key: "a", toggle: true, everys: [1], send: 1 };
  const go = (...reacts) => {
    const pg = page(1e12), told = [], h = pg.mount({ send: (i, rows) => i !== undefined && told.push(rows[i]) });
    h.player.update(canvasReel(reacts, { toggles: ["a"] }, { sends: [["/hit", by], ["/pad", by, Object.assign({ toggle: true }, by)]] }));
    const press = (ms, extra, key = "a") => { pg.frame(ms - 5); pg.now = ms; pg.key(key, extra); return round(pg.last().drive) && told.splice(0).map(round); };
    const twice = [press(100), press(350)], drive = (pg.frame(350), round(pg.last().drive));
    return { twice, drive, held: press(360, { repeat: true }), paused: (press(370, {}, "p"), press(380)) };
  };
  sends.order = { alone: go(hit), after: go(hit, by), before: go(by, hit), all: go(pad, hit, by, hit, pad) };
}
// ---- no options.send (the playground, a saved .html): the picture plays, nothing else ----
{
  const pg = page(1e12), h = pg.mount();
  h.player.update(sendReel()); pg.frame(0); h.click(250); pg.key("k"); pg.frame(20); pg.frame(40);
  sends.nowhere = round(pg.last().drive);
}
// ---- a stage by its lead: what the lead's picture did, never the stage's own ----------
{
  const pg = page(1e12), told = [], st = pg.mount({ controls: false, keys: false, sound: false, send: (hit) => told.push(hit) });
  st.player.update(sendReel()); pg.frame(1000);
  st.player.follow({ type: "clock", id: "a", origin: 1e12, paused: null, hidden: false });
  st.player.follow({ type: "react", id: "a", n: SEND_REACTS.length, plays: [[2, 1, null, false]], hovers: [[1, 1]], switches: {}, presses: {} });
  pg.key("k"); st.click(250); pg.frame(1020); pg.frame(1040);
  sends.follows = { hits: told.filter((x) => x !== undefined).length, told: told.length > 0 };
}
// ---- the meter (L) ------------------------------------------------------------
{
  const texts = (h) => h.meter.children.map((r) => r.textContent);
  const rows = (reel, options, to) => {
    const pg = page(1e12), h = pg.mount(options);
    h.player.update(reel); pg.frame(0); pg.key("l"); pg.frame(20);
    const first = texts(h);
    pg.now = 30; h.player.osc({ to: "127.0.0.1:4560" }); pg.frame(40);
    return to ? texts(h) : first;
  };
  const out = [["/a"], ["/b", X], ["/a", Y]];
  sends.meter = { before: rows(canvasReel([], {}, { sends: out })), after: rows(canvasReel([], {}, { sends: out }), {}, true),
                  ja: rows(canvasReel([], {}, { sends: out }), { language: "ja" }), none: rows(canvasReel([]), {}, true),
                  both: rows(canvasReel([{ turn: "value", from: "mic" }, { turn: "value", osc: "/in" }], { osc: ["/in"] }, { sends: out }), {}, true) };
}
// ---- live.html: what its player says, to POST /send -----------------------------------
{
  const run = (pathname) => {
    const { flat, posts, page, events, played } = livePage(pathname), say = flat.options.send, t0 = page.now;
    const said = () => posts.splice(0).map((p) => ({ at: page.now - t0, ...JSON.parse(p.body) }));
    say(undefined, [[0], [1, 0.5]], 1, false); // before a reel has come: none to name
    const requests = posts.map(({ body, ...rest }) => rest), first = said();
    events.onmessage({ data: '{"asobi":"canvas"}', lastEventId: "3" });
    page.now += 16; say(undefined, [[0], [1, 0.5]], 1.016, false); // too soon
    const soon = said();
    page.now += 17; say(undefined, [[0], [1, 0.5]], 1.033, false);
    const reel = said();
    // 60 frames a second, the value moving for a second; then the last one, then still
    const moving = [];
    for (let i = 1; i <= 60; i++) { page.now += i % 3 ? 17 : 16; say(undefined, [[0], [1, i / 60]], 2, false); moving.push(...said()); }
    for (let i = 0; i < 180; i++) { page.now += i % 3 ? 17 : 16; say(undefined, [[0], [1, 1]], 3, false); moving.push(...said()); }
    // a reaction at once, however soon; the state as often as before
    say(0, [[0, 0.1], [1, 1]], 4, false); say(0, [[0, 0.2], [1, 1]], 4, false);
    const hits = said();
    page.now += 40; page.focus = false; say(undefined, [[0], [1, 1]], 5, false); // another window is in use
    page.now += 40; say(undefined, [[0], [1, 1]], 5, true); // P
    const told = said();
    page.now -= 3600e3; say(undefined, [[0], [1, 1]], 5, true); // the computer's clock is put back
    const back = said().length;
    page.plays = false; events.onmessage({ data: '{"asobi":"canvas"}', lastEventId: "4" }); // the player kept its picture
    page.now += 1000; say(undefined, [[0], [1, 1]], 6, true);
    page.down = true; page.now += 1000; say(undefined, [[0], [1, 1]], 7, true); // no answer: quiet
    const kept = said().map((m) => m.reel);
    return { w: events.url.slice("/events?w=".length), requests, first, soon, reel, moving: moving.map((m) => [m.at, m.sends[1][1]]), hits, told, back, kept, played: played.length };
  };
  sends.live = run("/"); sends.stage = run("/stage");
  sends.framed = ["/", "/stage"].map((pathname) => {
    const { flat, sources, played, events } = livePage(pathname, true);
    events.onmessage({ data: '{"asobi":"canvas"}', lastEventId: "3" });
    return { events: sources.map((x) => x.url), tells: !!flat.options.send, played: played.length };
  });
}

// ==== 0.6.0: a beat from outside (DESIGN.md section 19) =============================
// out.beat: the line of beats by made-up hits (their truth is known), then players on pretend pages.
const beatOut = {};
// ---- the line alone: how far it is from the truth at worst (ms), how often it goes back, and
// jumps, 120 looks a second for 40 s. beats(b): when beat b is, in ms.
{
  const seeded = (seed) => () => (seed = (seed * 16807) % 2147483647) / 2147483647;
  const at = (L, t) => { const b = (t - L[1]) * L[2]; return L[0] + b + L[3] * Math.min(b, 1); };
  const run = (beats, { jitter = 6, lost = 0, per = 1, number, skip = 5000, stop = Infinity } = {}) => {
    const random = seeded(7), hits = [], H = [];
    for (let k = 0, t; (t = beats(k / per)) < 40000; k++) if (random() >= lost && t < stop) hits.push([t + random() * jitter, number ? number(k) : NaN]);
    let L = [0, 0, 120 / 6e4, 0], i = 0, worst = 0, back = 0, jumps = 0, last = 0;
    const truth = (t) => { let lo = 0, hi = 1e4; while (hi - lo > 1e-7) { const m = (lo + hi) / 2; if (beats(m) < t) lo = m; else hi = m; } return lo; };
    for (let t = 0; t < 40000; t += 1000 / 120) {
      for (; i < hits.length && hits[i][0] <= t; i++) L = P.lineHit(L, H, hits[i][0], hits[i][1], per, t);
      const b = at(L, t);
      if (t > skip) {
        if (b < last - 1e-9) back++;
        if (b - last > 0.1) jumps++;
        const real = truth(t - jitter / 2), off = b - real;
        worst = Math.max(worst, Math.abs(off - Math.round(off)) * (beats(real + 1) - beats(real)));
      }
      last = b;
    }
    return { worst, back, jumps, bpm: L[2] * 6e4, beat: last };
  };
  const steady = (bpm) => (b) => b * 6e4 / bpm;
  // 120 to 140 in 10 s from the 10th: when beat b is
  const ramp = (b) => (b <= 20 ? b * 500 : b >= 20 + 65 / 3 ? 20000 + (b - 20 - 65 / 3) * 3000 / 7 : 10000 + (Math.sqrt(120 ** 2 + 4 * 60 * (b - 20)) - 120) * 500);
  const sudden = (b) => (b < 40 ? b * 500 : 20000 + (b - 40) * 400); // 120, then 150
  beatOut.line = {
    exact: run(steady(128), { jitter: 0 }), steady: run(steady(128)), loose: run(steady(128), { jitter: 24 }), tapped: run(steady(128), { jitter: 50 }),
    lost: run(steady(128), { lost: 0.05 }), counted: run(steady(128), { lost: 0.05, number: (k) => k }), bar: run(steady(128), { lost: 0.05, number: (k) => k % 4 }),
    same: run(steady(128), { number: () => 1 }), slow: run(steady(60)), fast: run(steady(200)), ramp: run(ramp), sudden: run(sudden),
    stops: run(steady(128), { stop: 20000 }), beyond: run(steady(1000)), clock: run(steady(128), { per: 24 }), clockRamp: run(ramp, { per: 24 }), clockSudden: run(sudden, { per: 24 })
  };
}
// ---- the line when the music turns: 17 hits at one tempo, a gap (ms), 24 at another; tick: numbered, from 0 again
// after a gap. back: how far it went back after the turn (beats), off: how far from the beat (of the bar, by a tick) in the end
{
  const at = (L, t) => { const b = (t - L[1]) * L[2]; return L[0] + b + L[3] * Math.min(b, 1); };
  const turn = (first, then, { tick, gap = 0, start = 120, every = 1e9 } = {}) => {
    const hits = [], H = [];
    let t = 1000, turned = 0, L = [0, 0, start / 6e4, 0], i = 0, back = 0, last = 0;
    for (let k = 0; k < 41; k++) {
      if (k === 17) { turned = t; t += gap; }
      const n = gap && k > 16 ? k - 17 : k;
      hits.push([t, tick ? n % every : NaN, n]);
      t += 6e4 / (k < 16 ? first : then);
    }
    for (let now = 0; now < t; now += 4) {
      for (; i < hits.length && hits[i][0] <= now; i++) L = P.lineHit(L, H, hits[i][0], hits[i][1], 1, now);
      const b = at(L, now);
      if (now > hits[0][0] + 50 && (now < turned || !gap)) back = Math.max(back, last - b);
      last = b;
    }
    const h = hits[40], one = tick ? 4 : 1, off = last - h[2] - (now => (now - h[0]) * then / 6e4)(Math.floor((t - 1e-9) / 4) * 4);
    return { back, bpm: L[2] * 6e4, off: Math.abs(off - Math.round(off / one) * one) };
  };
  beatOut.turns = {
    half: turn(140, 70), half75: turn(140, 75), taps: turn(174, 87), halfTick: turn(140, 70, { tick: 1 }), slower: turn(140, 100), slowerTick: turn(140, 100, { tick: 1 }),
    twice: turn(60, 120), twiceTick: turn(60, 120, { tick: 1 }), slowStart: turn(60, 60), slowest: turn(20, 20, { start: 20 }), bar: turn(140, 100, { tick: 1, every: 8 }),
    again: [500, 1000, 1500, 2000, 2400, 4000].map((gap) => turn(128, 128, { tick: 1, gap }))
  };
  // Bars by their numbers, a hit each: [ms since the last one, number]. The beat at each hit, once the picture has come to it (just before the next)
  const bars = (list) => {
    const H = [], beats = [];
    let t = 0, L = [0, 0, 120 / 6e4, 0];
    list.forEach(([ms, n], i) => { t += ms; L = P.lineHit(L, H, t, n, 1, t); const next = (list[i + 1] || [ms])[0]; beats.push(at(L, t + next) - next * L[2]); });
    return { beats: beats.map((b) => Math.round(b * 1e3) / 1e3), bpm: L[2] * 6e4 };
  };
  const count = (ms, ...numbers) => numbers.map((n) => [ms, n]), four = [0, 1, 2, 3];
  beatOut.bars = {
    half: bars([...count(500, ...four, ...four), ...count(1000, ...four, ...four, 0)]), first: bars([...count(500, ...four), ...count(1000, ...four, ...four, 0)]),
    lost: bars([...count(500, ...four, 0, 1, 2), [1000, 0], ...count(500, 1, 2, 3, 0, 1, 2), [1000, 0], ...count(500, 1, 2, 3)]),
    again: bars(count(500, ...four, 0, 1, ...four, ...four, ...four)), seven: bars(count(500, ...four, 0, 1, 2, ...four, 0, 1, 2, ...four)), three: bars(count(500, ...four, ...four, 0, 1, 2, 0, 1, 2, 0, 1, 2))
  };
  beatOut.seeks = { second: [2, 3, 4].map((n) => bars(count(500, 0, 32, 33, 34).slice(0, n))), third: bars(count(500, 0, 1, 32, 33)), fast: bars(count(1000, 0, 4, 8)) };
}
// ---- a player, its hits arriving late (by their time, "t"), the page's Date going its own way by +ahead+ ms --
const beatPage = (timeOrigin = 1e12, ahead = 0) => {
  const pg = page(timeOrigin);
  pg.sb.Date = { now: () => Math.floor(timeOrigin + pg.now + ahead) };
  // runs to +to+ ms, 60 frames a second; hits: [when it came, message or key], each before the frame after it
  pg.play = (h, to, hits = [], each) => {
    for (let t = pg.now; t <= to + 1e-9; t += 1000 / 60) {
      for (; hits[0] && hits[0][0] <= t; hits.shift()) { pg.now = hits[0][0]; const m = hits[0][1]; if (typeof m === "string") pg.key(m); else h.player.osc(m); }
      pg.frame(t);
      if (each) each(t);
    }
  };
  return pg;
};
// messages to /beat, one a beat at +bpm+ from +from+ to +to+, each +late+ ms on its way
const hitsAt = (bpm, from, to, { late = 0, number, origin = 1e12, timed = true, first = 0 } = {}) => {
  const list = [];
  for (let k = 0, t; (t = from + k * 6e4 / bpm) < to; k++) list.push([t + late, Object.assign({ a: "/beat" }, number && { v: number(first + k) }, timed && { t: (origin + t) / 1000 })]);
  return list;
};
const beatReel = (reacts = [], extra, tempo) => canvasReel(reacts, { osc: ["/beat"] }, Object.assign({ moving: true, tempo: tempo || { bpm: 120, osc: "/beat" } }, extra));
{
  const b = (h) => h.player.state().beat, frac = (x) => x - Math.round(x);
  // from the hits on, the beat is theirs, whichever way the message's time was lost
  const follow = (options, ahead) => {
    const pg = beatPage(1e12, ahead), h = pg.mount();
    h.player.update(beatReel());
    pg.play(h, 1000);
    const before = h.player.state();
    let worst = 0;
    pg.play(h, 9000, hitsAt(150, 1000, 9000, options), (t) => { if (t > 4000) worst = Math.max(worst, Math.abs(frac(b(h) - (t - 1000) / 400)) * 400); });
    return { before: [before.bpm, before.beat, before.from], worst, bpm: h.player.state().bpm, beat: b(h), t: pg.last().t, w: pg.last().beat.t };
  };
  beatOut.follow = { timed: follow({ late: 40 }), untimed: follow({ late: 0, timed: false }), late: follow({ late: 40, timed: false }), // (no time: as it came)
                     ahead: follow({ late: 0 }, -5000), far: follow({ late: 0 }, 5000), numbered: follow({ number: (k) => k + 100 }) };

  // nothing from outside: the beat's clock is the page's
  {
    const pg = beatPage(), h = pg.mount();
    h.player.update(beatReel()); pg.play(h, 1000);
    h.player.osc({ a: "/beat", v: 7, was: 1 }); h.player.osc({ a: "/other", v: 1 }); // sent again for a new tab, another's: no hit
    pg.play(h, 2000);
    const alone = [pg.last().t, pg.last().beat.t, h.player.state().bpm];
    h.player.update(beatReel([], { tempo: undefined }));
    pg.play(h, 2100);
    beatOut.alone = { alone, none: h.player.state(), same: pg.last().t === pg.last().beat.t };
  }
  // it stops: on at the last speed. It comes back at 0 after a while: there; back at 0 in a bar: the next beat
  {
    const pg = beatPage(), h = pg.mount();
    h.player.update(beatReel());
    pg.play(h, 4000, hitsAt(150, 0, 4000, { number: (k) => k % 4 }));
    const bar = b(h);
    pg.play(h, 8000);
    const on = b(h), bpm = h.player.state().bpm;
    pg.play(h, 9000, hitsAt(150, 8000, 9000, { number: (k) => k }));
    beatOut.stops = { bar, on, bpm, again: b(h) };
  }
  // P: the picture's beat stands, the outside goes on; then the picture is where the outside is. Hits while it stands count
  {
    const pg = beatPage(), h = pg.mount(), hits = hitsAt(150, 0, 12000);
    h.player.update(beatReel());
    pg.play(h, 4000, hits);
    pg.key("p");
    const at = [b(h), pg.last().beat.t];
    pg.play(h, 7100, hits);
    const stood = [b(h), pg.last().beat.t];
    pg.key("p"); pg.frame(pg.now + 1);
    const on = b(h), real = pg.now / 400;
    pg.play(h, 11000, hits);
    beatOut.pause = { at, stood, on, real, later: b(h), laterReal: pg.now / 400, t: pg.last().t };
    // a picture that follows nothing goes on from where it stood, as before
    const q = beatPage(), k = q.mount();
    k.player.update(beatReel([], { tempo: { bpm: 120 } }));
    q.play(k, 1000); q.key("p"); q.play(k, 2000); q.key("p"); q.play(k, 3000);
    beatOut.pause.alone = [q.last().t, q.last().beat.t];
  }
  // a save: the same signal keeps the line, another one starts at the picture's own tempo
  {
    const pg = beatPage(), h = pg.mount(), hits = hitsAt(150, 0, 20000);
    h.player.update(beatReel()); pg.play(h, 4000, hits);
    const before = b(h);
    h.player.update(beatReel([{ turn: "click" }], {}, { bpm: 90, osc: "/beat" }));
    const kept = [b(h), h.player.state().bpm];
    pg.frame(pg.now + 1);
    const w = pg.last().beat.t; // in seconds of the new tempo
    h.player.update(beatReel([], {}, { bpm: 90, key: "t" }));
    const other = [h.player.state().bpm, h.player.state().from, b(h), pg.now / 1000 * 1.5];
    beatOut.save = { before, kept, w, other };
  }
  // tapped: the first tap is the nearest beat, the second on make the speed; a key held down is one tap; while it stands too
  {
    const pg = beatPage(), h = pg.mount();
    h.player.update(beatReel([], { values: {} }, { bpm: 120, key: "t" }));
    pg.play(h, 1100); // beat 2.2
    pg.key("t"); pg.key("t", { repeat: true });
    const one = [b(h), h.player.state().bpm];
    pg.play(h, 3500, [[1500, "T"], [1900, "t"], [2300, "t"], [2700, "x"]]);
    const tapped = [b(h), h.player.state().bpm];
    pg.key("p");
    pg.play(h, 4100, [[3500, "t"], [4000, "t"]]);
    pg.key("p");
    beatOut.tap = { one, tapped, stood: [b(h), h.player.state().bpm], takes: ["t", "T", "x"].map((k) => h.player.takes(k)) };
    const none = beatPage(), k = none.mount(); // a key event without a key (a browser filling in a form)
    k.player.update(beatReel()); none.play(k, 1000);
    none.key(undefined);
    beatOut.tap.nameless = k.player.state().bpm;
  }
  // reactions: each loop by its own clock (twice as fast here), over when both are
  {
    const pg = beatPage(), h = pg.mount(), hits = hitsAt(240, 0, 60000);
    // 0 a click: 1 s of seconds, 1 s (2 beats) of beats; 1 a click: beats alone; 2 a key's switch: 1 s and 2 s of beats; 3 a hover; 4 a value
    h.player.update(beatReel([{ turn: "click", length: 1, beats: 1 }, { turn: "click", length: 0, beats: 3 }, { turn: "key", key: "1", toggle: true, length: 1, everys: [1, -2] },
                              { turn: "hover", length: 0, beats: 1 }, { turn: "value", slider: "s" }],
                             { values: { osc: ["/beat"], toggles: ["1"], sliders: ["s"] }, hit: (x) => (x < 400 ? [0, 1] : [3]) }));
    const now = (ms) => { pg.play(h, ms, hits); const d = pg.last(); return [round(d.drive), round(d.beat.drive), d.halt.map(String), d.beat.halt.map((x) => (isFinite(x) ? Math.round(x * 1e6) / 1e6 : String(x)))]; };
    now(4000);
    h.click(10); h.root.fire("pointermove", { clientX: 600, clientY: 10 });
    const click = [now(4500), now(4900), now(5100), now(5400), now(5600)];
    pg.key("1");
    const on = now(6300);
    pg.key("1"); // 0.7 s of seconds, 1.4 s of beats in: they end at 1 and at 2
    const off = [now(6500), now(6800)];
    beatOut.reacts = { click, on, off, start: click[0][0][0] };
    // on again while it ends: from the end of its round
    pg.key("1"); now(7300); pg.key("1"); now(7400); pg.key("1");
    const again = [now(7550), now(7700), now(8000)];
    beatOut.reacts.again = again.map((d) => [d[0][2], d[1][2], d[2][2]]);
    // the same with a loop in beats alone, 1 s of them: off 0.8 s in and on again, it ends its second round 1 s in; no frame until 50 ms later
    const q = beatPage(), k = q.mount(), drive = (ms) => (q.frame(ms), round(q.last().beat.drive)[0]);
    k.player.update(beatReel([{ turn: "key", key: "1", toggle: true, length: 0, everys: [-1] }], { values: { osc: ["/beat"], toggles: ["1"] } }));
    q.play(k, 4000, hitsAt(240, 0, 4001)); q.key("1"); q.now = 4400; q.key("1"); q.now = 4450; q.key("1");
    beatOut.reacts.beats = [drive(4480), drive(4550), drive(4650)];
  }
  // the meter's row, and what state() tells of the keys
  {
    const pg = beatPage(), h = pg.mount(), text = () => h.meter.children.map((r) => r.textContent);
    h.player.update(beatReel([{ turn: "value", osc: "/beat" }, { turn: "key", key: "1", toggle: true, everys: [1] }, { turn: "value", key: "1" }, { turn: "key", key: "k" }, { turn: "click" }],
                             { values: { osc: ["/beat"], toggles: ["1"] } }, { bpm: 120, osc: "/beat" }));
    pg.frame(0); pg.key("l"); pg.frame(20);
    const first = text();
    pg.key("1"); pg.frame(300);
    const dark = text();
    pg.play(h, 4000, hitsAt(150, 1000, 4000));
    const row = text()[0], keys = h.player.state().keys;
    const rows = (tempo, values) => { const q = beatPage(), k = q.mount(); k.player.update(beatReel([], { values: values || {} }, tempo)); q.frame(0); q.key("l"); q.frame(20); return k.meter.children.map((r) => r.textContent); };
    beatOut.meter = { first, dark, row, keys, tap: rows({ bpm: 128, key: "t" }), plain: rows({ bpm: 128 }), clock: rows({ bpm: 128, midi: "clock" }) };
    const q = beatPage(), k = q.mount();
    const nothing = k.player.state();
    k.player.update(beatReel([], { values: {} }, { bpm: 100, key: "t" }));
    beatOut.states = { nothing, tap: k.player.state() };
  }
  // what is sent goes with the beat's clock and its speed
  {
    const pg = beatPage(), told = [], h = pg.mount({ send: (hit, rows, c, still, beat) => told.push(beat && Array.from(beat)) });
    h.player.update(beatReel([], { sends: [["/a"]] })); pg.play(h, 1000);
    const before = told.pop();
    pg.play(h, 9000, hitsAt(150, 0, 9000));
    beatOut.sends = { before, now: told.pop(), w: pg.last().beat.t };
    // a hit half a beat beside the picture, then a tempo that drops: every frame, [when, the beat's clock, its speed]
    const all = (hits) => {
      const q = beatPage(), list = [], k = q.mount({ send: (hit, rows, c, still, beat) => beat && list.push([q.now, ...beat]) });
      k.player.update(beatReel([], { sends: [["/a"]] })); q.play(k, hits[hits.length - 1][0] + 500, hits);
      return list;
    };
    // (the second: half the tempo from the end of the first bar on, so that the picture waits a whole beat for the head of the third)
    const four = (k) => k % 4;
    beatOut.sends.all = [all([...hitsAt(120, 1250, 5000), ...hitsAt(90, 5000, 9000)]), all([...hitsAt(120, 1000, 3000, { number: four }), ...hitsAt(60, 3500, 14000, { number: four })])];
  }
}
// ---- two windows: the stage draws what the hand draws, also after the hand has gone --------------
{
  const A = 1e12, B = A + 2500, hp = beatPage(A), sp = beatPage(B), hand0 = hp.mount(), stage = sp.mount({ controls: false, keys: false, sound: false });
  const reacts = [{ turn: "key", key: "1", toggle: true, length: 1, everys: [1, -2] }, { turn: "key", key: "k", length: 1, beats: 3 }, { turn: "hover", length: 0, beats: 1 },
                  { turn: "value", key: "1", toggle: true }];
  const reel = () => beatReel(reacts, { values: { osc: ["/beat"], toggles: ["1"] }, hit: () => [2] });
  hand0.player.update(reel()); hp.play(hand0, 2500); stage.player.update(reel());
  let open = true, id = null;
  const lead = () => hand0.player.lead((m) => { id = m.id; if (open) { sp.now = hp.now + A - B; stage.player.follow(structuredClone(m)); } }); // (a hello: 5 s of telling)
  lead();
  // both hear every hit: the hand 1 ms after it was sent, the stage up to 30 ms (it goes by the time in it)
  const hear = hitsAt(150, 5000, 40000, { origin: A }), tempo2 = hitsAt(100, 14600, 40000, { origin: A });
  const hits = hear.filter((x) => x[0] < 14600).concat(tempo2);
  let i = 0, worst = 0, frames = 0;
  const go = (to, both = true) => {
    for (let t = hp.now; t <= to + 1e-9; t += 1000 / 60) {
      for (; i < hits.length && hits[i][0] <= t; i++) {
        hp.now = hits[i][0] + 1; if (both) hand0.player.osc(hits[i][1]);
        sp.now = hits[i][0] + 1 + (i % 4) * 10 + A - B; stage.player.osc(hits[i][1]);
      }
      if (both) hp.frame(t);
      sp.frame(t + A - B);
      if (!both || t < 5100) continue;
      frames++;
      const [a, b] = [hp.last(), sp.last()].map((d) => [d.t, d.beat.t, ...d.drive, ...d.beat.drive, ...d.halt, ...d.beat.halt].map((x) => (isFinite(x) ? x : 1e9)));
      a.forEach((x, k) => { worst = Math.max(worst, Math.abs(x - b[k])); });
    }
  };
  go(5000); lead();
  hand0.root.fire("pointermove", { clientX: 600, clientY: 10 });
  go(8000); lead();
  hp.key("1"); go(8700); hp.key("k"); go(9900); hp.key("1"); go(12000);
  lead(); hp.key("p"); go(13500); hp.key("p"); go(14500); lead(); go(18000); lead(); go(20000);
  const together = { frames, worst };
  // the hand closes: the stage goes on by its own hits (it has counted them), the beat where it was
  const last = hand0.player.state().beat;
  open = false; sp.now = hp.now + A - B;
  stage.player.follow({ type: "bye", id });
  go(20000 + 1000 / 60, false);
  const gone = stage.player.state().beat;
  go(26000, false);
  const s = stage.player.state(), off = s.beat - (sp.now + B - A - 14600) / 600; // from the last tempo's beats: whole
  beatOut.windows = { together, last, gone, later: { bpm: s.bpm, off: off - Math.round(off) } };

  // messages that are not like that
  const q = beatPage(A), st = q.mount({ controls: false, keys: false, sound: false });
  st.player.update(reel()); q.frame(0);
  const clock = { type: "clock", id: "a", origin: A, paused: null, hidden: false }, react = { type: "react", id: "a", n: reacts.length, plays: [], hovers: [], switches: {}, presses: {} };
  const good = [st.player.follow(Object.assign({}, clock, { beat: [8, 0, 1 / 400, 0, 0] })), st.player.follow(Object.assign({}, react, { marks: { 1: 2 } })),
                st.player.follow(react), st.player.follow(Object.assign({}, clock, { beat: [8, 0, 1 / 400, 0, 0] }))]; // (marks may be missing: an older window)
  q.frame(400);
  const at = st.player.state();
  const bad = [[1, 2, 3], [1, 2, 3, 4], [1, 2, 3, 4, 5, 6], [1, 2, 0, 0, 0], [1, 2, -1, 0, 0], [NaN, 0, 1, 0, 0], [0, Infinity, 1, 0, 0], ["1", 0, 1, 0, 0], [0, 0, 1, null, 0], "beat", 7, { 0: 1 }, [[], 0, 1, 0, 0], true]
    .map((beat) => { try { return st.player.follow(Object.assign({}, clock, { beat })); } catch (e) { return "threw"; } })
    .concat([{ marks: { 1: "2" } }, { marks: { 1: NaN } }, { marks: ["x"] }, { marks: "xy" }].map((m) => { try { return st.player.follow(Object.assign({}, react, m)); } catch (e) { return "threw"; } }));
  beatOut.messages = { good, bad, at: [at.bpm, at.beat], unchanged: JSON.stringify(st.player.state()) === JSON.stringify(at) };
}
out.beat = beatOut;

// ---- saves: which reacts of the next Reel go on ------------------------------
if (process.argv[4]) {
  out.kept = {};
  const { reels: all, web } = { reels: JSON.parse(fs.readFileSync(process.argv[4], "utf8")), web: path.dirname(process.argv[2]) };
  for (const name in all) {
    const pg = page(1e12), real = { console, Path2D: class {}, document: pg.document };
    real.window = real; vm.createContext(real);
    for (const file of ["check.js", "paint.js"]) vm.runInContext(fs.readFileSync(path.join(web, file), "utf8"), real);
    pg.sb.AsobiCheck = real.AsobiCheck;
    let hits = [];
    pg.sb.AsobiPaint = { prepare(reel) {
      const p = real.AsobiPaint.prepare(reel); // its reacts; what it draws is not looked at here
      return { moving: p.moving, reacts: p.reacts, hit: () => hits, draw(ctx, w, h, o) { pg.draws.push({ drive: Array.from(o.drive || []) }); } };
    } };
    const h = pg.mount(), [first, ...next] = all[name].reels;
    h.player.update(first); pg.frame(0);
    for (const i of all[name].on) { hits = [i]; pg.now = 100; h.click(10); }
    hits = [];
    pg.frame(600);
    out.kept[name] = [pg.last().drive, ...next.map((reel, i) => { h.player.update(reel); pg.frame(700 + 100 * i); return pg.last().drive; })]
      .map((drive) => drive.map((x) => Math.round(x * 1e6) / 1e6));
  }
}

out.sends = sends;

// ==== MIDI (DESIGN.md section 19) with a stand-in for navigator.requestMIDIAccess =================
// +state+: what the browser knows of the permission ("granted", "prompt", "denied"; null: it cannot say);
// +answer+: what comes of asking; +ports+: the names of what is plugged in; without +has+, no such function.
const midiPage = ({ state = "granted", answer = "granted", ports = ["Knobs"], has = true, origin } = {}) => {
  const pg = beatPage(origin), nav = pg.sb.navigator, midi = pg.midi = { asked: [], ports: new Map(), statuses: [] };
  const plug = (name, id = name) => midi.ports.set(id, { id, name, state: "connected", onmidimessage: null });
  ports.forEach((name) => plug(name));
  midi.access = { inputs: midi.ports, onstatechange: null };
  midi.plug = (name) => { plug(name); midi.access.onstatechange({}); };
  midi.unplug = (name) => { midi.ports.get(name).state = "disconnected"; midi.access.onstatechange({}); };
  midi.back = (name) => { midi.ports.get(name).state = "connected"; midi.access.onstatechange({}); };
  midi.allow = (to) => { state = to; midi.statuses.forEach((s) => { s.state = to; if (s.onchange) s.onchange(); }); };
  nav.permissions = { query: async (what) => { if (state === null) throw new TypeError(what.name); const s = { state, onchange: null }; midi.statuses.push(s); return s; } };
  if (has) nav.requestMIDIAccess = async (options) => { midi.asked.push(options === undefined ? null : options); if (answer !== "granted") throw new Error("NotAllowedError"); return midi.access; };
  // a message from a port at ms, shown on the page at once (late: how long it was on its way)
  pg.send = (data, { ms = pg.now, late = 0, port = [...midi.ports.keys()][0], stamp } = {}) => {
    pg.now = ms;
    const to = midi.ports.get(port).onmidimessage;
    if (to) to({ data: Array.isArray(data) ? Uint8Array.from(data) : data, timeStamp: stamp === undefined ? ms - late : stamp });
  };
  return pg;
};
const settle = async () => { for (let i = 0; i < 12; i++) await null; };
const midiReel = (reacts, extra) => {
  const names = [...new Set(reacts.map((r) => r.midi).filter(Boolean))], toggles = [...new Set(reacts.filter((r) => r.toggle).map((r) => r.midi || r.key))];
  return canvasReel(reacts, Object.assign({}, names.length && { midi: names }, toggles.length && { toggles }), Object.assign({ moving: true }, extra));
};
const hintOf = (h) => h.root.children.find((c) => c.classList.contains("asobi-listen")).textContent;
const midiChecks = async () => {
  const midi = {};
  const start = async (reacts, options, mount, extra) => {
    const pg = midiPage(options), h = pg.mount(mount);
    pg.sb.AudioContext = AudioStub;
    h.player.update(midiReel(reacts, extra)); await settle(); pg.frame(0);
    const drive = (ms) => (pg.frame(ms), round(pg.last().drive));
    return { pg, h, drive };
  };
  const V = (name, extra) => Object.assign({ turn: "value", midi: name }, extra), M = (name, extra) => Object.assign({ turn: "midi", midi: name }, extra);

  // ---- values: knobs, keys, the pitch; on one channel and on any -------------
  {
    const names = ["cc:21", "cc:21@2", "note:36", "note:36@2", "pitch", "pitch@2"], { pg, drive } = await start(names.map((n) => V(n)));
    const steps = { rest: drive(10) }, go = (name, ...data) => { data.forEach((d) => pg.send(d)); steps[name] = drive(pg.now + 10); };
    go("cc", [0xb0, 21, 127]); go("cc2", [0xb1, 21, 0]); go("ccOther", [0xb0, 22, 127]); go("half", [0xb1, 21, 64]);
    go("on", [0x90, 36, 127]); go("on2", [0x91, 36, 64]); go("off", [0x80, 36, 90]); go("off2", [0x91, 36, 0]); // (a strength of 0: off)
    go("high", [0x91, 127, 1]); go("offKeeps", [0x81, 127, 0]);
    midi.values = steps;
  }
  // ---- moments: a pad's motion, its sound, a value's fall; any pad and this one; a button that sends CC ---
  {
    const { pg, drive } = await start([V("note:36", { hit: true }), V("note:*", { hit: true }), M("note:36", { sound: "kick" }), M("note:*"), M("note:36@10"), M("cc:41"), V("cc:41", { hit: true })]);
    const I = pg.sb.AsobiPlayer._internals, played = () => I.sound().played.length;
    pg.now = 100; pg.key("x");
    const at = (ms, data, late) => { pg.send(data, { ms, late }); return drive(ms + 250); };
    midi.moments = {
      pad: at(1000, [0x90, 36, 10]), sounds: played(), other: at(3000, [0x90, 40, 100]), ten: at(5000, [0x99, 36, 100]), off: at(7000, [0x80, 36, 64]), zero: at(9000, [0x90, 36, 0]),
      late: at(11000, [0x90, 36, 100], 100), // it came 100 ms ago
      button: [[0xb0, 41, 64], [0xb0, 41, 127], [0xb0, 41, 63], [0xb0, 41, 100]].map((d, i) => at(13000 + 2000 * i, d).slice(5)),
      otherChannel: at(21000, [0xb1, 41, 127]).slice(5)
    };
  }
  // ---- a pad as a switch; a save with one more react on it ------------------
  {
    const reacts = [M("note:40", { toggle: true, everys: [1] }), V("note:40", { hit: true, toggle: true })];
    const { pg, h, drive } = await start(reacts);
    pg.send([0x90, 40, 9], { ms: 1000 });
    const on = [drive(1250), drive(2500)];
    h.player.update(midiReel(reacts.concat(M("note:40", { toggle: true, everys: [0.5] }))));
    const saved = drive(2750);
    pg.send([0x80, 40, 0], { ms: 2800 });
    const held = drive(3000);
    pg.send([0x90, 40, 9], { ms: 3100 });
    midi.toggle = { on, saved, held, off: [drive(3350), drive(4200)] };
  }
  // ---- what is not a message, or not one that is read --------------------
  {
    const { pg, h, drive } = await start([V("cc:21"), V("note:36"), V("pitch"), M("note:*")], {}, undefined, { tempo: { bpm: 120, midi: "clock" } });
    pg.send([0xb0, 21, 32]); pg.key("l");
    const before = JSON.stringify(drive(100)), row = h.meter.children.map((r) => r.textContent);
    const bad = [[], [0xb0], [0xb0, 21], [0xb0, 21, 1, 2], [0xb0, 200, 1], [0xb0, 21, 200], [0x90, 36], [0x90, 36, 128], [21, 21, 21], [0x00, 0x00, 0x00], [0xe0, 0, 64], [0xd0, 64], [0xa0, 36, 64],
                 [0xc0, 3], [0xfe], [0xff], [0xf0, 1, 0xf7], [0xf1, 3], [0xf3, 1], [0xf6], [0xf9], [0xfd], [0xf8, 1, 1], [0xf2, 1], [0xfa, 0], null, undefined, ""];
    const answers = bad.map((d) => { try { pg.send(d); return "ok"; } catch (e) { return "threw: " + e.message; } });
    midi.bad = { count: bad.length, threw: answers.filter((a) => a !== "ok"), unchanged: JSON.stringify(drive(100)) === before, beat: h.player.state().bpm,
                 row: JSON.stringify(h.meter.children.map((r) => r.textContent)) === JSON.stringify(row) };
    // a message without a time, or from a time to come: now
    midi.bad.times = [0, null, 1e9].map((stamp, i) => { pg.send([0x90, 50 + i, 100], { ms: 1000 + i * 2000, stamp }); return drive(1250 + i * 2000)[3]; });
  }
  // ---- connecting, and why not ---------------------------------------------
  {
    const connect = async (options, mount, act = () => {}) => {
      const { pg, h, drive } = await start([V("cc:21"), { turn: "click" }], options, mount), seen = { first: hintOf(h) };
      pg.key("l"); await act(pg, h, seen); await settle(); pg.frame(pg.now + 20);
      const to = [...pg.midi.ports.values()][0];
      if (to && to.onmidimessage) pg.send([0xb0, 21, 127]);
      return Object.assign(seen, { asked: pg.midi.asked, then: (pg.frame(pg.now + 20), hintOf(h)), later: (pg.frame(pg.now + 7000), hintOf(h)), rows: h.meter.children.map((r) => r.textContent), value: drive(pg.now + 20)[0] });
    };
    const click = (pg, h) => h.click(10), prompt = { state: "prompt" };
    midi.connect = {
      granted: await connect({}), prompt: await connect(prompt), click: await connect(prompt, undefined, click), twice: await connect(prompt, undefined, (pg, h) => { h.click(10); h.click(10); pg.key("x"); }),
      key: await connect(prompt, undefined, (pg) => pg.key("x")), refused: await connect({ state: "prompt", answer: "no" }, undefined, click), denied: await connect({ state: "denied", answer: "no" }, undefined, click),
      cannotSay: await connect({ state: null }, undefined, click), none: await connect({ has: false }, undefined, click), noDevice: await connect({ ports: [] }),
      ja: await connect({ has: false }, { language: "ja" }), jaPrompt: await connect(prompt, { language: "ja" }),
      stage: await connect(prompt, { controls: false, keys: false, sound: false }), stageNone: await connect({ has: false }, { controls: false, keys: false, sound: false }),
      allowed: await connect(prompt, { controls: false, keys: false, sound: false }, (pg) => pg.midi.allow("granted")), // in another window
      again: await connect({ state: "denied", answer: "granted" }, undefined, async (pg) => { pg.midi.allow("prompt"); await settle(); pg.midi.allow("granted"); pg.midi.allow("granted"); }),
      long: await connect({ ports: ["x".repeat(500), "<b>y</b>"] })
    };
    // a picture without MIDI asks nothing, one with only its clock does; two players: one connection; a player gone hears no more
    const none = midiPage(), n = none.mount();
    n.player.update(canvasReel([{ turn: "click" }])); await settle(); none.frame(0); n.click(10); await settle();
    const clock = midiPage(), c = clock.mount();
    c.player.update(canvasReel([], {}, { tempo: { bpm: 120, midi: "clock" } })); await settle();
    const two = midiPage(), a = two.mount(), b = two.mount();
    [a, b].forEach((h) => h.player.update(midiReel([V("cc:21")]))); await settle(); two.frame(0);
    two.send([0xb0, 21, 127]); two.frame(20);
    const both = two.draws.slice(-2).map((d) => round(d.drive)[0]), heard = two.sb.AsobiPlayer._internals.midi.users.length;
    a.player.destroy(); b.player.update(canvasReel([{ turn: "click" }]));
    midi.asked = { none: [none.midi.asked, none.midi.statuses.length], clock: clock.midi.asked, two: two.midi.asked, both, heard, after: two.sb.AsobiPlayer._internals.midi.users.length };
  }
  // ---- plugged in and out: a key held on what is gone is up; back, it is heard again (once) ----
  {
    const { pg, h, drive } = await start([V("note:36"), V("cc:21"), M("note:36")], { ports: [] });
    pg.key("l"); const row = () => (pg.frame(pg.now + 20), h.meter.children[0].textContent), rows = [row()], says = [hintOf(h)];
    pg.midi.plug("Pads"); rows.push(row()); says.push(hintOf(h));
    pg.send([0x90, 36, 127]); pg.send([0xb0, 21, 127]);
    const held = drive(pg.now + 20).slice(0, 2);
    pg.midi.unplug("Pads"); rows.push(row());
    const gone = drive(pg.now + 20).slice(0, 2);
    pg.midi.back("Pads"); pg.midi.plug("Knobs"); rows.push(row());
    let hits = 0; pg.sb.AsobiPlayer._internals.midi.users.push({ midi: () => { hits++; } });
    pg.send([0x90, 36, 127]);
    const back = drive(pg.now + 20).slice(0, 2);
    pg.midi.plug("Other"); const more = drive(pg.now + 20).slice(0, 2);
    pg.midi.unplug("Knobs"); const less = drive(pg.now + 20).slice(0, 2);
    midi.plugs = { rows, says, held, gone, back, more, less, hits };
  }
  // ---- a key held on two devices is as hard as on the hardest that holds it: note on any channel, on 1, on 2 ----
  for (const channel of [0, 1]) {
    const { pg, drive } = await start([V("note:36"), V("note:36@1"), V("note:36@2")], { ports: ["A", "B"] }), seen = []; drive(100);
    const go = (act) => { act(); seen.push(drive(pg.now + 20)); };
    const press = (port, on, v) => pg.send([on, 36, v], { port });
    go(() => { press("A", 0x90, 127); press("B", 0x90 + channel, 64); });
    go(() => pg.midi.unplug("B")); go(() => { pg.midi.back("B"); press("B", 0x90 + channel, 64); }); // B out, and back in
    go(() => pg.midi.unplug("A")); go(() => { pg.midi.back("A"); press("A", 0x90, 127); });
    go(() => press("A", 0x80, 0)); go(() => press("B", 0x80 + channel, 0));
    (midi.held = midi.held || []).push(seen);
  }
  // ---- P: a knob moves the picture that stands, a pad starts nothing; the meter; a value sent ------
  {
    const { pg, h, drive } = await start([V("cc:21"), M("note:36"), V("note:36", { hit: true })]);
    drive(1000); pg.key("p"); drive(1100);
    pg.send([0xb0, 21, 127]); pg.send([0x90, 36, 127]);
    const stood = drive(1200), n = pg.draws.length;
    drive(1300); const still = pg.draws.length === n;
    pg.key("p"); midi.pause = { stood, still, on: drive(1400) };
    pg.key("l"); pg.frame(1420); const text = () => h.meter.children.map((r) => r.textContent), rows = [text()];
    pg.send([0xb4, 77, 64], { ms: 2000 }); pg.frame(2010); rows.push(text()); pg.send([0x90, 36, 127], { ms: 3000 }); pg.frame(3010); rows.push(text()); pg.frame(3400); rows.push(text());
    midi.meter = rows;
  }
  // ---- what it starts and moves is sent, with the numbers it came with --------
  {
    const told = [], extra = { sends: [["/pad", V("note:36")], ["/switch", V("note:40", { hit: true, toggle: true })], ["/cutoff", V("cc:21")]] };
    const { pg, h } = await start([], {}, { sound: false, send: (hit, rows) => told.push([hit === undefined ? null : hit, rows.map(round)]) });
    h.player.update(canvasReel([M("note:36", { send: 0 }), M("note:40", { toggle: true, everys: [1], send: 1 })], { midi: ["note:36", "note:40", "cc:21"], toggles: ["note:40"] }, extra)); await settle();
    const hits = () => told.splice(0).filter((m) => m[0] !== null).map((m) => m[1][m[0]]);
    pg.frame(100); hits();
    pg.send([0x90, 36, 127], { ms: 200 }); midi.sends = { pad: hits() };
    pg.send([0x80, 36, 0], { ms: 300 }); midi.sends.off = hits();
    pg.send([0x90, 40, 1], { ms: 1000 }); midi.sends.on = hits(); pg.send([0x90, 40, 1], { ms: 2000 }); midi.sends.again = hits();
    pg.send([0xb0, 21, 127]); pg.frame(2100); midi.sends.state = told.pop();
  }
  // ---- MIDI Clock: 24 a beat; start, stop, continue, place ----------------
  {
    const clock = async (extra, options) => {
      const s = await start([M("note:36")], Object.assign({ ports: ["DAW", "Drum"] }, options), extra, { tempo: { bpm: 120, midi: "clock" } });
      s.beat = () => s.h.player.state().beat;
      // ticks at +bpm+ from ms +from+ to +to+, +late+ on their way; the frames go on
      s.ticks = (bpm, from, to, { port = "DAW", late = 0 } = {}) => { for (let t = from, f = from; t < to - 1e-6; t += 2500 / bpm) { s.pg.send([0xf8], { ms: t + late, late, port }); for (; f <= t; f += 1000 / 60) s.pg.frame(Math.max(f, s.pg.now)); } s.pg.now = Math.max(to, s.pg.now); s.pg.frame(s.pg.now); };
      return s;
    };
    const out = {}, one = await clock(), tell = (s) => { const x = s.h.player.state(); return [x.bpm, x.beat, x.from]; };
    out.before = tell(one);
    one.pg.send([0xfa], { ms: 1000 }); one.ticks(150, 1000, 5000, { late: 3 }); out.start = tell(one); // 10 beats
    one.pg.send([0xfc], { ms: 5000 }); one.ticks(150, 5000, 7000); out.stop = tell(one); // on, 15
    one.pg.send([0xfb], { ms: 7000 }); one.ticks(150, 7000, 7800); out.goOn = tell(one); // from the 10th: 12
    one.pg.send([0xf2, 0, 1], { ms: 7800 }); one.ticks(150, 7800, 8200); out.place = tell(one); // 128 sixteenths: beat 32, then 33
    one.pg.send([0xfa], { ms: 8200 }); one.ticks(150, 8200, 9000); out.again = tell(one); // 2
    // another one's clock counts only when this one has been quiet for a second
    one.ticks(60, 9000, 9500, { port: "Drum" }); out.other = tell(one)[0];
    one.pg.frame(10600); one.ticks(60, 10600, 13600, { port: "Drum" }); out.taken = tell(one)[0];
    // silent for a second, then it ticks on, or another one does, without telling a place: the beat before and at that tick, and a second later
    const rest = async (port, bpm) => {
      const r = await clock();
      r.pg.send([0xfa], { ms: 1000 }); r.ticks(150, 1000, 3000); r.pg.frame(4000);
      const was = r.beat(); r.pg.send([0xf8], { ms: 4000, port }); const at = r.beat();
      r.ticks(bpm, 4000 + 2500 / bpm, 5000, { port });
      return [was, at, ...tell(r).slice(0, 2)];
    };
    out.rests = [await rest("DAW", 150), await rest("Drum", 150), await rest("DAW", 100)];
    // silent from the start on: the picture's own tempo; ticks alone, without a start: the speed
    const quiet = await clock(); quiet.pg.frame(2000); out.quiet = tell(quiet);
    const joined = await clock(); joined.ticks(150, 1000, 5000); out.joined = tell(joined);
    // a picture shown while it plays is at the place it has come to
    const late = await clock(); late.pg.send([0xfa], { ms: 1000 }); late.ticks(150, 1000, 3000);
    const second = late.pg.mount(); second.player.update(canvasReel([], {}, { tempo: { bpm: 120, midi: "clock" }, moving: true })); late.ticks(150, 3000, 4000); out.second = second.player.state().beat;
    // what is sent goes by it
    const told = [], sends = await clock({ send: (hit, rows, c, still, beat) => told.push(beat && Array.from(beat)) });
    sends.h.player.update(canvasReel([], {}, { tempo: { bpm: 120, midi: "clock" }, moving: true, sends: [["/a"]] }));
    sends.pg.send([0xfa], { ms: 1000 }); sends.ticks(150, 1000, 9000); out.sends = told.pop();
    one.pg.key("l"); one.pg.frame(one.pg.now + 20); out.row = one.h.meter.children[0].textContent;
    midi.clock = out;
  }
  // ---- two windows: while the hand is seen the stage takes what it is told, else its own ----------
  {
    const A = 1e12, B = A + 2500, reacts = [V("cc:21"), M("note:36", { length: 1 }), V("note:36", { hit: true }), M("note:40", { toggle: true, everys: [1] }), V("cc:22"), V("note:50")];
    const hp = midiPage({ origin: A }), sp = midiPage({ origin: B }), hd = hp.mount(), st = sp.mount({ controls: false, keys: false, sound: false });
    hd.player.update(midiReel(reacts)); await settle(); hp.frame(0); hp.send([0xb0, 22, 127], { ms: 1000 }); hp.send([0x90, 50, 127]); // before the stage is open
    hp.frame(2500); st.player.update(midiReel(reacts)); await settle(); sp.frame(0);
    let id;
    const lead = () => hd.player.lead((m) => { id = m.id; sp.now = Math.max(sp.now, hp.now + A - B); st.player.follow(structuredClone(m)); });
    lead();
    const both = (ms, data) => { hp.send(data, { ms }); sp.send(data, { ms: ms + 4 + A - B, late: 4 }); };
    const see = (ms) => { hp.frame(ms); sp.frame(ms + A - B); return [hp.last(), sp.last()].map((d) => round(d.drive)); };
    const o = { told: see(2600) };
    both(3000, [0x90, 36, 127]); both(3000, [0xb0, 21, 127]); o.hit = see(3250);
    both(3300, [0x90, 40, 127]); o.on = see(3550); lead(); see(3560);
    // hidden: no frames there, and the stage goes on by its own
    hp.document.hidden = true; (hp.doc.visibilitychange || []).forEach((fn) => fn());
    const stage = (ms) => { sp.frame(ms + A - B); return round(sp.last().drive); };
    both(6000, [0x90, 36, 127]); both(6000, [0x90, 40, 127]); both(6000, [0xb0, 21, 0]); both(6000, [0xb0, 22, 0]);
    o.hidden = [stage(6250), stage(7200)];
    hp.document.hidden = false; hp.now = 7300; (hp.doc.visibilitychange || []).forEach((fn) => fn()); lead(); o.back = see(7400);
    // names it does not have, and values that are not numbers
    const bad = [[["cc:21", "1"]], [["cc:21"]], [["cc:21", NaN]], [7], "x", { "cc:21": 1 }].map((midi) => { try { return st.player.follow({ type: "values", id, sliders: {}, mouse: null, midi }); } catch (e) { return "threw"; } });
    o.messages = { bad, other: st.player.follow({ type: "values", id, sliders: {}, mouse: null, midi: [["cc:99", 1]] }), older: st.player.follow({ type: "values", id, sliders: {}, mouse: null }), after: see(7500) };
    const seen = sp.sb.AsobiPlayer._internals.midi.now; o.messages.kept = seen.has("cc:99");
    midi.windows = o;
  }
  return midi;
};
midiChecks().then((midi) => { out.midi = midi; console.log(JSON.stringify(out)); });
