// when_hovered in headless Chrome (DESIGN.md section 18): a live view that is running, and its stage window
// (/stage, in a frame of the page), for test/hovered_test.rb, which hears the OSC that arrives meanwhile.
// The picture: five upright bars in a row, one react each, that play once when the pointer comes over them,
// and a dot that never stops, so that every frame is drawn.
//
//   node test/web/hovered-check.mjs http://127.0.0.1:PORT/
//
// The mouse runs over all five in one move of 400 pixels; it comes to the middle one, leaves, comes again
// and leaves; then a finger does the run. Prints { bars: [[left, right], ...], strum, again, touch, errors }.
// Each of the three is { flat, stage, sounds }: what played in either window, [react, when it began on the
// picture's clock, how long it was seen to play], and the sounds of the page by react. Nothing waits a set
// time: each step waits for what the picture draws. Exits 2 without Chrome.
import { findChrome, launch } from "./chrome-lib.mjs";

const WIDTH = 800, HEIGHT = 600, LONG = 400, middle = HEIGHT / 2, url = process.argv[2];
if (!findChrome()) { console.error("Chrome not found (set CHROME=/path/to/chrome)"); process.exit(2); }
if (typeof WebSocket === "undefined") { console.error("this node has no WebSocket (Node 22 or later)"); process.exit(2); }

let chrome, ev; // (see open)
const errors = [];
const fail = (why) => { chrome.close(); console.error(why, ...errors); process.exit(1); };
// Asks the page until it says so; false when it does not within +ms+.
const says = async (js, ms) => {
  for (const end = performance.now() + ms; !(await ev(js)); await new Promise((r) => setTimeout(r, 20))) if (performance.now() > end) return false;
  return true;
};
const until = async (what, js) => { if (!(await says(js, 60_000))) fail(`waited in vain: ${what}, seen: ${await seen()}`); };
// For a wait in vain, of the page and its stage window: the frames drawn, the moment of the last, how many ms
// after the page the window began, is it hidden, is it loaded?
const seen = () => ev(`JSON.stringify([window, window.__stage].map((w) => w && [w.__frames, w.__now,
  Math.round(w.performance.timeOrigin - performance.timeOrigin), w.document.hidden, w.document.readyState]))`).catch(String);

// Before the page's scripts, in both windows: the picture on screen, its last moment, and each play as it
// is drawn. (A drive that goes up from 0, or falls back: it begins.)
const HOOK = `{
  let real, before = [];
  Object.assign(window, { __frames: 0, __plays: [], __now: 0, __rests: true });
  const drawn = ({ t, drive }) => {
    __frames++; __now = t; __rests = !drive.some((v) => v > 0);
    drive.forEach((v, i) => {
      if (v > 0 && !(v >= before[i] && before[i] > 0)) __plays.push([i, +(t - v).toFixed(4), 0]);
      if (v > 0) __plays.findLast((p) => p[0] === i)[2] = +v.toFixed(4);
    });
    before = [...drive];
  };
  Object.defineProperty(window, "AsobiPaint", { configurable: true, get: () => real, set(v) {
    real = { ...v, prepare(reel) {
      const pic = window.__pic = v.prepare(reel), draw = pic.draw;
      pic.draw = function (ctx, w, h, o) { if (ctx.canvas.isConnected) drawn(o); return draw.call(this, ctx, w, h, o); };
      return pic;
    } };
  } });
}`;

