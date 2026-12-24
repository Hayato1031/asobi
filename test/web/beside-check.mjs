// Undo, and the picture kept beside, on the playground (site/assets/playground.js)
// in headless Chrome:
//
//   node test/web/beside-check.mjs _site answers.json
//
// Serves the built site with its own Content-Security-Policy, and a pretend
// ruby-worker.js (no ruby.wasm, no network) that answers each code from
// answers.json: { code: JSON of its Reel }. CODES (in the environment) names
// the codes. Prints what the page showed as JSON; test/beside_test.rb checks it.
// Exits with 2 when there is no Chrome (chrome-lib.mjs).
import fs from "node:fs";
import http from "node:http";
import path from "node:path";
import { launch } from "./chrome-lib.mjs";

const [dir, answersFile] = process.argv.slice(2);
const answers = fs.readFileSync(answersFile, "utf8"), codes = JSON.parse(process.env.CODES);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const csp = fs.readFileSync(path.join(dir, "_headers"), "utf8").match(/Content-Security-Policy: (.*)/)[1];
const TYPES = { ".html": "text/html; charset=utf-8", ".js": "text/javascript", ".css": "text/css", ".svg": "image/svg+xml", ".png": "image/png" };
const WORKER = `const answers = ${answers}; postMessage({ type: "ready" });
  onmessage = (e) => { if (answers[e.data.code]) postMessage({ id: e.data.id, json: answers[e.data.code] }); };`;
const server = http.createServer((q, r) => {
  const { pathname } = new URL(q.url, "http://x");
  const send = (status, type, body) => { r.writeHead(status, { "Content-Type": type, "Content-Security-Policy": csp }); r.end(body); };
  if (/^\/assets\/[0-9a-f]{12}\/ruby-worker\.js$/.test(pathname)) { send(200, "text/javascript", WORKER); return; }
  const file = [pathname, pathname + ".html"].map((p) => path.join(dir, p)).find((p) => fs.existsSync(p) && fs.statSync(p).isFile());
  if (!file) { send(404, "text/html", "not found"); return; }
  send(200, TYPES[path.extname(file)] || "application/octet-stream", fs.readFileSync(file));
});
await new Promise((ok) => server.listen(0, "127.0.0.1", ok));
const base = `http://127.0.0.1:${server.address().port}`;

const c = await launch();
const errors = [];
c.on((m) => { if (m.method === "Runtime.exceptionThrown") errors.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text); });
const hash = (code) => "#code=" + Buffer.from(code).toString("base64url");
const until = async (what) => {
  for (let i = 0; i < 200; i++) { if (await c.evaluate(what).catch(() => false)) return; await sleep(50); }
  throw new Error("never: " + what + " at " + await c.evaluate("location.href") + "\n" + JSON.stringify(await look()) + "\n" + new Error().stack);
};
// The page's own helpers, there on every page. colour: what is in the middle of a picture.
await c.send("Page.addScriptToEvaluateOnNewDocument", { source: `
  const by = (id) => document.getElementById(id), seen = (id) => by(id).getClientRects().length > 0;
  const canvas = (box) => document.querySelector(box + " canvas.asobi-canvas");
  const colour = (box) => { const k = canvas(box); if (!k || !k.getClientRects().length || !k.width) return null;
    const [r, g, b] = k.getContext("2d").getImageData(k.width >> 1, k.height >> 1, 1, 1).data; return r > 200 && g < 60 ? "red" : b > 200 && r < 60 ? "blue" : r > 200 ? "white" : "other"; };
  const both = () => colour("#stage") + " " + colour("#beside-stage");
  const knobs = () => ["#stage", "#beside-stage"].map((box) => +document.querySelector(box + " .asobi-knobs input").value);
  const write = (code) => { const e = by("code"); e.focus(); e.select(); document.execCommand("insertText", false, code); };
  const message = () => { const e = document.querySelector("#stage .asobi-error.asobi-on"); return e ? e.textContent : null; };` });
