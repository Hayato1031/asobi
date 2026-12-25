// Checks how the playground page (site/assets/playground.js) gets over a
// Ruby crash, in plain Node with a pretend page and a pretend worker
// (no browser, no ruby.wasm).
//
//   node test/web/playground-check.js _site/assets/VERSION/playground.js _site/playground.html
//
// Prints a JSON object with what happened in each scenario.
// test/site_test.rb runs it and checks the answers.
//
// With Canvas reels (stage 6), test/playground_canvas_test.rb runs:
//
//   node --experimental-vm-modules test/web/playground-check.js \
//     _site/assets/VERSION/playground.js _site/playground.html canvas reels.json
//
// reels.json: { name: { code, whole, preview?, svg? } }, what the playground's
// runner answers for each code (made by Ruby, see that test); the pretend
// worker answers a code from it, and { type: "svg" } with its svg. The page's
// check.js, paint.js, sketch-engine.js, files.js and ruby-worker.js (next to playground.js) are the
// real ones; import() (screen.js) is answered by a pretend module.
//
// With photos chosen on the page, test/playground_test.rb runs the same with
// "photos" for "canvas", and reels.json: { "still": JSON of a still Canvas reel }.
//
// The pretend worker answers like ruby-worker.js. What it does depends on
// the code it is asked to run:
//   "crash ..."   preview, then { id, fatal }        (Ruby broke)
//   "error ..."   preview, then a worker error event  (the worker itself broke)
//   "hold ..."    preview, then nothing until the test says so (later
//                 requests wait behind it: a worker answers in order)
//   "attack ..."  a preview and a whole Reel whose frame is not asobi's own
//                 SVG (what a sketch that changes asobi's SVG writer sends)
//   "bad ..."     an error Reel
//   "spoof ..."   a Reel whose song is "user/<an id the page was not given>"
//   play "NAME"   (anywhere) like Asobi::Web.offer_song: a Reel playing the
//                 song the page offered under NAME ({ type: "song" }), or an
//                 error when there is none; with "moving" in the code, a
//                 preview first
//   image "NAME"  ("photos" only) a Canvas reel with the pictures the page
//                 offered ({ type: "photo" }), or an error (pretend-files.js)
//   anything else preview, one "working", then the whole Reel
// { type: "read" } (AsobiSketch.photos asks it of a worker of its own) is
// answered like Asobi::Web.read_photo: with a copy whose bytes are all others.
// Files are pretend Files whose bytes come from a function, so a "21 MB" file
// costs only the bytes the page actually reads.
"use strict";
const fs = require("fs");
const path = require("path");
const vm = require("vm");
const nodeCrypto = require("crypto");


// One clock for the page, its pretend workers and this script (these take the
// place of Node's own timers in this file). On a busy computer it runs slower
// instead of jumping ahead, so what is due after 5 ms, and what that starts,
// always comes before what is due after 50 ms.
const timers = new Map();
let clock = 0, lastTimer = 0, beating = false;
const realTimeout = globalThis.setTimeout;
function beat() {
  if (beating) return;
  beating = true;
  const from = performance.now();
  realTimeout(() => {
    beating = false;
    const until = clock + Math.min(performance.now() - from, 4);
    for (;;) {
      let next = null;
      for (const t of timers.values()) if (t.due <= until && (!next || t.due < next.due)) next = t;
      if (!next) break;
      clock = Math.max(clock, next.due);
      if (next.every === null) timers.delete(next.id); else next.due = clock + next.every;
      next.fn(...next.args);
    }
    clock = until;
    if (timers.size) beat();
  }, 1);
}
function setTimer(fn, ms, every, args) {
  const id = ++lastTimer;
  timers.set(id, { id, fn, args, every, due: clock + Math.max(Number(ms) || 0, 1) });
  beat();
  return id;
}
const setTimeout = (fn, ms, ...args) => setTimer(fn, ms, null, args);
const setInterval = (fn, ms, ...args) => setTimer(fn, ms, Math.max(Number(ms) || 0, 1), args);
const clearTimeout = (id) => { timers.delete(id); };
const clearInterval = clearTimeout;
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const [playJs, playHtml, mode, reelsFile] = process.argv.slice(2);
const source = fs.readFileSync(playJs, "utf8");
// The page loads the checkers (safe-reel.js, and check.js and paint.js from
// the site's head, all next to playground.js) first.
const assets = path.dirname(playJs);
const safeSource = fs.readFileSync(path.join(assets, "safe-reel.js"), "utf8");
const checkSource = fs.readFileSync(path.join(assets, "check.js"), "utf8");
const paintSource = fs.readFileSync(path.join(assets, "paint.js"), "utf8");
// (starts the worker; the waits before it is asked for again are cut short)
const engineSource = fs.readFileSync(path.join(assets, "sketch-engine.js"), "utf8").replace("[1000, 3000]", "[10, 10]");
const filesSource = fs.readFileSync(path.join(assets, "files.js"), "utf8");
const IMAGES = require("./images-for-now.js");
const { answer } = require("./pretend-files.js");
const ATTACK = '<image href="x:" onerror="alert(1)"/>';
const config = fs.readFileSync(playHtml, "utf8").match(/id="play-config">([\s\S]*?)<\/script>/)[1];

function element(id) {
  const listeners = {};
  const classes = new Set();
  return {
    id, value: "", textContent: "", title: "", hidden: false, disabled: false, scrollTop: 0, scrollLeft: 0, innerHTML: "",
    href: "", download: "",
    firstChild: { innerHTML: "" },
    classList: { add: (c) => classes.add(c), remove: (c) => classes.delete(c), contains: (c) => classes.has(c),
                 toggle: (c, on) => { if (on) classes.add(c); else classes.delete(c); } },
    addEventListener: (type, fn) => { (listeners[type] = listeners[type] || []).push(fn); },
    dispatchEvent: (e) => { (listeners[e.type] || []).forEach((fn) => fn(e)); },
    click: () => { (listeners.click || []).forEach((fn) => fn({ type: "click" })); },
    focus: () => {}, remove: () => {}, setAttribute: () => {}, querySelector: () => null
  };
}

// A pretend File (or a slice of one): byte i is byteAt(start + i). reads
// gets { name, start, size } for every piece the page reads.
class FakeFile {
  constructor(name, size, type, byteAt, reads, start = 0) {
    Object.assign(this, { name, size, type, byteAt, reads, start });
  }
  bytes() {
    const out = new Uint8Array(this.size);
    for (let i = 0; i < this.size; i++) out[i] = this.byteAt(this.start + i);
    return out;
  }
  slice(a = 0, b = this.size) { return new FakeFile(this.name, b - a, this.type, this.byteAt, this.reads, this.start + a); }
  arrayBuffer() {
    this.reads.push({ name: this.name, start: this.start, size: this.size });
    return this.gone ? Promise.reject(new Error("NotReadableError")) : Promise.resolve(this.bytes().buffer);
  }
}
const pattern = (i) => (i * 31 + (i >> 8)) & 255; // the bytes of every pretend file

// What Asobi::Web.read_photo says of a picture file.
const other = (bytes) => bytes.map((b) => b ^ 255); // the bytes of the pretend copy
function readPhoto(name, bytes) {
  if (name.startsWith("broken")) return { error: "asobi cannot read " + JSON.stringify(name) };
  const kind = name.split(".").pop().toLowerCase();
  return { id: nodeCrypto.createHash("sha256").update(bytes).digest("hex").slice(0, 12), kind: kind === "jpeg" ? "jpg" : kind,
           width: 640, height: 480, turn: kind === "png" || kind === "svg" ? 1 : 6, size: bytes.length, bytes: other(bytes) };
}

// What the page should name a song: SHA-256 of its size (decimal digits),
// its first MiB and its last MiB (or all of it up to 2 MiB), first 12 hex.
function expectedId(size, byteAt) {
  const MIB = 1024 * 1024;
  const range = (a, b) => { const out = Buffer.alloc(b - a); for (let i = a; i < b; i++) out[i - a] = byteAt(i); return out; };
  const h = nodeCrypto.createHash("sha256").update(String(size));
  if (size <= 2 * MIB) h.update(range(0, size)); else h.update(range(0, MIB)).update(range(size - MIB, size));
  return h.digest("hex").slice(0, 12);
}

