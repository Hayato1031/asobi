// Checks the playground worker's messages (site/playground/ruby-worker.js)
// with a pretend Ruby engine, in plain Node (no browser, no ruby.wasm).
//
//   node test/web/worker-check.js _site/assets/VERSION/ruby-worker.js
//
// Prints a JSON object: for each scenario, the messages the worker sent.
// test/site_test.rb and test/playground_test.rb run it and check the answers.
"use strict";
const fs = require("fs");
const vm = require("vm");

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const source = fs.readFileSync(process.argv[2], "utf8");

// A pretend engine. A motion ("motion ..." code) needs 20 slices of step,
// each about 5 ms of work.
// "broken ..." throws on its second slice, as a crashed ruby.wasm would.
// order: every start, offerSong and offerPhoto, in the order the engine got them.
// booted: what boot was given.
// A picture file named "crash..." breaks it, one named "bad..." cannot be read.
function fakeEngine(log, order, booted) {
  let waiting = null;
  return {
    boot: (...given) => { booted.push(...given.map((g) => (typeof g === "function" ? "a function" : g))); return Promise.resolve(); },
    run: (code) => "whole:" + code,
    start: (code) => {
      order.push("start " + code);
      waiting = code.startsWith("motion") || code.startsWith("broken") ? { code, left: 20, slices: 0 } : null;
      return { json: (waiting ? "preview:" : "whole:") + code, pending: !!waiting };
    },
    offerSong: (name, id) => { order.push("song " + name + " " + id); return true; },
    offerPhoto: (name, photo) => { order.push("photo " + name + " " + photo.id); return true; },
    readPhoto: (name, bytes, lang) => {
      if (name.startsWith("crash")) throw new Error("RuntimeError: unreachable");
      return name.startsWith("bad") ? { error: "no picture " + lang } : { id: "0123456789ab", bytes: bytes.map((b) => b + 1) };
    },
    step: (seconds) => {
      log.push("step " + seconds);
      if (!waiting) return { done: true, json: null };
      const end = Date.now() + 5;
      while (Date.now() < end) { /* work */ }
      waiting.slices++;
      if (waiting.code.startsWith("broken") && waiting.slices === 2) throw new Error("RuntimeError: unreachable");
      if (--waiting.left > 0) return { done: false };
      const json = "whole:" + waiting.code;
      waiting = null;
      return { done: true, json };
    },
    drop: () => { log.push("drop"); waiting = null; }
  };
}

// Like a browser's MessageChannel: a message posted to it queues behind the
// messages already waiting (here: timers that were set earlier).
class QueuedChannel {
  constructor() {
    const self = this;
    this.port1 = { onmessage: null };
    this.port2 = { postMessage: (data) => setTimeout(() => self.port1.onmessage({ data }), 0) };
  }
}

// more: what else there is in the worker.
function startWorker({ progress = false, more = {} } = {}) {
  const out = [];
  const log = [];
  const order = [];
  const imports = [];
  const booted = [];
  const hash = Buffer.from(JSON.stringify({ api: "api.js", wasm: "ruby.wasm", patch: { at: 1, was: "00", now: "01" }, progress })).toString("base64").replace(/=+$/, "");
  const sandbox = {
    ...more,
    location: { hash: "#" + hash },
    atob: (s) => Buffer.from(s, "base64").toString("binary"),
    MessageChannel: QueuedChannel,
    importScripts: (...names) => { imports.push(names); sandbox.AsobiRubyEngine = fakeEngine(log, order, booted); },
    postMessage: (m, moved) => { if (m.photo) m = { ...m, moved: (moved || []).length, photo: { ...m.photo, bytes: m.photo.bytes && [...m.photo.bytes] } }; out.push(m); }
  };
  sandbox.self = sandbox;
  vm.createContext(sandbox);
  vm.runInContext(source, sandbox);
  // Messages arrive as their own tasks, like in a real worker (which goes on
  // hearing them when the name onmessage is gone).
  const hear = sandbox.onmessage, send = (m) => setTimeout(() => hear({ data: m }), 0);
  return { out, log, order, send, imports, booted, sandbox };
}