const names = Object.fromEntries(Object.entries(codes).map(([name, code]) => [code, name]));
const look = () => c.evaluate(`({ code: by("code").value, pictures: both(), undo: seen("undo"), keep: seen("keep"), beside: seen("beside"), error: message(), hash: location.hash })`)
  .then((l) => ({ ...l, code: names[l.code] || l.code, hash: names[Buffer.from(l.hash.slice(6), "base64url").toString()] || l.hash }));
const press = (id) => c.evaluate(`by("${id}").click()`);
const mac = await c.evaluate(`/Mac/.test(navigator.platform)`);
const key = async (k, held = 0) => { for (const type of ["keyDown", "keyUp"]) await c.send("Input.dispatchKeyEvent", { type, key: k, code: "Key" + k.toUpperCase(), windowsVirtualKeyCode: k.toUpperCase().charCodeAt(0), modifiers: held, ...(held ? {} : { text: k }) }); };
const undo = () => key("z", mac ? 4 : 2), redo = () => key("z", (mac ? 4 : 2) | 8);
const open = async (name, page = "/playground") => {
  await c.goto("about:blank");
  await c.goto(base + page + hash(codes[name]));
  await until(`!!by("code") && seen("keep") && colour("#stage") !== null`);
};
const out = {};

// ---- Undo: typing ---------------------------------------------------------------
await open("red");
out.untouched = await look();
const text = () => c.evaluate(`by("code").value`).then((t) => t.slice(codes.red.length));
await c.evaluate(`(() => { const e = by("code"); e.focus(); e.setSelectionRange(e.value.length, e.value.length); })()`);
await c.send("Input.insertText", { text: "# one" }); // as a hand does it; the rest from the page, so that a slow computer adds no rests
await c.evaluate(`(async () => {
  const rest = () => new Promise((r) => setTimeout(r, 800)), type = (t) => document.execCommand("insertText", false, t);
  await rest(); type(" two"); type(" three"); document.execCommand("insertLineBreak"); type("# four"); document.execCommand("delete"); document.execCommand("delete");
})()`);
out.typed = [await text()];
for (let i = 0; i < 6; i++) { await undo(); out.typed.push(await text()); }
out.typedBack = { undo: (await look()).undo, caret: await c.evaluate(`[by("code").selectionStart, by("code").selectionEnd]`) };
out.redone = [];
for (let i = 0; i < 2; i++) { await redo(); out.redone.push(await text()); }
await c.evaluate(`document.execCommand("insertText", false, "!")`);
await redo();
out.redone.push(await text()); // typing on: nothing ahead any more
await press("undo");
out.redone.push(await text());
// Tab writes two spaces, a step too, and the caret goes back to where it was.
await c.evaluate(`(() => { const e = by("code"); e.focus(); e.setSelectionRange(0, 0); })()`);
for (const type of ["keyDown", "keyUp"]) await c.send("Input.dispatchKeyEvent", { type, key: "Tab", code: "Tab", windowsVirtualKeyCode: 9 });
out.tab = [await c.evaluate(`by("code").value.slice(0, 6)`)];
await undo();
out.tab.push(await c.evaluate(`by("code").value.slice(0, 6)`), await c.evaluate(`by("code").selectionStart`));

// ---- Undo: Start again ------------------------------------------------------------
await open("dial");
await c.evaluate(`(() => { const r = document.querySelector("#stage .asobi-knobs input"); r.value = 0.5; for (const type of ["input", "change"]) r.dispatchEvent(new Event(type, { bubbles: true })); })()`);
const link = await c.evaluate("location.href");
await c.evaluate(`window.confirm = () => true`);
await press("reset");
await until(`!document.querySelector("#stage .asobi-knobs input")`);
out.startAgain = { away: await c.evaluate(`by("code").value !== ${JSON.stringify(codes.dial)} && location.hash === ""`) };
await undo();
out.startAgain.link = await c.evaluate("location.href") === link;
await until(`!!document.querySelector("#stage .asobi-knobs input")`);
out.startAgain.knob = await c.evaluate(`+document.querySelector("#stage .asobi-knobs input").value`);

