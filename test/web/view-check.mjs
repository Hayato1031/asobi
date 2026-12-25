// The page a shared link opens (site/assets/view.js) in headless Chrome:
//
//   node test/web/view-check.mjs _site answers.json
//
// Serves the built site with its own Content-Security-Policy, and a pretend
// ruby-worker.js (no ruby.wasm, no network): it says half of Ruby has come,
// waits until this script lets it go on, and answers each code from
// answers.json: { code: [messages without id] }, in order. A code that is not
// there gets no answer; the Japanese pages wait only 0.3 s for one.
// Prints what each page showed as JSON; test/view_test.rb checks it.
// A link with "&set=" (how the sketch is set by hand) is followed from the
// page it opens to Remix, a reload, Share and a stage window.
// Exits with 2 when there is no Chrome (chrome-lib.mjs).
import fs from "node:fs";
import http from "node:http";
import path from "node:path";
import { launch } from "./chrome-lib.mjs";

const [dir, answersFile] = process.argv.slice(2);
const answers = JSON.parse(fs.readFileSync(answersFile, "utf8"));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const csp = fs.readFileSync(path.join(dir, "_headers"), "utf8").match(/Content-Security-Policy: (.*)/)[1];
const TYPES = { ".html": "text/html; charset=utf-8", ".js": "text/javascript", ".css": "text/css", ".svg": "image/svg+xml", ".png": "image/png" };
const WORKER = `
  const config = JSON.parse(atob(location.hash.slice(1).replace(/-/g, "+").replace(/_/g, "/")));
  const answers = ${JSON.stringify(answers)};
  if (config.progress) postMessage({ type: "loading", got: 16277687 });
  const ready = fetch("/go").then(() => postMessage({ type: "ready" }));
  onmessage = (e) => ready.then(() => (answers[e.data.code] || []).forEach((m) => postMessage({ ...m, id: e.data.id })));`;

let workers = 0;   // how many times a page asked for the worker
let held = [];     // workers waiting for go()
let going = false; // let workers go on at once
const go = () => { going = true; held.forEach((r) => r.end()); held = []; };

const server = http.createServer((q, r) => {
  const { pathname } = new URL(q.url, "http://x");
  const send = (status, type, body) => { r.writeHead(status, { "Content-Type": type, "X-Content-Type-Options": "nosniff", "Content-Security-Policy": csp }); r.end(body); };
  if (pathname === "/go") { if (going) r.end(); else held.push(r); return; }
  if (/^\/assets\/[0-9a-f]{12}\/ruby-worker\.js$/.test(pathname)) { workers += 1; send(200, "text/javascript", WORKER); return; }
  const file = [pathname, pathname + ".html"].map((p) => path.join(dir, p)).find((p) => fs.existsSync(p) && fs.statSync(p).isFile());
  if (!file) { send(404, "text/html", "not found"); return; }
  let body = fs.readFileSync(file);
  if (pathname.startsWith("/ja/")) body = String(body).replace(/"timeout":\d+/, '"timeout":300');
  send(200, TYPES[path.extname(file)] || "application/octet-stream", body);
});
await new Promise((ok) => server.listen(0, "127.0.0.1", ok));
const base = `http://127.0.0.1:${server.address().port}`;

const c = await launch();
const errors = [];
c.on((m) => { if (m.method === "Runtime.exceptionThrown") errors.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text); });
const hash = (code) => "#code=" + Buffer.from(code).toString("base64url");
const until = async (what) => {
  for (let i = 0; i < 200; i++) { if (await c.evaluate(what).catch(() => false)) return; await sleep(50); }
  throw new Error("never: " + what + " at " + await c.evaluate("location.href"));
};
const look = () => c.evaluate(`(() => {
  const by = (id) => document.getElementById(id), seen = (e) => !!e && e.getClientRects().length > 0, canvas = document.querySelector("#stage canvas.asobi-canvas");
  return { path: location.pathname, hash: location.hash, waiting: seen(by("view-wait")), code: by("view-code").textContent,
           error: seen(by("view-error")) ? by("view-error").textContent : null, picture: seen(by("stage")),
           painted: seen(canvas) && canvas.width > 0, buttons: [...document.querySelectorAll("button")].filter(seen).length,
           bar: seen(by("view-bar")) ? by("view-bar").style.transform : null, remix: seen(by("remix")) ? by("remix").href : null };
})()`);
// Remix is there, and so is the message or the picture (its canvas shows in the frame after).
const DONE = `(() => { const canvas = document.querySelector("#stage canvas.asobi-canvas");
  return !document.getElementById("remix").hidden && (!document.getElementById("view-error").hidden || !!canvas && canvas.getClientRects().length > 0 && canvas.width > 0); })()`;