async function until(fn, ms = 2000) {
  const end = Date.now() + ms;
  while (Date.now() < end) { if (fn()) return true; await sleep(5); }
  return false;
}

(async () => {
  const result = {};

  // 1. A motion: preview, "working" between slices, then the whole Reel.
  {
    const w = startWorker();
    w.send({ id: 1, code: "motion a", lang: "en", preview: true });
    await until(() => w.out.some((m) => m.id === 1 && m.json && !m.pending));
    w.send({ id: 2, code: "still", lang: "en", preview: true });
    await until(() => w.out.some((m) => m.id === 2));
    result.whole = { out: w.out, log: w.log };
  }

  // 2. A newer edit while the whole Reel is being made: the old build stops
  //    (dropped, answered skipped) before the newer one starts.
  {
    const w = startWorker();
    w.send({ id: 1, code: "motion a", lang: "en", preview: true });
    await until(() => w.out.filter((m) => m.id === 1 && m.working).length >= 1);
    w.send({ id: 2, code: "motion b", lang: "en", preview: true });
    await until(() => w.out.some((m) => m.id === 2 && m.json && !m.pending));
    result.newer = { out: w.out, log: w.log };
  }

  // 3. The engine fails halfway through a build: { id, fatal }.
  {
    const w = startWorker();
    w.send({ id: 1, code: "broken a", lang: "en", preview: true });
    await until(() => w.out.some((m) => m.fatal));
    await sleep(30);
    result.fatal = { out: w.out, log: w.log };
  }

  // 4. What the worker loads: the pinned CDN file and the site's own two
  //    scripts. And what it starts the engine with: where Ruby is, what to
  //    change in it, and, only when the page asked for it, whom to tell how
  //    much has come.
  result.imports = startWorker().imports;
  result.booted = [false, true].map((progress) => startWorker({ progress }).booted);

  // 5. A song chosen on the page ({ type: "song" }) is offered before the
  //    run sent after it, and gets no answer.
  {
    const w = startWorker();
    w.send({ type: "song", name: "my.mp3", id: "0123456789ab" });
    w.send({ id: 1, code: "still", lang: "en", preview: true });
    await until(() => w.out.some((m) => m.id === 1));
    result.song = { order: w.order, out: w.out };
  }

  // 6. A song offered while a motion's whole Reel is being made does not
  //    stop that build.
  {
    const w = startWorker();
    w.send({ id: 1, code: "motion a", lang: "en", preview: true });
    await until(() => w.out.some((m) => m.id === 1 && m.working));
    w.send({ type: "song", name: "b.mp3", id: "bbbbbbbbbbbb" });
    await until(() => w.out.some((m) => m.id === 1 && m.json && !m.pending));
    result.songWhileBuilding = { order: w.order, log: w.log, out: w.out.filter((m) => !m.working && !m.type) };
  }

  // 7. A photo is offered like a song; reading one is answered with its copy,
  //    whose bytes move out of the worker, or with why there is none.
  {
    const w = startWorker();
    w.send({ type: "photo", name: "cat.jpg", photo: { id: "0123456789ab" } });
    w.send({ id: 1, code: "still", lang: "en", preview: true });
    await until(() => w.out.some((m) => m.id === 1));
    const r = startWorker();
    ["cat.jpg", "bad.jpg", "crash.jpg"].forEach((name, i) => r.send({ type: "read", id: i + 1, name, bytes: Uint8Array.of(1, 2, 3), lang: "ja" }));
    await until(() => r.out.some((m) => m.fatal));
    result.photo = { order: w.order, out: w.out, read: r.out.filter((m) => m.type !== "ready"), ran: r.order };
  }

  // 8. What is left for a sketch to reach once Ruby is there, also of what
  //    nobody knew when this was written (in a browser: reach-check.mjs).
  {
    const w = startWorker({ more: { fetch: () => {}, BroadcastChannel: class {}, networkOfTomorrow: () => {}, crypto: {} } });
    const before = Object.keys(w.sandbox);
    await until(() => w.out.some((m) => m.type === "ready"));
    result.reach = { gone: before.filter((name) => !(name in w.sandbox)), left: Object.keys(w.sandbox) };
  }

  console.log(JSON.stringify(result));
  process.exit(0);
})();