// ---- a picture kept beside -----------------------------------------------------------
await open("red");
await press("keep");
await until(`both() === "red red"`);
out.kept = await look();
await c.evaluate(`write(${JSON.stringify(codes.blue)})`);
await until(`both() === "blue red"`);
out.changed = await look();
await press("beside-swap");
await until(`both() === "red blue"`);
out.swapped = await look();
await undo();
await until(`both() === "blue red"`);
out.undone = [await look()];
await undo();
await until(`both() === "red red"`);
out.undone.push(await look());
await undo();
out.undone.push(await look());
for (let i = 0; i < 2; i++) await redo();
await until(`both() === "blue red"`);
out.redoneBeside = await look();
await c.evaluate(`by("share").click()`);
out.shared = await c.evaluate(`new URL(by("share-x").href).searchParams.get("url")`) === base + "/view" + hash(codes.blue);

// It stays with the tab: a reload and Back find it, another sketch does not.
await c.evaluate("location.reload()");
await sleep(100);
await until(`!!by("beside") && both() === "blue red"`);
out.reloaded = await look();
await c.goto(base + "/ja/playground" + hash(codes.blue)); // the other language
await until(`!!by("beside") && both() === "blue red"`);
out.japanese = await look();
await c.goto(base + "/remix" + hash(codes.white));
await until(`!!by("code") && colour("#stage") === "white"`);
out.elsewhere = await look();
await c.evaluate("history.back()");
await until(`location.pathname === "/ja/playground" && !!by("beside") && both() === "blue red"`);
await press("beside-drop");
out.dropped = { ...(await look()), stored: await c.evaluate(`sessionStorage.getItem("asobi-beside")`), players: await c.evaluate(`by("beside-stage").children.length`) };

// A mistake: its code goes to the corner with the last picture there was, and comes back with its message.
await open("red");
await press("keep");
await c.evaluate(`write(${JSON.stringify(codes.mistake)})`);
await until(`message() !== null`);
out.mistake = [await look()];
await press("beside-swap");
await until(`message() === null`);
out.mistake.push(await look());
await press("beside-swap");
await until(`message() !== null`);
out.mistake.push(await look());

// The sliders: each picture has its own, also when the code is the same.
await open("dial");
const slide = (v) => c.evaluate(`(() => { const r = document.querySelector("#stage .asobi-knobs input"); r.value = ${v}; for (const type of ["input", "change"]) r.dispatchEvent(new Event(type, { bubbles: true })); })()`);
await slide(0.25);
await press("keep");
out.knobs = [await c.evaluate("knobs()")];
await slide(0.75);
await press("beside-swap");
out.knobs.push(await c.evaluate("knobs()"));
await undo();
out.knobs.push(await c.evaluate("knobs()"));
out.quiet = await c.evaluate(`getComputedStyle(document.querySelector("#beside-stage .asobi-knobs")).visibility`);

// P: both stand still, at the same moment; and both go on.
await open("turning");
await press("keep");
await c.evaluate(`document.activeElement.blur()`);
const pictures = () => c.evaluate(`["#stage", "#beside-stage"].map((box) => canvas(box).toDataURL())`);
const moves = async () => { const a = await pictures(); await sleep(300); const b = await pictures(); return a.map((x, i) => x !== b[i]); };
await sleep(200);
out.p = [await moves()];
await key("p");
await sleep(100);
out.p.push(await moves());
await press("beside-swap");
await sleep(100);
out.p.push(await moves());
await key("p");
await sleep(100);
out.p.push(await moves());

out.errors = errors;
console.log(JSON.stringify(out));
c.close();
process.exit(0);