// A Reel for code that says play "NAME": the song offered under NAME, or an error.
function songAnswers(code, songs) {
  const named = /^[ \t]*play[ \t]*\(?[ \t]*"((?:[^"\\]|\\.)*)"/m.exec(code);
  if (!named) return null;
  const name = named[1].replace(/\\(.)/g, "$1");
  const id = songs[name];
  if (!id) return { whole: JSON.stringify({ error: "no song " + JSON.stringify(name), code }) };
  const song = { id, src: "user/" + id };
  const whole = JSON.stringify({ frames: ["<g/>", '<circle r="1"/>'], fps: 30, view: [0, 0, 1, 1], code, error: null, song });
  if (!code.includes("moving")) return { whole };
  return { preview: JSON.stringify({ frames: ["<g/>"], fps: 30, view: [0, 0, 1, 1], code, error: null, pending: true, song }), whole };
}

function page(options) {
  const workers = [];   // every pretend worker made, in order
  const shown = [];     // every Reel given to the player
  const scripts = [];   // scripts added to the page (the page engine)
  const downloads = []; // every file triggered via <a download>
  const fetched = [];   // URLs passed to fetch
  const reads = [];     // pieces of song files read (FakeFile.arrayBuffer)
  const dataReads = []; // song files read whole for a saved page (FileReader.readAsDataURL)
  const posted = [];    // messages to the stage (BroadcastChannel "asobi-stage")
  const channels = [];
  const blobs = {};
  let nextBlob = 1;
  const elements = {};
  ["code", "stage", "status", "play-fc", "code-tint", "copy", "reset", "download", "choose", "file",
   "share", "share-menu", "share-x", "share-art", "play-view", "undo", "keep", "beside", "beside-stage", "beside-swap", "beside-drop"].forEach((id) => { elements[id] = element(id); });
  elements["share-menu"].hidden = true;
  elements.download.disabled = true;
  elements["play-config"] = element("play-config");
  elements["play-config"].textContent = config;
  const playEl = element("");
  const extra = [];

  // The page engine's Ruby (file:// only), when options.pageEngine.
  const pageRuby = {
    calls: [], songs: {}, photos: {},
    boot: (...given) => { pageRuby.booted = given; return Promise.resolve(); },
    run: (code) => pageRuby.start(code).json,
    start: (code) => {
      pageRuby.calls.push("start:" + code);
      if (code.startsWith("crash")) throw new Error("RuntimeError: unreachable");
      const s = songAnswers(code, pageRuby.songs), a = options.answers && options.answers({ code }, {}, pageRuby.photos);
      return { json: s ? s.whole : a ? a.whole : JSON.stringify({ frames: ["<g/>"], fps: 1, view: [0, 0, 1, 1], code, error: null }), pending: false };
    },
    step: () => ({ done: true, json: null }),
    drop: () => {},
    offerSong: (name, id) => { pageRuby.calls.push("song:" + name + ":" + id); pageRuby.songs[name] = id; return true; },
    offerPhoto: (name, photo) => { pageRuby.calls.push("photo:" + name + ":" + photo.id); pageRuby.photos[name] = photo; return true; },
    readPhoto: (name, bytes, lang) => { pageRuby.calls.push("read:" + name + ":" + lang); return readPhoto(name, bytes); }
  };

  class FakeWorker {
    constructor(url) {
      this.url = url;
      this.got = [];
      this.read = []; // what it was asked to read, instead of running a sketch
      this.songs = {};
      this.photos = {};
      this.terminated = false;
      this.held = null;
      workers.push(this);
      const failBoot = options.failBootAfter !== undefined && workers.length > options.failBootAfter;
      setTimeout(() => this.say(failBoot ? { type: "failed", message: "no wasm" } : { type: "ready" }), 5);
    }
    say(m) { if (!this.terminated && this.onmessage) this.onmessage({ data: m }); }
    postMessage(m, moved) {
      if (m.type === "read") {
        this.read.push({ name: m.name, size: m.bytes.length, lang: m.lang, moved: !!moved && moved[0] === m.bytes.buffer });
        setTimeout(() => this.say({ id: m.id, photo: readPhoto(m.name, m.bytes) }), 5);
        return;
      }
      this.got.push(m);
      if (m.type === "song") { this.songs[m.name] = m.id; return; } // like Asobi::Web.offer_song: no answer
      if (m.type === "photo") { this.photos[m.name] = m.photo; return; }
      if (this.held !== null) return; // busy with "hold": never gets to this one
      setTimeout(() => {
        const r = options.answers && options.answers(m, this.songs, this.photos);
        if (r) {
          if (r.preview) this.say({ id: m.id, json: r.preview, pending: true });
          if (r.hold) { this.held = m.id; return; }
          if (r.whole !== undefined) this.say({ id: m.id, json: r.whole });
          return;
        }
        const s = songAnswers(m.code, this.songs);
        if (s) {
          if (s.preview) this.say({ id: m.id, json: s.preview, pending: true });
          this.say({ id: m.id, json: s.whole });
          return;
        }
        if (m.code.startsWith("bad")) {
          this.say({ id: m.id, json: JSON.stringify({ error: "boom", code: m.code }) });
          return;
        }
        if (m.code.startsWith("spoof")) {
          this.say({ id: m.id, json: JSON.stringify({ frames: ["<g/>"], fps: 1, view: [0, 0, 1, 1], code: m.code, error: null,
                                                      song: { id: "aaaaaaaaaaaa", src: "user/aaaaaaaaaaaa" } }) });
          return;
        }
        if (m.code.startsWith("attack")) {
          this.say("not an object");
          this.say(null);
          this.say({ id: "__proto__", json: "{}", pending: true });
          this.say({ id: m.id, json: JSON.stringify({ frames: [ATTACK], fps: 30, view: [0, 0, 1, 1], pending: true }), pending: true });
          this.say({ id: m.id, json: JSON.stringify({ frames: [ATTACK, "<g/>"], fps: 30, view: [0, 0, 1, 1], code: m.code, error: null }) });
          return;
        }
        if (m.code.startsWith("still")) {
          this.say({ id: m.id, json: JSON.stringify({ frames: ['<circle r="10"/>'], fps: 1, view: [-12, -12, 24, 24], background: "white", code: m.code, error: null }) });
          return;
        }
        if (m.code.startsWith("song")) {
          this.say({ id: m.id, json: JSON.stringify({
            frames: ['<!--asobi:p1-->'], fps: 1, view: [-12, -12, 24, 24], background: "black",
            code: m.code + "\n# </script>", error: null,
            parts: { p1: { frames: ['<circle r="10"/>'], fps: 30, turn: "beat", from: "music" } },
            song: { id: "3ff79180f05b", src: "assets/beat.wav", volume: 0.5 }
          }) });
          return;
        }
        this.say({ id: m.id, json: JSON.stringify({ frames: ["<g/>"], fps: 30, view: [0, 0, 1, 1], pending: true }), pending: true });
        if (m.code.startsWith("crash")) this.say({ id: m.id, fatal: "RuntimeError: unreachable" });
        else if (m.code.startsWith("error")) { if (!this.terminated) this.onerror({ message: "Uncaught Error", preventDefault: () => {} }); }
        else if (m.code.startsWith("hold")) this.held = m.id;
        else {
          this.say({ id: m.id, working: true });
          this.say({ id: m.id, json: JSON.stringify({ frames: ["<g/>", "<g/>"], fps: 30, view: [0, 0, 1, 1], code: m.code, error: null }) });
        }
      }, 5);
    }
    terminate() { this.terminated = true; }
  }

  class FakeBlob {
    constructor(parts, opts) { this.parts = parts; this.text = parts.join(""); this.type = (opts && opts.type) || ""; }
    bytes() { return Buffer.concat(this.parts.map((p) => Buffer.from(p))); }
  }
  class FakeURL extends URL {
    static createObjectURL(blob) { const u = "blob:" + (nextBlob++); blobs[u] = blob; return u; }
    static revokeObjectURL() {}
  }
  // The site's own scripts as a saved page gets them (each ends a string with </script>).
  const SCRIPTS = { "player.js": "/*PLAYER*/ var end = '</script>';", "check.js": "/*CHECK*/ var c = '</SCRIPT>';",
                    "paint.js": "/*PAINT*/ var p = 1;", "screen.js": "/*SCREEN*/ var q = '</script >';" };
  const fakeFetch = (url) => {
    fetched.push(url);
    const name = Object.keys(SCRIPTS).find((n) => url.endsWith("/" + n));
    if (name) {
      return Promise.resolve({ ok: true, status: 200, text: () => Promise.resolve(SCRIPTS[name]) });
    }
    if (/\/(marbles\.jpg|logo\.svg)$/.test(url)) return Promise.resolve({ ok: true, status: 200, arrayBuffer: () => Promise.resolve(Uint8Array.from([1, 2, 3]).buffer) });
    if (url.endsWith("beat.wav")) {
      const buf = Uint8Array.from([82, 73, 70, 70]).buffer; // "RIFF"
      return Promise.resolve({ ok: true, status: 200, headers: { get: () => "audio/wav" }, arrayBuffer: () => Promise.resolve(buf) });
    }
    return Promise.resolve({ ok: false, status: 404 });
  };

  const document = {
    getElementById: (id) => elements[id] || extra.find((e) => e.id === id) || null,
    createElement: (tag) => {
      const e = element("");
      e.tag = tag;
      if (tag === "a") {
        e.click = () => {
          const b = blobs[e.href];
          downloads.push({ filename: e.download, mime: b ? b.type : "", content: b ? b.text : "" });
        };
      }
      extra.push(e);
      return e;
    },
    head: {
      appendChild: (s) => {
        scripts.push(s.src);
        setTimeout(() => {
          if (!options.pageEngine) { if (s.onerror) s.onerror(); return; }
          if (s.src.endsWith("ruby-engine.js")) win.AsobiRubyEngine = pageRuby;
          if (s.onload) s.onload();
        }, 0);
        return s;
      }
    },
    body: { appendChild: (e) => e },
    execCommand: () => false,
    addEventListener: () => {}, // (Undo's and P's keys: test/web/beside-check.mjs has them, in Chrome)
    querySelector: (sel) => (sel === ".play" ? playEl : null)
  };
  class FakeFileReader {
    readAsDataURL(file) {
      dataReads.push(file.name);
      setTimeout(() => {
        this.result = "data:" + (file.type || "application/octet-stream") + ";base64," + Buffer.from(file.bytes()).toString("base64");
        this.onload();
      }, 0);
    }
  }
  class FakeChannel {
    constructor(name) { this.name = name; channels.push(this); }
    postMessage(m) { posted.push(m); }
  }
  // The player: it records every Reel it is given (given: as given; shown:
  // as it plays it, the song's src asked of mount's song option and the song
  // left out when that says null, as player.js does) and every lead.
  const given = [];
  const leads = [];
  const mounts = [];
  function asPlayed(reel, opts) {
    if (!reel || !reel.song || !opts || typeof opts.song !== "function") return reel;
    const out = Object.assign({}, reel), url = opts.song(reel.song.src);
    if (url) out.song = Object.assign({}, reel.song, { src: url }); else delete out.song;
    return out;
  }
  const FakePlayer = {
    mount: (element, opts) => {
      mounts.push(opts || {});
      return {
        update: (reel) => { given.push(reel); shown.push(asPlayed(reel, opts)); return reel; },
        // (a listener may throw to hear no more, as with player.js)
        lead: (send) => { leads.push(given.length); try { send({ type: "clock", origin: 0, paused: null, hidden: false, id: "lead" }); } catch (e) { /* it heard enough */ } }
      };
    }
  };
  const win = {
    document, Worker: FakeWorker, JSON, Promise, Object, Number, String, Math, Date, Uint8Array,
    Blob: FakeBlob, URL: FakeURL, fetch: fakeFetch, FileReader: FakeFileReader,
    crypto: options.subtle === false ? undefined : nodeCrypto.webcrypto,
    BroadcastChannel: options.stage ? FakeChannel : undefined,
    Event: class { constructor(type) { this.type = type; } },
    setTimeout, clearTimeout, setInterval, clearInterval,
    performance: { now: () => Date.now() },
    location: { protocol: options.protocol || "https:", hash: "", search: options.selftest === false ? "" : "?selftest=1", pathname: "/playground.html",
                href: JSON.parse(config).lang === "ja" ? "http://x/ja/playground.html" : "http://x/playground.html" },
    history: { replaceState: () => {} },
    navigator: {},
    btoa: (s) => Buffer.from(s, "binary").toString("base64"),
    // (Canvas pages run their frames, every 16 ms, so the readout is read.)
    requestAnimationFrame: options.frames ? (fn) => setTimeout(() => fn(Date.now()), 16) : () => 0,
    addEventListener: () => {},
    console: { error: () => {}, log: () => {} },
    AsobiPlayer: FakePlayer,
    AsobiCodeURL: { fromHash: () => null, key: () => "k", encode: () => "e", settings: () => null, withSettings: (hash) => hash },
    AsobiSteps: { took: () => {}, shared: () => {}, hands: () => {} }, // (test/steps_test.rb has the real one)
    AsobiSite: { loadReel: (key, done) => { if (options.prebuilt) setTimeout(() => done(options.prebuilt), 0); },
                 setLanguageHash: () => {}, pad: String, frameAt: () => 0 }
  };
  win.window = win;
  vm.createContext(win);
  if (!options.noChecker) [safeSource, checkSource, paintSource].forEach((js) => vm.runInContext(js, win));
  if (options.images) vm.runInContext(IMAGES, win);
  // import() (screen.js): a pretend module that brings AsobiScreen, after a moment.
  const imports = [];
  const importHook = {
    importModuleDynamically: async (specifier) => {
      imports.push(specifier);
      await sleep(100);
      const m = new vm.SyntheticModule([], () => {}, { context: win });
      await m.link(() => {});
      await m.evaluate();
      win.AsobiScreen = { pretend: true };
      return m;
    }
  };
  vm.runInContext(engineSource, win, options.importScreen ? importHook : {});
  vm.runInContext(filesSource, win);
  vm.runInContext(source, win);

  const editor = elements.code;
  return {
    workers, shown, scripts, downloads, fetched, reads, dataReads, posted, blobs, pageRuby, playEl, editor,
    given, leads, mounts, imports, win,
    downloadBtn: elements.download,
    readout: () => elements["play-fc"].textContent,
    status: () => elements.status.textContent,
    marker: () => { const m = extra.find((e) => e.id === "selftest"); return m ? JSON.parse(m.textContent) : null; },
    edit: (code) => { editor.value = code; editor.dispatchEvent({ type: "input" }); },
    file: (name, size, type) => new FakeFile(name, size, type, pattern, reads),
    // what the file input does once files are chosen, and what dropping them does
    choose: (files) => { const input = elements.file; input.files = files; input.dispatchEvent({ type: "change" }); },
    drop: (files) => playEl.dispatchEvent({ type: "drop", dataTransfer: { types: ["Files"], files }, preventDefault: () => {} }),
    // a stage window says hello on the channel
    stageHello: () => channels[0].onmessage({ data: { type: "hello", seq: null } }),
    stageSays: (m) => channels[0].onmessage({ data: m }),
    songMessages: (w) => w.got.filter((m) => m.type === "song"),
    photoMessages: (w) => w.got.filter((m) => m.type === "photo")
  };
}

