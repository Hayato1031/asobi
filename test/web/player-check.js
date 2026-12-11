// Checks the plain parts of the player (lib/asobi/web/player.js) in plain
// Node, without a browser: markers and copy numbers, where copies stop,
// value -> frame, the sound levels and the beat detector on made-up series.
//
//   node test/web/player-check.js lib/asobi/web/player.js [nested.json]
//
// nested.json ([{ name, reel }]): Reels with reacting parts inside reacting
// parts, made by asobi; every copy in them must be drawn.
// Prints a JSON object; test/site_test.rb runs it and checks the answers.
"use strict";
const fs = require("fs");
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

console.log(JSON.stringify(out));