// (about:blank first: a link that differs only after its # would not load the page again)
const open = async (address, ready = DONE) => {
  await c.goto("about:blank");
  workers = 0;
  await c.goto(base + address);
  await until(ready);
  return { ...(await look()), workers };
};

const out = {};
const names = JSON.parse(process.env.CODES);
out.waiting = await open("/view" + hash(names.edited) + "&size=0.5", `document.getElementById("view-bar").style.transform !== ""`);
go();
await until(DONE);
out.shown = { ...(await look()), workers };

// Remix, a change there, Share, and Back.
await c.evaluate(`document.getElementById("remix").click()`);
await until(`document.getElementById("code") && !document.getElementById("download").disabled`);
out.remix = await c.evaluate(`({ path: location.pathname, code: document.getElementById("code").value })`);
await c.evaluate(`(() => { const e = document.getElementById("code"); e.value += "# mine\\n"; e.dispatchEvent(new Event("input")); document.getElementById("share").click(); })()`);
out.shared = await c.evaluate(`new URL(document.getElementById("share-x").href).searchParams.get("url")`);
out.address = await c.evaluate("location.href");
await c.evaluate("history.back()");
await until(`!!document.getElementById("remix") && ${DONE}`);
out.back = await look();

for (const name of ["motion", "error", "attack", "crash", "example"]) out[name] = await open("/view" + hash(names[name]));
out.stuck = await open("/ja/view" + hash(names.stuck));
for (const [name, address] of [["nothing", "/view"], ["unreadable", "/ja/view#code=____"]]) {
  await c.goto("about:blank");
  await c.goto(base + address);
  await until(`!!document.getElementById("code")`);
  out[name] = await c.evaluate("location.pathname + location.hash");
}

// ---- a link that says how the sketch is set ------------------------------------
const set = (o) => "&set=" + Buffer.from(typeof o === "string" ? o : JSON.stringify(o)).toString("base64url");
const setOf = (link) => { const m = /&set=([^&]*)/.exec(link); return m ? JSON.parse(Buffer.from(m[1], "base64url")) : null; };
const knobs = () => c.evaluate(`Object.fromEntries([...document.querySelectorAll(".asobi-knobs input")].map((r) => [r.getAttribute("aria-label"), +r.value]))`);
const move = (name, value) => c.evaluate(`(() => { const r = document.querySelector('.asobi-knobs input[aria-label="${name}"]');
  r.value = ${value}; for (const type of ["input", "change"]) r.dispatchEvent(new Event(type, { bubbles: true })); })()`);
const press = (key) => c.evaluate(`(() => { document.activeElement.blur(); for (const type of ["keydown", "keyup"]) document.body.dispatchEvent(new KeyboardEvent(type, { key: "${key}", bubbles: true })); })()`);
const remixLink = () => c.evaluate(`(() => { const r = document.getElementById("remix"); r.dispatchEvent(new Event("pointerdown")); return r.hash; })()`);
const pixels = async () => { await sleep(150); return c.evaluate(`document.querySelector("#stage canvas.asobi-canvas").toDataURL()`); };
const PLAYS = `!!document.getElementById("code") && !document.getElementById("download").disabled`;

// The picture is the one a hand would have set.
await open("/view" + hash(names.dial) + set({ s: { size: 0.5 } }));
const linked = await pixels();
await open("/view" + hash(names.dial));
const start = await pixels();
await move("size", 0.5);
out.dial = { byHand: linked === await pixels(), moved: linked !== start };