const cfg = JSON.parse(config);
const brief = (p) => ({
  workers: p.workers.map((w) => ({ terminated: w.terminated, ran: w.got.map((m) => m.code) })),
  errors: p.shown.filter((r) => r.error).map((r) => r.error),
  status: p.status(),
  marker: p.marker(),
  scripts: p.scripts.length
});

// ---- Canvas reels (stage 6) ---------------------------------------------------
// Each scenario is a page of its own; they run side by side.
async function canvasScenarios() {
  const reels = JSON.parse(fs.readFileSync(reelsFile, "utf8"));
  const AsobiCheck = require(path.resolve(assets, "check.js"));
  const passes = (value) => { try { AsobiCheck.reel(value); return true; } catch (e) { return false; } };
  const result = { ui: cfg.ui, assets: cfg.assets, parts: cfg.parts };
  const wait = (ms = 450) => sleep(ms); // an edit is sent 350 ms after the typing stops
  const still = JSON.parse(reels.still.whole);
  const json = (o) => JSON.stringify(o);

  // Reels the engine could send that the check must refuse, whole.
  let deep = ["draw", 0, 0];
  for (let i = 0; i < 1001; i++) deep = ["move", 0, 0, deep];
  const brokenReels = { // (["__proto__"]: a name of its own, not this object's prototype)
    "a colour as a word": json({ ...still, colors: ["red"] }),
    "an unknown field": json({ ...still, extra: 1 }),
    ["__proto__"]: reels.still.whole.replace('{"asobi":"canvas"', '{"__proto__":{"polluted":true},"asobi":"canvas"'),
    "1e999": reels.still.whole.replace(/"view":\[[^,\]]+/, '"view":[1e999'),
    "a song from javascript:": json({ ...still, song: { id: "3ff79180f05b", src: "javascript:alert(1)" } }),
    "a song from ../assets": json({ ...still, song: { id: "3ff79180f05b", src: "../assets/beat.wav" } }),
    "a song from another site": json({ ...still, song: { id: "3ff79180f05b", src: "https://example.com/x.mp3" } }),
    "an error that says canvas": json({ ...still, error: "x" }),
    "1001 levels": json({ ...still, scene: deep }),
    "a look outside its table": json({ ...still, looks: [{ fill: 99 }] }),
    "controls: true": json({ ...still, controls: true }),
    "not JSON": reels.still.whole.slice(0, -1)
  };
  Object.keys(brokenReels).forEach((k) => { if (!brokenReels[k].length) throw new Error("no broken reel " + k); });

  // What the pretend worker answers: the code's reels (a song chosen on the
  // page gets the id the page gave it), and { type: "svg" } its svg.
  const byCode = {};
  Object.keys(reels).forEach((k) => { if (k !== "user") byCode[reels[k].code] = reels[k]; });
  byCode["# hold\n" + reels.framed.code] = { preview: reels.framed.preview, hold: true };
  const SVG_ATTACK = json({ frames: [ATTACK], fps: 1, view: [0, 0, 1, 1], code: "x", error: null });
  byCode["# svg attack\n" + reels.still.code] = { whole: reels.still.whole, svg: SVG_ATTACK };
  byCode["# svg error\n" + reels.still.code] = { whole: reels.still.whole, svg: json({ error: "boom", code: "x" }) };
  Object.keys(brokenReels).forEach((k) => { byCode["# broken: " + k] = { whole: brokenReels[k] }; });
  const answers = (m, songs) => {
    const r = byCode[m.code];
    if (m.type === "svg") return { whole: r && r.svg !== undefined ? r.svg : json({ error: "no svg", code: m.code }) };
    if (r) return r;
    if (m.code === reels.user.code && songs["mine.mp3"]) return { whole: reels.user.whole.split("0123456789ab").join(songs["mine.mp3"]) };
    return null;
  };
  const canvasPage = (more = {}) => page({ selftest: false, answers, frames: true, ...more });
  const last = (list) => list[list.length - 1];
  const labelOf = (p) => (p.downloadBtn.textContent === cfg.ui.save_svg ? "svg" : p.downloadBtn.textContent === cfg.ui.save_html ? "html" : p.downloadBtn.textContent);

  // 1. Each kind of Canvas reel reaches the player as check.js's copy (not
  //    the engine's object), with the label and the readout it should have.
  async function kinds() {
    const p = canvasPage();
    await sleep(50);
    const out = {};
    for (const name of ["still", "framed", "moving", "knob", "song", "screen"]) {
      const before = p.given.length;
      p.edit(reels[name].code);
      await wait();
      const g = p.given.slice(before);
      const r = last(g);
      out[name] = {
        given: g.map((x) => (x.error ? "error" : x.asobi === "canvas" ? (x.pending ? "pending" : "canvas") : "svg")),
        copy: !!r && r !== JSON.parse(reels[name].whole) && Object.keys(r).join(" ") === Object.keys(AsobiCheck.reel(JSON.parse(reels[name].whole))).join(" "),
        label: labelOf(p), readout: p.readout()
      };
    }
    // A motion of frames parts, from a picture on screen: its preview is held
    // back (the label says HTML, the readout waits), then its whole reel.
    const q = canvasPage();
    await sleep(50);
    q.edit(reels.still.code);
    await wait();
    const before = q.given.length;
    q.edit("# hold\n" + reels.framed.code); // the preview comes, the whole reel not (the pretend worker holds it)
    await wait();
    out.framedHeld = { given: q.given.length - before, label: labelOf(q), readout: q.readout() };
    result.kinds = out;
  }

  // 2. A Canvas reel the check refuses: the player gets only the error Reel
  //    that says "not shown", never the reel; Object.prototype stays as it was.
  async function refused() {
    const out = Object.create(null); // (one of the names is "__proto__")
    await Promise.all(Object.keys(brokenReels).map(async (k) => {
      const p = canvasPage();
      await sleep(50);
      p.edit(reels.still.code);
      await wait();
      const before = p.given.length;
      p.edit("# broken: " + k);
      await wait();
      // (the picture before stays the one saved)
      out[k] = { given: p.given.slice(before).map((x) => (x.error ? x.error : x.asobi || "svg")), label: labelOf(p) };
    }));
    result.refused = { reels: out, polluted: ({}).polluted !== undefined || Object.prototype.polluted !== undefined };
  }

  // 3. "Save SVG" of a still Canvas picture asks the engine for the SVG Reel
  //    of the same code ("Drawing the SVG..." meanwhile), once however often
  //    it is clicked, and saves only what AsobiSafeReel lets through.
  async function saveSvg() {
    const p = canvasPage();
    await sleep(50);
    p.edit(reels.still.code);
    await wait();
    const w = p.workers[0];
    const label = labelOf(p);
    p.downloadBtn.click();
    const statusNow = p.status();
    p.downloadBtn.click(); // a second click while it draws
    await sleep(60);
    const asked = w.got.filter((m) => m.type === "svg");
    const saved = { asked: asked.map((m) => ({ code: m.code, lang: m.lang, id: typeof m.id })), statusNow, label,
                    download: p.downloads[0] || null, status: p.status(), downloads: p.downloads.length };
    const bad = {};
    for (const kind of ["attack", "error"]) {
      const q = canvasPage();
      await sleep(50);
      q.edit("# svg " + kind + "\n" + reels.still.code);
      await wait();
      q.downloadBtn.click();
      await sleep(60);
      bad[kind] = { downloads: q.downloads.length, status: q.status() };
    }
    result.saveSvg = { saved, bad };
  }

  // 4. "Save HTML" of a Canvas reel: the site's player.js, check.js and
  //    paint.js (and screen.js with effects), in Reel.page's order, the reel
  //    as check.js let it through with its song inside; check.js passes the
  //    saved reel again.
  async function saveHtml() {
    const out = {};
    const read = (html) => {
      const bodies = [];
      html.replace(/<script>([\s\S]*?)<\/script>/g, (all, body) => { bodies.push(body); return all; });
      const call = last(bodies) || "";
      const at = call.indexOf(".update(");
      const reel = at < 0 ? null : JSON.parse(call.slice(at + 8, call.lastIndexOf(");")));
      return {
        scripts: bodies.slice(0, -1).map((b) => b.slice(0, 12)),
        closings: html.split("</script>").length - 1, openings: html.split("<script>").length - 1,
        rawClose: bodies.some((b) => /<\/script/i.test(b)), lt: /\\u003c/.test(call),
        reel: reel && { passes: passes(reel), keys: Object.keys(reel).join(" "), song: reel.song ? { id: reel.song.id, src: reel.song.src.slice(0, 22), volume: reel.song.volume } : null },
        blob: html.includes("blob:"), user: html.includes("user/"), start: html.slice(0, 16)
      };
    };
    await Promise.all(["moving", "screen", "song"].map(async (name) => {
      const p = canvasPage();
      await sleep(50);
      p.edit(reels[name].code);
      await wait();
      p.downloadBtn.click();
      await sleep(60);
      const d = p.downloads[0];
      out[name] = { filename: d && d.filename, mime: d && d.mime, ...(d ? read(d.content) : {}), fetched: p.fetched.slice().sort() };
    }));
    // A song chosen on the page, in a Canvas reel: it plays from its file
    // here, and the saved page has the file inside (no blob:, no user/).
    const p = canvasPage();
    await sleep(50);
    p.edit(reels.user.code.replace('play "mine.mp3"\n', ""));
    await wait();
    const file = p.file("mine.mp3", 3000, "audio/mpeg");
    p.choose([file]);
    await sleep(200);
    const playing = last(p.shown);
    p.downloadBtn.click();
    await sleep(60);
    const d = p.downloads[0];
    out.user = { filename: d && d.filename, code: p.editor.value, playing: playing && playing.song ? playing.song.src.split(":")[0] : null,
                 given: last(p.given).song.src.replace(/[0-9a-f]{12}$/, "ID"),
                 ...(d ? read(d.content) : {}), dataReads: p.dataReads.slice(), fetched: p.fetched.slice().sort(),
                 data: !!d && d.content.includes("data:audio/mpeg;base64," + Buffer.from(file.bytes()).toString("base64")) };
    result.saveHtml = out;
  }

  // 5. Songs: the reel keeps its src; the player asks mount's song option,
  //    which answers only the site's own and the ones chosen on this page.
  async function songs() {
    const p = canvasPage();
    await sleep(50);
    p.edit(reels.song.code);
    await wait();
    const kept = last(p.given).song;
    const file = p.file("mine.mp3", 3000, "audio/mpeg");
    p.choose([file]);
    await sleep(200);
    const id = p.songMessages(p.workers[0])[0].id;
    const ask = p.mounts[0].song;
    const srcs = ["assets/beat.wav", "assets/my-song_2.ogg", "assets/.hidden.wav", "assets/../x.wav", "assets/a/b.wav", "assets/",
                  "../assets/beat.wav", "/assets/beat.wav", "https://example.com/x.mp3", "javascript:alert(1)",
                  "data:audio/wav;base64,UklGRg==", "/song/" + id, "user/" + id, "user/aaaaaaaaaaaa", "user/" + id.toUpperCase(),
                  "user/" + id + "/", "", null, undefined, 42, "user/__proto__", "user/constructor"];
    result.songs = {
      kept, mountKeys: Object.keys(p.mounts[0]).sort(), id,
      answers: srcs.map((src) => { const u = ask(src); return [src === undefined ? "undefined" : src, u === null ? null : typeof u === "string" && u.startsWith("blob:") ? "blob" : u]; }),
      blobIsTheFile: p.blobs[ask("user/" + id)] === file
    };
  }

  // 6. The stage window: hello and here lead (player.lead with the page's
  //    channel); a Canvas reel goes as text without its song, with canvas
  //    and frames (1) for the stage; a bye with an id is not the stage's.
  async function stage() {
    const p = canvasPage({ stage: true });
    await sleep(50);
    p.stageHello();
    const afterHello = { leads: p.leads.length, types: p.posted.map((m) => m.type) };
    p.edit(reels.song.code);
    await wait();
    const reelMsgs = () => p.posted.filter((m) => m.type === "reel");
    const m = last(reelMsgs());
    const sent = JSON.parse(m.json);
    p.stageSays({ type: "here" });
    const afterHere = p.leads.length;
    p.edit(reels.framed.code);
    await wait();
    const framed = last(reelMsgs());
    p.stageSays({ type: "bye", id: "another-playground" });
    p.edit(reels.still.code);
    await wait();
    const afterLeadBye = reelMsgs().length;
    p.stageSays({ type: "bye" });
    p.edit(reels.moving.code);
    await wait();
    const afterStageBye = reelMsgs().length;
    result.stage = {
      afterHello, afterHere,
      reel: { canvas: m.canvas, frames: m.frames, fps: m.fps, parts: m.parts, seq: typeof m.seq, song: "song" in sent, passes: passes(sent),
              text: /"song":\{|blob:|user\//.test(m.json) },
      framed: { canvas: framed.canvas, frames: framed.frames, table: JSON.parse(reels.framed.whole).frames.length },
      reelsBeforeByes: afterLeadBye - 1, afterLeadBye, afterStageBye
    };
  }

  // 7. Screen effects: the first reel with "screen" brings screen.js in
  //    (import(), once, from the site's assets), and the player gets that
  //    reel again once it is here; the next reel with effects needs nothing.
  async function screen() {
    const p = canvasPage({ importScreen: true });
    await sleep(50);
    const before = p.given.length;
    p.edit(reels.screen.code);
    await sleep(400);
    const early = { imports: p.imports.slice(), given: p.given.length - before };
    await sleep(200);
    const g = p.given.slice(before);
    p.edit(reels.screen2.code);
    await wait();
    result.screen = { early, imports: p.imports.slice(), given: g.length, again: g[0] === g[1] && !!g[0].screen,
                      next: p.given.length - before - g.length, window: !!p.win.AsobiScreen };
  }

  // 8. The selftest marker and the first picture (built with the site): a
  //    Canvas reel is checked before it is shown, one that does not pass
  //    waits for Ruby. "Save SVG" before Ruby is here says Ruby is loading.
  async function firstPicture() {
    const p = canvasPage({ selftest: true });
    await sleep(50);
    p.edit(reels.still.code);
    await wait();
    const marker = p.marker();
    const pre = JSON.parse(reels.still.whole);
    const q = canvasPage({ prebuilt: pre });
    await sleep(2);
    q.downloadBtn.click();
    const early = { given: q.given.map((x) => x.asobi || x.error), copy: q.given[0] !== pre, label: labelOf(q), status: q.status() };
    const r = canvasPage({ prebuilt: JSON.parse(brokenReels["a song from ../assets"]) });
    await sleep(2);
    result.firstPicture = { marker, early, brokenGiven: r.given.length };
  }

  // 9. The playground's worker (ruby-worker.js) with a pretend engine: an
  //    svg request is not an edit. It never stops a whole Reel being made,
  //    waits for it, and is answered in the order it came.
  async function worker() {
    const workerSource = fs.readFileSync(path.join(assets, "ruby-worker.js"), "utf8");
    function startWorker() {
      const out = [], log = [];
      let waiting = null;
      const engine = {
        boot: () => Promise.resolve(),
        run: (code) => "whole:" + code,
        start: (code) => {
          log.push("start " + code);
          waiting = code.startsWith("motion") ? { code, left: 12 } : null;
          return { json: (waiting ? "preview:" : "whole:") + code, pending: !!waiting };
        },
        step: () => {
          if (!waiting) return { done: true, json: null };
          const end = Date.now() + 3;
          while (Date.now() < end) { /* work */ }
          if (--waiting.left > 0) return { done: false };
          const done = { done: true, json: "whole:" + waiting.code };
          waiting = null;
          return done;
        },
        drop: () => { log.push("drop"); waiting = null; },
        svg: (code, lang) => { log.push("svg " + code + " " + lang + (waiting ? " (while building)" : "")); return "svg:" + code; },
        offerSong: () => true
      };
      class QueuedChannel {
        constructor() {
          const self = this;
          this.port1 = { onmessage: null };
          this.port2 = { postMessage: (data) => setTimeout(() => self.port1.onmessage({ data }), 0) };
        }
      }
      const hash = Buffer.from(JSON.stringify({ api: "api.js", wasm: "ruby.wasm" })).toString("base64");
      const sandbox = { location: { hash: "#" + hash }, atob: (x) => Buffer.from(x, "base64").toString("binary"), MessageChannel: QueuedChannel,
                        importScripts: () => { sandbox.AsobiRubyEngine = engine; }, postMessage: (m) => out.push(m) };
      sandbox.self = sandbox;
      vm.createContext(sandbox);
      vm.runInContext(workerSource, sandbox);
      const send = (m) => setTimeout(() => sandbox.onmessage({ data: m }), 0);
      return { out, log, send };
    }
    const until = async (fn) => { const end = Date.now() + 3000; while (Date.now() < end && !fn()) await sleep(5); };
    const brief = (w) => w.out.filter((m) => !m.working && !m.type).map((m) => [m.id, m.pending ? "pending" : m.skipped ? "skipped" : m.json]);
    const out = {};
    {
      const w = startWorker();
      w.send({ type: "svg", id: 1, code: "still", lang: "ja" });
      await until(() => w.out.some((m) => m.id === 1));
      out.idle = { out: brief(w), log: w.log };
    }
    {
      const w = startWorker();
      w.send({ id: 1, code: "motion a", lang: "en", preview: true });
      await until(() => w.out.some((m) => m.id === 1 && m.working));
      w.send({ type: "svg", id: 2, code: "still", lang: "en" });
      await until(() => w.out.some((m) => m.id === 2));
      out.building = { out: brief(w), log: w.log };
    }
    {
      const w = startWorker();
      w.send({ id: 1, code: "motion a", lang: "en", preview: true });
      await until(() => w.out.some((m) => m.id === 1 && m.working));
      w.send({ type: "svg", id: 2, code: "still", lang: "en" });
      w.send({ id: 3, code: "motion b", lang: "en", preview: true });
      await until(() => w.out.some((m) => m.id === 3 && m.json && !m.pending));
      out.newer = { out: brief(w), log: w.log };
    }
    result.worker = out;
  }

  await Promise.all([kinds(), refused(), saveSvg(), saveHtml(), songs(), stage(), screen(), firstPicture(), worker()]);
  return result;
}

// ---- photos chosen on the page ------------------------------------------------
// Each scenario is a page of its own; they run side by side.
async function photoScenarios() {
  const still = JSON.parse(JSON.parse(fs.readFileSync(reelsFile, "utf8")).still);
  const result = { ui: cfg.ui };
  const last = (list) => list[list.length - 1];
  const answers = (m, songs, photos) => ({ whole: JSON.stringify(answer(m.code, songs, photos, still)) });
  const photoPage = async (more = {}) => { const p = page({ selftest: false, images: true, answers, ...more }); await sleep(50); return p; };
  const write = async (p, code) => { p.edit(code); await sleep(450); };
  const PHOTO = 3000; // bytes
  const photo = (p, name, size = PHOTO) => p.file(name, size, "");
  // The names a page's pretend worker was told, by id.
  const namesOf = (p) => Object.fromEntries(p.workers.flatMap((w) => p.photoMessages(w)).map((m) => [m.photo.id, m.name]));
  const shows = (p) => { const r = last(p.shown), names = namesOf(p); return r.error || (r.images || []).map((i) => names[i.id] || i.src); };

  // 1. Where a photo goes in the code: { code, then the files of each drop }.
  //    (Every pretend file of one size has the same bytes, so the sizes differ.)
  async function places() {
    const cases = {
      nothing: ["", ["cat.jpg"]],
      noImage: ["show circle", ["cat.jpg"]],
      sample: ['show image("marbles.jpg", 80).spin\n', ["cat.jpg"]],
      sampleTwice: ['a = image("marbles.jpg", 80)\nb = image "marbles.jpg"\nshow a + b.move(up: 90)\n', ["cat.jpg"]],
      samples: ['show image("marbles.jpg") + image("logo.svg")\n', ["cat.jpg", "dog.png"]],
      oneSampleLeft: ['show image("marbles.jpg") + image("logo.svg")\n', ["cat.jpg"], ["dog.png"]],
      another: ["show circle\n", ["cat.jpg"], ["dog.png"]],
      anotherOfTwo: ["show circle\n", ["cat.jpg"], ["dog.png", "sun.svg"]],
      noPlace: ['show image("cat.jpg") + image("dog.png")\n', ["cat.jpg", "dog.png"], ["sun.svg"]],
      gone: ['show image("mine.jpg", 80).spin\n', ["cat.jpg"]],
      goneByItsName: ['show image("mine.jpg", 80).spin\n', ["mine.jpg"]],
      goneFirst: ['show image("marbles.jpg") + image("mine.jpg")\n', ["cat.jpg"]],
      goneTwo: ['show image("one.jpg") + image("two.jpg")\n', ["cat.jpg", "dog.png"]],
      goneInAVariable: ['name = "mine.jpg" # "mine.jpg"\nshow image(name)\n', ["cat.jpg"]],
      goneWorkedOut: ['n = 2\nshow image("cat#{n}.jpg")\n', ["me.jpg"]],
      inAComment: ['# image("marbles.jpg") is nice\nshow circle\n', ["cat.jpg"]],
      inAText: ['show text("image")\n', ["cat.jpg"]],
      oddName: ["show circle\n", ['my "best" #{cat}.jpg']],
      folder: ["show circle\n", ["photos/cat.jpg"]]
    };
    result.places = {};
    await Promise.all(Object.entries(cases).map(async ([name, [code, ...drops]]) => {
      const p = await photoPage();
      await write(p, code);
      let size = PHOTO;
      for (const files of drops) { p.drop(files.map((f) => photo(p, f, size++))); await sleep(150); }
      result.places[name] = { code: p.editor.value, shows: shows(p), offered: p.photoMessages(p.workers[0]).map((m) => m.name), status: p.status() };
    }));
  }

  // 2. What reads a photo: a worker of its own, once per choice of files, that
  //    is stopped after. The worker that runs sketches hears of it before the
  //    run that shows it, and never gets a byte. Only the copy has an address.
  async function reading() {
    const p = await photoPage();
    await write(p, "show circle\n");
    const file = photo(p, "cat.jpg");
    p.choose([file, photo(p, "dog.png", 4000)]);
    const now = { status: p.status(), workers: p.workers.length };
    await sleep(200);
    const [main, reader] = p.workers, told = p.photoMessages(main);
    result.reading = {
      now, workers: p.workers.length, reader: { read: reader.read, ran: reader.got.length, stopped: reader.terminated }, stopped: main.terminated,
      told, order: main.got.map((m) => m.type || "run"),
      blobs: Object.values(p.blobs).map((b) => ({ type: b.type, copyOf: ["cat.jpg", "dog.png"][[PHOTO, 4000].findIndex((n) => Buffer.from(other(p.file("", n).bytes())).equals(b.bytes()))] })),
      address: p.mounts.map((m) => m.image("user/" + told[0].photo.id)), stranger: p.mounts[0].image("user/cccccccccccc"), shipped: p.mounts[0].image("assets/logo.svg"),
      notASong: p.mounts[0].song("user/" + told[0].photo.id)
    };
    // The same file again: the same address. A song starts no such worker.
    const blobs = Object.keys(p.blobs).length;
    p.choose([photo(p, "cat.jpg")]);
    await sleep(200);
    result.reading.again = { blobs: Object.keys(p.blobs).length - blobs, shows: shows(p) };
    // Another file with its name: it takes its place, and the code stays.
    p.choose([photo(p, "cat.jpg", 5000)]);
    await sleep(200);
    result.reading.sameName = { code: p.editor.value, shown: last(p.shown).images[0].id === last(p.photoMessages(main)).photo.id, other: last(p.shown).images[0].id !== told[0].photo.id };
    const workers = p.workers.length;
    p.choose([p.file("beat.mp3", 1000, "audio/mpeg")]);
    await sleep(200);
    result.reading.song = { workers: p.workers.length - workers, told: p.songMessages(main).map((m) => m.name) };
  }

  // 3. Chosen while Ruby is still on its way: it is fetched once, then read.
  async function early() {
    const p = page({ selftest: false, images: true, answers });
    p.edit("show circle\n");
    p.choose([photo(p, "cat.jpg")]);
    const now = p.workers.length;
    await sleep(300);
    result.early = { now, workers: p.workers.length, code: p.editor.value, shows: shows(p) };
  }

  // 4. A song and photos and a file no sketch can use, dropped together.
  async function together() {
    const p = await photoPage();
    await write(p, 'show image("marbles.jpg")\n');
    p.drop([p.file("notes.txt", 10, "text/plain"), p.file("tune.mp3", 1000, "audio/mpeg"), photo(p, "cat.jpg")]);
    await sleep(200);
    result.together = { code: p.editor.value, shows: shows(p), song: last(p.shown).song, status: p.status(), errors: p.shown.filter((r) => r.error).length };
  }

  // 5. Files the page cannot take: why, over the picture; the code stays, and the next picture shows again.
  async function refused() {
    const files = {
      kind: (p) => p.file("notes.txt", 10, "text/plain"), big: (p) => photo(p, "huge.jpg", cfg.photoLimit + 1),
      broken: (p) => photo(p, "broken.jpg"), gone: (p) => Object.assign(photo(p, "away.jpg"), { gone: true })
    };
    result.refused = { limit: cfg.photoLimit };
    await Promise.all(Object.entries(files).map(async ([name, file]) => {
      const p = await photoPage();
      await write(p, "show circle\n");
      p.choose([file(p)]);
      await sleep(200);
      const said = last(p.shown).error;
      const got = { error: said, status: p.status(), code: p.editor.value, reads: p.reads.length, workers: p.workers.length, offered: p.photoMessages(p.workers[0]).length };
      await write(p, "show circle # 2\n");
      result.refused[name] = { ...got, after: shows(p) };
    }));
  }

  // 6. A new worker (Ruby broke) is told every file before anything runs; so is Ruby on the page (file://).
  async function crash() {
    const p = await photoPage({ answers: (m, ...rest) => (m.code.startsWith("crash") ? null : answers(m, ...rest)) });
    await write(p, 'n = 2\nshow image("cat#{n}.jpg")\n');
    p.choose([photo(p, "me.jpg")]);
    await sleep(200);
    p.choose([p.file("tune.mp3", 1000, "audio/mpeg")]);
    await sleep(200);
    p.edit("crash a");
    await sleep(500);
    const fresh = p.workers[p.workers.length - 1];
    result.crash = { told: fresh.got.map((m) => (m.type || "run") + " " + (m.name || m.code)) };

    const q = page({ selftest: false, images: true, answers, failBootAfter: 0, protocol: "file:", pageEngine: true });
    await sleep(200);
    await write(q, 'show image("marbles.jpg")\n');
    q.choose([photo(q, "cat.jpg")]);
    await sleep(200);
    // (Both start the Ruby of the page's config, with what to change in its file.)
    result.starts = { worker: JSON.parse(Buffer.from(fresh.url.split("#")[1], "base64url")), onThePage: q.pageRuby.booted };
    result.crash.onThePage = { calls: q.pageRuby.calls.map((c) => c.replace(/:[0-9a-f]{12}$/, ":ID")), shows: last(q.shown).images.map((i) => i.src.replace(/[0-9a-f]{12}$/, "ID")) };
  }

  // 7. What leaves the page: the stage gets the copies by their ids next to the
  //    Reel; a saved page has them inside, and nothing of the tab's addresses.
  async function leaving() {
    const p = await photoPage({ stage: true });
    p.stageHello();
    await write(p, 'show image("marbles.jpg") + image("logo.svg")\n');
    p.choose([photo(p, "cat.jpg"), p.file("tune.mp3", 1000, "audio/mpeg")]);
    await sleep(200);
    const m = last(p.posted.filter((x) => x.type === "reel")), sent = JSON.parse(m.json), id = p.photoMessages(p.workers[0])[0].photo.id;
    const copy = Buffer.from(other(p.file("", PHOTO).bytes()));
    const label = p.downloadBtn.textContent === cfg.ui.save_html;
    p.downloadBtn.click();
    await sleep(100);
    const d = last(p.downloads), html = d ? d.content : "";
    const reel = JSON.parse(html.slice(html.lastIndexOf(".update(") + 8, html.lastIndexOf(");\n</script>")));
    result.leaving = {
      stage: { images: sent.images.map((i) => i.src.replace(id, "ID")), photos: Object.keys(m.photos).map((k) => k === id), copy: m.photos[id].bytes().equals(copy), type: m.photos[id].type,
               song: "song" in sent, text: /blob:|data:/.test(m.json) },
      html: { label, filename: d && d.filename, images: reel.images.map((i) => [i.src.split(",")[0], i.turn || 1]), song: reel.song.src.split(",")[0],
              copy: reel.images[0].src.split(",")[1] === copy.toString("base64"), original: html.includes(Buffer.from(p.file("", PHOTO).bytes()).toString("base64")),
              places: /blob:|user\//.test(html), fetched: p.fetched.filter((u) => /blob:|marbles|logo/.test(u)) }
    };
  }

  // 8. Long code, as a link may bring it: a file still finds its place at once (one after the other, for the time).
  async function long() {
    const many = (s) => s.repeat(Math.ceil(100_000 / s.length)), line = 'show image("cat.jpg")\n';
    const codes = { blanks: "show circle" + many(" ") + "x", quotes: `x = "'` + many(`\\"\\'`), play: "play" + many(" ") + "x", places: many('image "mine.jpg"\n') };
    result.long = {};
    for (const [name, code] of Object.entries(codes)) {
      const p = await photoPage({ answers: () => ({ whole: JSON.stringify(still) }) });
      await write(p, code);
      const began = performance.now();
      p.choose([photo(p, "cat.jpg"), p.file("tune.mp3", 1000, "audio/mpeg")]);
      while (p.editor.value === code && performance.now() - began < 30_000) await sleep(5);
      const right = 'play "tune.mp3"\n' + (name === "places" ? code.replaceAll("mine.jpg", "cat.jpg") : code + "\n" + line);
      result.long[name] = { right: p.editor.value === right, ms: Math.round(performance.now() - began) };
    }
  }

  await Promise.all([places(), reading(), early(), together(), refused(), crash(), leaving()]);
  await long();
  return result;
}

(async () => {
  if (mode === "canvas" || mode === "photos") { console.log(JSON.stringify(await (mode === "canvas" ? canvasScenarios() : photoScenarios()))); process.exit(0); }
  const result = { crashed: cfg.ui.crashed, ruby_failed: cfg.ui.ruby_failed, blocked: cfg.ui.blocked };

  // 1. Ruby breaks while running a sketch ({ id, fatal }): a new worker, a
  //    friendly message, the crashed code is not run again, the next edit runs.
  {
    const p = page({});
    await sleep(50);
    p.edit("crash a");
    await sleep(500);
    result.fatalThen = brief(p);
    p.edit("fine b");
    await sleep(500);
    result.fatalAfter = brief(p);
  }

  // Where the worker is started from.
  {
    const p = page({});
    await sleep(50);
    result.workerStart = p.workers[0].url.split("#")[0];
  }

  // 2. The worker itself breaks (an error event): the same.
  {
    const p = page({});
    await sleep(50);
    p.edit("error a");
    await sleep(500);
    p.edit("fine b");
    await sleep(500);
    result.error = brief(p);
  }

  // 3. A newer edit is waiting when Ruby breaks: it runs on the new worker.
  //    (Without ?selftest=1, which would run the code again anyway.)
  {
    const p = page({ selftest: false });
    await sleep(50);
    p.edit("hold a");
    await sleep(450);
    p.edit("fine b");                    // sent to the old worker, which is still busy with "hold a"
    await sleep(400);
    const old = p.workers[p.workers.length - 1];
    old.say({ id: old.held, fatal: "RuntimeError: unreachable" });
    await sleep(200);
    result.newest = brief(p);
    result.newest.last = p.shown[p.shown.length - 1];
  }

  // 4. The fresh worker cannot start: stop there, say so, no loop and no
  //    switch to the page engine.
  {
    const p = page({ failBootAfter: 1 });
    await sleep(50);
    p.edit("crash a");
    await sleep(500);
    p.edit("fine b");
    await sleep(500);
    result.bootFails = brief(p);
  }

  // 5. A sketch whose SVG is not asobi's own (it changed the SVG writer):
  //    the player gets an error Reel saying so, never those frames. Odd
  //    messages from the worker (not objects, an id of "__proto__") are
  //    ignored.
  {
    const p = page({});
    await sleep(50);
    p.edit("attack a");
    await sleep(500);
    result.attack = brief(p);
    result.attack.shown = p.shown.map((r) => (r.error ? { error: r.error, code: r.code, frames: r.frames || null } : { frames: r.frames }));
    result.attack.polluted = Object.prototype.previewed !== undefined;
    p.edit("fine b");
    await sleep(500);
    result.attack.after = p.marker();
  }

  // 6. Without the checker on the page, nothing from the engine is shown.
  {
    const p = page({ noChecker: true });
    await sleep(50);
    p.edit("fine b");
    await sleep(500);
    result.noChecker = brief(p);
    result.noChecker.frames = p.shown.filter((r) => r.frames).length;
  }

  // 7. On http/https a worker that cannot start does not lead to Ruby on
  //    the page (it could reach the whole page): three tries, then stop and
  //    say so. On
  //    file:// the page engine is still the fallback.
  {
    const p = page({ failBootAfter: 0, protocol: "https:" });
    await sleep(200);
    result.httpsNoWorker = brief(p);
    const f = page({ failBootAfter: 0, protocol: "file:" });
    await sleep(200);
    result.fileNoWorker = brief(f);
  }

  // 8. Saving: still picture -> asobi.svg; pending motion -> waits; moving /
  //    reacting / song picture -> standalone asobi.html with embedded player
  //    and song data URI, strictly from the checked Reel.
  {
    const p = page({ selftest: false });
    await sleep(50);
    p.edit("still a");
    await sleep(450);
    const stillLabel = p.downloadBtn.textContent;
    p.downloadBtn.click();

    p.edit("hold a");
    await sleep(450);
    const pendingLabel = p.downloadBtn.textContent;
    p.downloadBtn.click();
    const pendingStatus = p.status();
    const countWhilePending = p.downloads.length;

    const p2 = page({ selftest: false });
    await sleep(50);
    p2.edit("song a");
    await sleep(450);
    const dynamicLabel = p2.downloadBtn.textContent;
    p2.downloadBtn.click();
    await sleep(50);
    // An attack never overwrites onScreen, so saving stays safe.
    p2.edit("attack a");
    await sleep(450);
    p2.downloadBtn.click();
    await sleep(50);

    result.saving = {
      stillLabel, pendingLabel, pendingStatus, countWhilePending, dynamicLabel,
      waitToSave: cfg.ui.wait_to_save,
      saveSvg: cfg.ui.save_svg,
      saveHtml: cfg.ui.save_html,
      svgDownload: p.downloads[0],
      htmlDownload: p2.downloads[0],
      afterAttackDownload: p2.downloads[1],
      fetched: p2.fetched
    };
  }

  // 9. Songs chosen on the page: the code gets play "NAME", the worker is
  //    told the song before the run, the Reel's "user/<id>" plays from the
  //    file's blob: URL, the same file keeps its URL, asobi.html carries the
  //    song inside, a new worker after a crash is told every song first,
  //    and a link's "user/<id>" for a file never chosen plays nothing.
  // (9 to 14 are pages of their own, so they run side by side: see the end.)
  async function songsChosen() {
    const p = page({ selftest: false });
    await sleep(50);
    p.edit('require "asobi"\n\nshow circle\n');
    await sleep(450);
    const w0 = p.workers[0];

    p.choose([p.file("notes.txt", 10, "text/plain")]);
    await sleep(50);
    const notSong = { status: p.status(), told: p.songMessages(w0).length, read: p.reads.length, code: p.editor.value };

    const best = p.file('my "best" #{song}.mp3', 5000, "audio/mpeg");
    p.choose([best]);
    await sleep(150);
    const firstCode = p.editor.value;
    const told = w0.got.findIndex((m) => m.type === "song");
    const ranAfter = w0.got.findIndex((m) => m.code === firstCode);
    const playedBest = p.shown[p.shown.length - 1];
    const bestSrc = playedBest.song ? playedBest.song.src : null;
    const readyStatus = p.status();

    p.edit("play 'other.wav', volume: 0.5\nshow circle\n");
    await sleep(450);
    const copy = p.file("beat copy.wav", 3000, "audio/wav");
    p.choose([copy]);
    await sleep(150);
    const secondCode = p.editor.value;
    const copySrc = p.shown[p.shown.length - 1].song.src;
    const blobsBefore = Object.keys(p.blobs).length;
    p.choose([p.file("beat copy.wav", 3000, "audio/wav")]); // the same file again
    await sleep(150);
    const sameAgain = { blobs: Object.keys(p.blobs).length - blobsBefore, src: p.shown[p.shown.length - 1].song.src === copySrc };

    p.downloadBtn.click();
    await sleep(50);
    const html = p.downloads[p.downloads.length - 1];

    p.edit("crash a");
    await sleep(500);
    const w1 = p.workers[1];
    const replay = w1.got.map((m) => (m.type === "song" ? "song:" + m.name : "run:" + m.code));
    p.edit('play "my \\"best\\" \\#{song}.mp3"\nshow circle moving\n');
    await sleep(500);
    const again = p.shown[p.shown.length - 1];

    p.edit("spoof a");
    await sleep(450);
    const spoofed = p.shown[p.shown.length - 1];

    result.songs = {
      notSong,
      firstCode, songMessage: w0.got[told], expectedId: expectedId(5000, pattern), toldBeforeRun: told >= 0 && told < ranAfter,
      bestSrc, bestIsTheFile: p.blobs[bestSrc] === best, readyStatus,
      secondCode, copyIsBlob: /^blob:/.test(copySrc), sameAgain,
      html: { filename: html.filename, data: html.content.includes("data:audio/wav;base64," + Buffer.from(copy.bytes()).toString("base64")),
              blob: html.content.includes("blob:"), user: html.content.includes("user/") },
      fetchedBlob: p.fetched.some((u) => /^blob:/.test(u)), dataReads: p.dataReads.slice(),
      replay, againSrc: again.song ? again.song.src : null, againPending: !!again.pending, bestSrcNow: bestSrc,
      spoofed: { song: spoofed.song || null, frames: spoofed.frames ? spoofed.frames.length : 0 }
    };
  }

  // 10. The song's id is the same with the browser's SHA-256 and with the
  //     page's own (no crypto.subtle), and the same as Node's.
  async function songIds() {
    const MIB = 1024 * 1024;
    const sizes = [5000, 3 * MIB + 5];
    const idsOf = async (subtle) => {
      const p = page({ selftest: false, subtle });
      await sleep(50);
      p.edit("show circle\n");
      await sleep(450);
      for (const size of sizes) {
        p.choose([p.file("s" + size + ".mp3", size, "audio/mpeg")]);
        await sleep(400);
      }
      return p.songMessages(p.workers[0]).map((m) => m.id);
    };
    const [withSubtle, withoutSubtle] = await Promise.all([idsOf(true), idsOf(false)]);
    result.ids = { subtle: withSubtle, js: withoutSubtle, node: sizes.map((s) => expectedId(s, pattern)), sizes };
  }

  // 11. A long song: only its first and last MiB are read for the id, it
  //     plays, and saving refuses to put it inside the page (over 20 MB).
  async function longSong() {
    const p = page({ selftest: false });
    await sleep(50);
    p.edit("show circle\n");
    await sleep(450);
    const size = 21 * 1024 * 1024 + 7;
    p.choose([p.file("long mix.mp3", size, "audio/mpeg")]);
    await sleep(300);
    const reel = p.shown[p.shown.length - 1];
    const before = p.downloads.length;
    p.downloadBtn.click();
    await sleep(50);
    result.big = {
      size, reads: p.reads, id: p.songMessages(p.workers[0])[0].id, expected: expectedId(size, pattern),
      playing: !!(reel.song && /^blob:/.test(reel.song.src)),
      status: p.status(), saved: p.downloads.length - before, dataReads: p.dataReads.slice(), fetched: p.fetched.slice()
    };
  }

  // 12. Dropping files on the playground: a drag of text is left alone; a
  //     drag of files shows the drop frame, and the dropped song is chosen.
  async function dropping() {
    const p = page({ selftest: false });
    await sleep(50);
    p.edit("show circle\n");
    await sleep(450);
    const prevented = [];
    const ev = (type, types, files) => ({ type, dataTransfer: { types, files, dropEffect: "none" }, preventDefault: () => prevented.push(type) });
    p.playEl.dispatchEvent(ev("dragenter", ["text/plain"]));
    p.playEl.dispatchEvent(ev("dragover", ["text/plain"]));
    p.playEl.dispatchEvent(ev("drop", ["text/plain"]));
    const text = { dropping: p.playEl.classList.contains("dropping"), prevented: prevented.splice(0) };
    p.playEl.dispatchEvent(ev("dragenter", ["Files"]));
    p.playEl.dispatchEvent(ev("dragover", ["Files"]));
    const over = p.playEl.classList.contains("dropping");
    p.playEl.dispatchEvent(ev("drop", ["Files"], [p.file("dropped.ogg", 2000, "audio/ogg")]));
    await sleep(200);
    result.drop = { text, over, after: p.playEl.classList.contains("dropping"), prevented, code: p.editor.value,
                    told: p.songMessages(p.workers[0]).map((m) => m.name) };
  }

  // 13. Previews while something is on screen: neither the player nor the
  //     stage gets a motion's one-frame preview (the picture goes on until
  //     the whole Reel), an error before it goes away, saving waits, and
  //     the stage never gets a song. With nothing on screen yet, the
  //     preview shows at once.
  async function previews() {
    const p = page({ selftest: false, stage: true });
    await sleep(50);
    p.stageHello();
    p.edit("still a");
    await sleep(450);
    let mark = p.shown.length, postMark = p.posted.length;
    p.edit("moving b"); // preview, working, the whole Reel
    await sleep(450);
    const moving = {
      shown: p.shown.slice(mark).map((r) => ({ pending: !!r.pending, frames: r.frames ? r.frames.length : 0 })),
      reels: p.posted.slice(postMark).filter((m) => m.type === "reel").map((m) => JSON.parse(m.json).pending === true)
    };
    p.edit("bad c");
    await sleep(450);
    mark = p.shown.length; postMark = p.posted.length;
    p.edit("hold d"); // its preview comes, the whole Reel never does
    await sleep(450);
    const held = {
      shown: p.shown.slice(mark).map((r) => ({ pending: !!r.pending, error: r.error || null, frames: r.frames ? r.frames.length : 0 })),
      posted: p.posted.slice(postMark).map((m) => (m.type === "error" ? { type: m.type, error: m.error } : { type: m.type })),
      label: p.downloadBtn.textContent
    };
    p.downloadBtn.click();
    held.status = p.status();
    held.downloads = p.downloads.length;

    const q = page({ selftest: false, stage: true });
    await sleep(50);
    q.stageHello();
    q.edit("song a");
    await sleep(450);
    q.choose([q.file("mine.mp3", 1000, "audio/mpeg")]);
    await sleep(200);
    const reelTexts = q.posted.filter((m) => m.type === "reel").map((m) => m.json);

    const first = page({ selftest: false });
    await sleep(50);
    first.edit("hold x");
    await sleep(450);
    result.pending = {
      moving, held,
      stage: { reels: reelTexts.length, songs: reelTexts.filter((j) => /"song"|blob:|user\//.test(j)).length,
               playerSongs: q.shown.filter((r) => r.song).map((r) => r.song.src.split(":")[0]) },
      firstLoad: first.shown.map((r) => !!r.pending)
    };
  }

  // 14. On file:// (Ruby on the page): the song is offered to that engine,
  //     and again to the fresh one after a crash.
  async function onThePage() {
    const p = page({ selftest: false, failBootAfter: 0, protocol: "file:", pageEngine: true });
    await sleep(200);
    p.edit("show circle\n");
    await sleep(450);
    p.choose([p.file("page.mp3", 1000, "audio/mpeg")]);
    await sleep(200);
    const played = p.shown[p.shown.length - 1];
    p.edit("crash a");
    await sleep(450);
    result.pageEngine = { calls: p.pageRuby.calls.map((c) => c.replace(/:[0-9a-f]{12}$/, ":ID")), src: played.song ? played.song.src : null };
  }

  await Promise.all([songsChosen(), songIds(), longSong(), dropping(), previews(), onThePage()]);

  console.log(JSON.stringify(result));
  process.exit(0);
})();
