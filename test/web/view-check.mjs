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
  if (config.progress) postMessage({ type: "loading", got: 15317748 });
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
  if (pathname === "/assets/ruby-worker.js") { workers += 1; send(200, "text/javascript", WORKER); return; }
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
out.errors = errors;
out.base = base;
console.log(JSON.stringify(out));
c.close();
process.exit(0);