// Everything at once; then a slider and a switch by hand, and Remix.
const link = hash(names.board) + set({ s: { size: 0.25, gone: 1 }, k: ["1", "9"], p: [2, 40] });
await open("/view" + link);
out.set = { knobs: await knobs(), remix: setOf(await remixLink()) };
await move("size", 0.7319);
await press("1");
await press("2");
out.set.address = await c.evaluate("location.hash") === link;
await c.evaluate(`document.getElementById("remix").click()`);
await until(`location.pathname === "/remix" && ${PLAYS}`);
const there = async () => ({ knobs: await knobs(), address: setOf(await c.evaluate("location.hash")) });
out.remixed = await there();
// Each hand on its own writes the address: a slider let go, a key, a click on the middle pad (at 0, 0).
await move("wide", 1);
out.slid = (await there()).address;
await press("2");
out.pressed = (await there()).address;
await until(`document.querySelector("#stage svg.asobi-svg")?.viewBox.baseVal.width > 0`);
const [x, y] = await c.evaluate(`(() => { const s = document.querySelector("#stage svg.asobi-svg"), r = s.getBoundingClientRect(), v = s.viewBox.baseVal, k = Math.min(r.width / v.width, r.height / v.height);
  return [r.left + r.width / 2 - (v.x + v.width / 2) * k, r.top + r.height / 2 - (v.y + v.height / 2) * k]; })()`);
for (const type of ["mousePressed", "mouseReleased"]) await c.send("Input.dispatchMouseEvent", { type, x, y, button: "left", clickCount: 1 });
out.kept = await there();
await c.evaluate("location.reload()");
await sleep(100);
await until(PLAYS);
out.reloaded = await there();
// A stage window goes on hearing after Share has read the settings; an edit keeps them.
await c.evaluate(`(() => { window.heard = []; window.stageSays = new BroadcastChannel("asobi-stage");
  stageSays.onmessage = (e) => { if (e.data.type === "values") heard.push(e.data.sliders.size); }; stageSays.postMessage({ type: "hello", seq: null }); })()`);
await until("heard.length > 0");
const shareLink = `(() => { document.getElementById("share").click(); const url = new URL(document.getElementById("share-x").href).searchParams.get("url"); document.getElementById("share").click(); return url; })()`;
out.boardShared = await c.evaluate(shareLink);
await move("size", 0.5);
await until("heard.at(-1) === 0.5");
await c.evaluate(`(() => { const e = document.getElementById("code"); e.value = ${JSON.stringify(names.dial)}; e.dispatchEvent(new Event("input")); })()`);
await until(`document.querySelectorAll(".asobi-knobs input").length === 1`);
out.edited = { knobs: await knobs(), shared: setOf(await c.evaluate(shareLink)) };
await c.evaluate(`stageSays.close()`);
// Another link in the same tab: set as that one says.
await c.evaluate(`location.hash = ${JSON.stringify(hash(names.board) + set({ s: { wide: 0.125 }, k: ["2"] }))}`);
await until(`document.querySelectorAll(".asobi-knobs input").length === 2`);
out.another = { knobs: await knobs(), shared: setOf(await c.evaluate(shareLink)) };
await c.evaluate(`location.hash = ${JSON.stringify(hash(names.board))}`);
await until(`[...document.querySelectorAll(".asobi-knobs input")].every((r) => +r.value === 0)`);
out.plain = await c.evaluate(shareLink);

// Links anyone could write.
out.odd = {};
for (const [name, text] of Object.entries({ "not base64url": "&set=%7B%7D", "not JSON": set("{"), "a list": set("[1]"), "nothing": set("null"), "out of range": set({ s: { size: 9, wide: -1 }, k: 5, p: "x" }),
  "other types": set({ s: { size: "1", wide: null }, k: [1, {}, null], p: [-1, 0.5, 1e99, "0"] }), "names of JavaScript": set('{"s":{"__proto__":1,"constructor":1},"k":["__proto__","toString"],"p":[]}') })) {
  await open("/view" + hash(names.board) + text);
  out.odd[name] = { knobs: await knobs(), remix: setOf(await remixLink()) };
}
out.errors = errors;
out.base = base;
console.log(JSON.stringify(out));
c.close();
process.exit(0);
