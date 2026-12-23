// Plays the Sonic Pi page's pads and beat (site/assets/sonic-pi.js) with a pretend page, clock and
// sound: node sonic-pi-check.js path/to/sonic-pi.js. Prints one JSON object, read by test/site_test.rb.
"use strict";
const fs = require("fs"), vm = require("vm");
const code = fs.readFileSync(process.argv[2], "utf8");

// A page of its own. sound: "runs" (after 100 ms), "never" (it stays suspended) or "none" (no Web Audio).
function page(sound) {
  let clock = 0, id = 0, timers = [], startedAt = null;
  const log = [], ctx = { state: "suspended", outputLatency: 0, destination: {} };
  const element = (name) => {
    const heard = {};
    return { textContent: "Play", offsetWidth: 1, classList: { add() {}, remove() {}, toggle() {} },
      getAttribute: (key) => (key === "data-osc" ? name : key === "data-stop" ? "Stop" : null),
      addEventListener: (type, fn) => { heard[type] = fn; },
      send: (type, event = {}) => heard[type](event) };
  };
  const pads = ["/kick", "/snare", "/hat"].map(element), button = element(), pic = element(), heard = {};
  pic._player = { osc: (m) => log.push(["seen", m.a, clock]) };
  const node = () => ({ gain: {}, connect() {} });
  function AudioContext() {
    Object.defineProperty(ctx, "currentTime", { get: () => (startedAt === null ? 0 : (clock - startedAt) / 1000) });
    ctx.createDynamicsCompressor = ctx.createGain = node;
    ctx.resume = () => ({ then: (ok) => { if (sound === "runs") later(() => { ctx.state = "running"; if (startedAt === null) startedAt = clock; ok(); }, 100); } });
    return ctx;
  }
  const later = (fn, ms, every) => { timers.push({ id: ++id, at: clock + Math.max(0, ms), fn, every }); return id; };
  const stop = (n) => { timers = timers.filter((t) => t.id !== n); };
  const world = {
    AsobiSite: {}, AsobiPlayer: { _internals: { synth: (c, out, when, o) => log.push(["heard", "/" + o.sound, startedAt + when * 1000]) } },
    performance: { now: () => clock }, setTimeout: later, clearTimeout: stop, clearInterval: stop, setInterval: (fn, ms) => later(fn, ms, ms),
    addEventListener: (type, fn) => { heard[type] = fn; },
    document: { hidden: false, addEventListener: (type, fn) => { heard[type] = fn; }, querySelectorAll: () => pads,
      querySelector: (what) => (what === "[data-beat]" ? button : pic) }
  };
  if (sound !== "none") world.AudioContext = AudioContext;
  world.window = world;
  vm.runInNewContext(code, world);
  const wait = (ms) => {
    const end = clock + ms;
    for (;;) {
      const next = timers.filter((t) => t.at <= end).sort((a, b) => a.at - b.at || a.id - b.id)[0];
      if (!next) break;
      clock = next.at;
      if (next.every) next.at += next.every; else stop(next.id);
      next.fn();
    }
    clock = end;
  };
  const take = (kind) => log.splice(0).filter((l) => l[0] === kind).map((l) => [l[1], Math.round(l[2])]);
  return { pads, button, wait, take, log, ctx, hide: () => { world.document.hidden = true; heard.visibilitychange(); } };
}

const mouse = { pointerType: "mouse", button: 0 }, out = {};
{
  const p = page("runs"), kick = p.pads[0];
  const hits = (act) => { act(); p.wait(600); return p.take("seen").length; };
  out.first = (() => { kick.send("pointerdown", mouse); kick.send("click", { detail: 1 }); p.wait(600); return p.log.splice(0).map((l) => [l[0], l[1], Math.round(l[2])]); })();
  out.mouse = hits(() => { kick.send("pointerdown", mouse); kick.send("click", { detail: 1 }); });
  out.finger = hits(() => { kick.send("pointerdown", { pointerType: "touch", button: 0 }); kick.send("click", { detail: 1 }); });
  out.key = hits(() => kick.send("click", { detail: 0 }));
  out.releasedElsewhere = hits(() => kick.send("pointerdown", mouse));
  out.keyAfterThat = hits(() => kick.send("click", { detail: 0 }));
  kick.send("pointerdown", mouse); p.wait(600); p.take("seen");
  out.fingerAfterThat = hits(() => { kick.send("pointerdown", { pointerType: "touch", button: 0 }); kick.send("click", { detail: 1 }); });
}
for (const sound of ["runs", "never", "none"]) {
  const p = page(sound);
  p.button.send("click"); p.wait(2600);
  const all = p.log.splice(0);
  out["beat_" + sound] = { label: p.button.textContent, seen: all.filter((l) => l[0] === "seen").map((l) => [l[1], Math.round(l[2])]), heard: all.filter((l) => l[0] === "heard").map((l) => [l[1], Math.round(l[2])]) };
  if (sound === "runs") { // the sound is taken away for a while (a phone call), and comes back
    p.ctx.state = "interrupted"; p.wait(1000);
    out.interrupted = { seen: p.log.filter((l) => l[0] === "seen").length, heard: p.log.filter((l) => l[0] === "heard").length }; p.log.length = 0;
    p.ctx.state = "running"; p.wait(1000);
    out.back = { seen: p.log.filter((l) => l[0] === "seen").length, heard: p.log.filter((l) => l[0] === "heard").length };
  }
  p.button.send("click"); p.log.length = 0; p.wait(1000);
  out["stopped_" + sound] = [p.button.textContent, p.log.length];
}
{
  const p = page("runs"); // on, off and on again before the sound has started: one beat, not two
  p.button.send("click"); p.button.send("click"); p.button.send("click"); p.wait(1100);
  out.quick = p.take("seen").filter((l) => l[0] === "/kick").length;
  p.hide(); p.wait(1000); out.hidden = [p.button.textContent, p.take("seen").length];
}
console.log(JSON.stringify(out));
