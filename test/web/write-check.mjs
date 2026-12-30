// The live view's page in headless Chrome, for test/live_write_page_test.rb, which runs the live
// view itself (Ruby) and watches the file: writing over the picture (lib/asobi/web/write.js); and
// for test/midi_page_test.rb. The page is opened, and does what each line on the standard input says: a JSON list, answered with
// one line of JSON.
//
//   node test/web/write-check.mjs http://127.0.0.1:PORT/#KEY [WIDTH HEIGHT LANGUAGE]
//
//   ["key", k, modifiers]  a key down and up ("a", "Enter" ...); of "alt ctrl meta shift"
//   ["type", text]         text, a key at a time
//   ["compose", text]      Japanese input: text as it stands before its Enter, and then that Enter
//   ["commit", text]       ... and done
//   ["move", x, y]         the mouse, to there (pixels of the window)
//   ["click", x, y]        moved there and pressed
//   ["wheel", x, y, dy]    turned there
//   ["eval", js]           what js is in the page (promises are waited for)
//   ["until", js]          waits until js is true; false after 20 s
//   ["errors"]             what the page complained about so far
//   ["go", url]            another page in its place
//   ["allow", what, ...]   the pages of this server may use it from now on, as when someone says yes ("midi"
//                          and "midiSysex": Chrome asks for both, also when a page wants no SysEx)
//   ["shot", file]         a picture of the window
//   ["sleep", ms]
//
// The first line it writes says that the picture is on screen. Exits 2 without Chrome.
import fs from "node:fs";
import readline from "node:readline";
import { findChrome, launch } from "./chrome-lib.mjs";

const [url, width = 1280, height = 800, language = "en-US"] = process.argv.slice(2);
if (!findChrome()) { console.error("Chrome not found (set CHROME=/path/to/chrome)"); process.exit(2); }
if (typeof WebSocket === "undefined") { console.error("this node has no WebSocket (Node 22 or later)"); process.exit(2); }

const profileIn = process.env.ASOBI_CHROME_PROFILES;
const chrome = await launch({ width: +width, height: +height, extraArgs: [`--lang=${language}`, "--enable-unsafe-swiftshader"], ...(profileIn && { profileIn }) });
const errors = [];
chrome.on((m) => {
  if (m.method === "Runtime.exceptionThrown") errors.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text);
  if (m.method === "Runtime.consoleAPICalled" && /error|warning/.test(m.params.type)) errors.push(JSON.stringify(m.params.args.map((a) => a.value ?? a.description)));
  if (m.method === "Log.entryAdded" && m.params.entry.level === "error") errors.push("log: " + m.params.entry.text);
});
await chrome.send("Log.enable");
await chrome.send("Emulation.setLocaleOverride", { locale: language }).catch(() => {});
await chrome.send("Page.addScriptToEvaluateOnNewDocument", { source: `Object.defineProperty(navigator, "language", { get: () => ${JSON.stringify(language)} });` });

// The page's player as __player, and what it shows (not its code) as __shown.
await chrome.send("Page.addScriptToEvaluateOnNewDocument", { source: `(() => {
  let whole;
  Object.defineProperty(window, "AsobiPlayer", { configurable: true, get: () => whole, set(v) {
    const mount = v.mount;
    whole = Object.assign(v, { mount(...a) {
      const player = window.__player = mount(...a), update = player.update;
      player.update = (reel) => { const r = update(reel); window.__shown = JSON.stringify({ ...r, code: 0 }); return r; };
      return player;
    } });
  } });
})()` });

// Whether the code was seen to fade as the page opened, as __faded.
await chrome.send("Page.addScriptToEvaluateOnNewDocument", { source: `window.__faded = false;
  document.addEventListener("transitionrun", (e) => { if (e.propertyName === "opacity" && e.target.matches(".write")) __faded = true; });` });

const BITS = { alt: 1, ctrl: 2, meta: 4, shift: 8 };
const CODES = { Enter: 13, Escape: 27, Tab: 9, Backspace: 8, ArrowLeft: 37, ArrowUp: 38, ArrowRight: 39, ArrowDown: 40, Home: 36, End: 35, " ": 32 };
// (The commands a Mac's Chrome makes of its shortcuts are not made for keys sent like this.)
const COMMANDS = { z: ["undo"], a: ["selectAll"] };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const mouse = (type, x, y, more = {}) => chrome.send("Input.dispatchMouseEvent", { type, x, y, ...more });

async function key(k, held = "", again = 0) { // again: how often it repeats, held down
  const modifiers = held.split(" ").reduce((all, name) => all | (BITS[name] || 0), 0), plain = !(modifiers & 7);
  const code = CODES[k] || (/[a-z0-9]/i.test(k) ? k.toUpperCase().charCodeAt(0) : 0), text = !plain ? "" : k === "Enter" ? "\r" : k.length === 1 ? k : "";
  const p = { key: k, code: k.length === 1 && /[a-z]/i.test(k) ? "Key" + k.toUpperCase() : k, windowsVirtualKeyCode: code, modifiers };
  await chrome.send("Input.dispatchKeyEvent", { type: text ? "keyDown" : "rawKeyDown", ...p, ...(text && { text }), commands: modifiers & 6 ? COMMANDS[k] || [] : [] });
  while (again-- > 0) await chrome.send("Input.dispatchKeyEvent", { type: text ? "keyDown" : "rawKeyDown", ...p, ...(text && { text }), autoRepeat: true });
  await chrome.send("Input.dispatchKeyEvent", { type: "keyUp", ...p });
}

const does = {
  key,
  async type(text) { for (const c of text) await key(c === "\n" ? "Enter" : c); },
  async compose(text) {
    await chrome.send("Input.imeSetComposition", { text, selectionStart: text.length, selectionEnd: text.length });
    await chrome.send("Input.dispatchKeyEvent", { type: "rawKeyDown", key: "Enter", code: "Enter", windowsVirtualKeyCode: 229 });
  },
  commit: (text) => chrome.send("Input.insertText", { text }),
  move: (x, y) => mouse("mouseMoved", x, y),
  async click(x, y) {
    await mouse("mouseMoved", x, y);
    for (const type of ["mousePressed", "mouseReleased"]) await mouse(type, x, y, { button: "left", clickCount: 1 });
  },
  wheel: (x, y, deltaY) => mouse("mouseWheel", x, y, { deltaX: 0, deltaY }),
  eval: (js) => chrome.evaluate(js),
  async until(js) {
    for (const end = Date.now() + 20_000; Date.now() < end; await sleep(20)) if (await chrome.evaluate(js)) return true;
    return false;
  },
  errors: () => errors,
  go: (to) => chrome.goto(to),
  allow: (...what) => chrome.send("Browser.grantPermissions", { origin: new URL(url).origin, permissions: what }),
  async shot(file) {
    const { data } = await chrome.send("Page.captureScreenshot", { format: "png" });
    fs.writeFileSync(file, Buffer.from(data, "base64"));
  },
  sleep,
};
const answer = (v) => process.stdout.write(JSON.stringify(v ?? null) + "\n");

await chrome.goto(url);
await chrome.send("Page.bringToFront"); // (or full screen is refused)
await does.until(`(() => { const c = document.querySelector("canvas.asobi-canvas"); return !!c && c.width > 0 && c.style.display !== "none"; })()`);
answer("ready");
for await (const line of readline.createInterface({ input: process.stdin })) {
  const [what, ...args] = JSON.parse(line);
  let said;
  try { said = await does[what](...args); } catch (e) { said = { failed: String(e) }; }
  answer(said);
}
chrome.close();
process.exit(0);