// A new Chrome with the live view, and then its stage window; false when that does not follow in time. It
// follows once both draw the same moment (its own clock began later).
const open = async () => {
  chrome = await launch({ width: WIDTH, height: HEIGHT, extraArgs: ["--disable-audio-output"] }); // its sounds are counted, not heard (CI has no sound card)
  ev = chrome.evaluate;
  chrome.on((m) => {
    if (m.method === "Runtime.exceptionThrown") errors.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text);
    if (m.method === "Runtime.consoleAPICalled" && /error|warning/.test(m.params.type)) errors.push(JSON.stringify(m.params.args.map((a) => a.value ?? a.description)));
    if (m.method === "Log.entryAdded" && m.params.entry.level === "error") errors.push("log: " + m.params.entry.text);
  });
  await chrome.send("Log.enable");
  await chrome.send("Page.addScriptToEvaluateOnNewDocument", { source: HOOK });
  await chrome.goto(url);
  await until("the picture", "__now > 0.3"); // (so the clock of the next window begins that much later)
  await ev(`{ const f = document.createElement("iframe"); f.src = "/stage";
    f.style.cssText = "position:fixed;right:0;bottom:0;width:200px;height:150px;border:0;pointer-events:none";
    document.body.append(f); window.__stage = f.contentWindow; 0; }`);
  return says("__stage.__frames > 5 && Math.abs(performance.timeOrigin - __stage.performance.timeOrigin) > 100 && Math.abs(__now - __stage.__now) < 0.05", 30_000);
};
// It takes 2 seconds or so, but one of GitHub's machines waited a minute in vain (2026-12-26), and why was
// not found. So it is tried again in a new Chrome, and never in silence: the test prints what was seen.
for (let tries = 1; !(await open()); tries++) {
  const why = `the stage window does not follow, seen: ${await seen()}`;
  if (tries === 3) fail(why);
  console.error("tried again:", why, ...errors.splice(0));
  chrome.close();
}

// Where each bar is, from left to right, halfway down the window.
const bars = await ev(`(() => { const c = document.querySelector("canvas.asobi-canvas"), b = c.getBoundingClientRect(), at = [];
  for (let x = 0; x < innerWidth; x++) for (const i of __pic.hit((x - b.left) * c.width / b.width, (${middle} - b.top) * c.height / b.height)) (at[i] = at[i] || []).push(x);
  return at.map((xs) => [xs[0], xs.at(-1)]); })()`);
if (bars.length !== 5 || bars[4][1] - bars[0][0] >= LONG) fail("no five bars within one move: " + JSON.stringify(bars));
const from = Math.round((bars[0][0] + bars[4][1] - LONG) / 2), on = Math.round((bars[2][0] + bars[2][1]) / 2), beside = Math.round((bars[2][1] + bars[3][0]) / 2);

const mouse = (type, x, y = middle) => chrome.send("Input.dispatchMouseEvent", { type, x, y, ...(type === "mouseMoved" ? {} : { button: "left", clickCount: 1 }) });
const finger = (type, x) => chrome.send("Input.dispatchTouchEvent", { type, touchPoints: x === undefined ? [] : [{ x, y: middle }] });
const frames = () => ev("__frames + 3").then((to) => until("three more frames", `__frames >= ${to}`));
const around = async (a, b) => { for (const [x, y] of [[a, HEIGHT - 20], [b, HEIGHT - 20], [b, middle]]) { await mouse("mouseMoved", x, y); await frames(); } }; // below the bars
const began = (n) => until(`${n} begin in both windows`, `[window, __stage].every((w) => w.__plays.length >= ${n})`);
let sounded = 0;
const over = async () => { // once all is at rest: what played since the last time
  await until("the end of all", "[window, __stage].every((w) => w.__rests)");
  const [flat, stage, played] = await ev("[__plays.splice(0), __stage.__plays.splice(0), AsobiPlayer._internals.sound().played.map((p) => p.part)]");
  const sounds = {};
  for (const i of played.slice(sounded)) sounds[i] = (sounds[i] || 0) + 1;
  sounded = played.length;
  return { flat, stage, sounds };
};
const out = { bars };

// A click beside them (a page makes sound only after one), then over all five in one move.
await mouse("mouseMoved", from);
await mouse("mousePressed", from); await mouse("mouseReleased", from);
await frames();
await mouse("mouseMoved", from + LONG);
await began(5);
out.strum = await over();

// Onto the middle one and off: it goes on. On again while it plays: from the start. Off: to its end.
await around(from + LONG, beside);
await mouse("mouseMoved", on);
await began(1);
await mouse("mouseMoved", beside);
await until("it goes on", "__plays[0][2] > 0.4");
await mouse("mouseMoved", on);
await began(2);
await mouse("mouseMoved", beside);
await frames();
out.again = await over();

// A finger: down beside the first, over all five in one move, lifted.
await around(beside, from);
await finger("touchStart", from); await frames();
await finger("touchMove", from + LONG);
await began(5);
await finger("touchEnd");
out.touch = await over();

process.stdout.write(JSON.stringify({ ...out, errors }));
chrome.close();
process.exit(0);
