// The live view's page in headless Chrome, for test/live_send_test.rb, which runs the live view
// itself (Ruby) and hears the OSC that then arrives, and for test/notice_test.rb. The page is opened,
// and does what each line on the standard input says: a JSON list, answered with one line of JSON.
//
//   node test/web/send-check.mjs http://127.0.0.1:PORT/
//
//   ["click", x, y]  a press there, with no move before it (as a finger does), in parts (0 to 1) of the window
//   ["key", k]       a key down and up
//   ["eval", js]     what js is in the page
//   ["errors"]       what the page complained about so far
//   ["go", url]      another page in its place
//
// The first line it writes says that the picture is on screen. Exits 2 without Chrome.
import readline from "node:readline";
import { findChrome, launch } from "./chrome-lib.mjs";

const WIDTH = 800, HEIGHT = 600, url = process.argv[2];
if (!findChrome()) { console.error("Chrome not found (set CHROME=/path/to/chrome)"); process.exit(2); }
if (typeof WebSocket === "undefined") { console.error("this node has no WebSocket (Node 22 or later)"); process.exit(2); }

const chrome = await launch({ width: WIDTH, height: HEIGHT }), errors = [];
chrome.on((m) => {
  if (m.method === "Runtime.exceptionThrown") errors.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text);
  if (m.method === "Runtime.consoleAPICalled" && /error|warning/.test(m.params.type)) errors.push(JSON.stringify(m.params.args.map((a) => a.value ?? a.description)));
  if (m.method === "Log.entryAdded" && m.params.entry.level === "error") errors.push("log: " + m.params.entry.text);
});
await chrome.send("Log.enable");

const does = {
  async click(x, y) {
    const at = { x: Math.round(x * WIDTH), y: Math.round(y * HEIGHT), button: "left", clickCount: 1 };
    for (const type of ["mousePressed", "mouseReleased"]) await chrome.send("Input.dispatchMouseEvent", { type, ...at });
  },
  async key(k) {
    const p = { key: k, text: k, code: "Key" + k.toUpperCase(), windowsVirtualKeyCode: k.toUpperCase().charCodeAt(0) };
    for (const type of ["keyDown", "keyUp"]) await chrome.send("Input.dispatchKeyEvent", { type, ...p });
  },
  eval: (js) => chrome.evaluate(js),
  errors: () => errors,
  go: (to) => chrome.goto(to),
};
const answer = (v) => process.stdout.write(JSON.stringify(v ?? null) + "\n");

// What the page tells Ruby (POST /send), kept to look at.
await chrome.send("Page.addScriptToEvaluateOnNewDocument", { source: `window.__told = []; { const real = fetch;
  window.fetch = (to, o) => { if (to === "/send") __told.push(JSON.parse(o.body)); return real(to, o); }; }` });
await chrome.goto(url);
const drawn = `(() => { const c = document.querySelector("canvas.asobi-canvas"); return !!c && c.width > 0 && c.style.display !== "none"; })()`;
while (!(await chrome.evaluate(drawn))) await new Promise((r) => setTimeout(r, 50));
answer("ready");
for await (const line of readline.createInterface({ input: process.stdin })) {
  const [what, ...args] = JSON.parse(line);
  answer(await does[what](...args));
}
chrome.close();
process.exit(0);
