// Which steps of a visit the site counts (site/assets/steps.js,
// functions/steps.js), in headless Chrome, with a hand's own clicks and keys:
//
//   node test/web/steps-check.mjs _site answers.json
//
// Serves the built site as beside-check.mjs does (a pretend ruby-worker.js
// answers each code from answers.json), and /steps with the site's own
// function on a database in memory (node:sqlite) made with site/steps.sql.
// CODES (in the environment) names the codes. Prints, for each visit, the
// totals it added, and every request the pages sent. test/steps_test.rb
// checks them. Exits with 2 when there is no Chrome, 3 without node:sqlite.
import fs from "node:fs";
import http from "node:http";
import path from "node:path";
import { launch } from "./chrome-lib.mjs";
import { onRequestPost } from "../../functions/steps.js";

const sqlite = await import("node:sqlite").catch(() => process.exit(3));
const db = new sqlite.DatabaseSync(":memory:");
const makeTable = fs.readFileSync(new URL("../../site/steps.sql", import.meta.url), "utf8");
db.exec(makeTable);
const STEPS = { prepare: (sql) => ({ bind: (...values) => ({ run: async () => db.prepare(sql).run(...values) }) }) };

const [dir, answersFile] = process.argv.slice(2);
const answers = fs.readFileSync(answersFile, "utf8"), codes = JSON.parse(process.env.CODES);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const csp = fs.readFileSync(path.join(dir, "_headers"), "utf8").match(/Content-Security-Policy: (.*)/)[1];
const TYPES = { ".html": "text/html; charset=utf-8", ".js": "text/javascript", ".css": "text/css", ".svg": "image/svg+xml" };
const WORKER = `const answers = ${answers}; postMessage({ type: "ready" });
  onmessage = (e) => { if (answers[e.data.code]) postMessage({ id: e.data.id, json: answers[e.data.code] }); };`;
let base, told = [];
const server = http.createServer((q, r) => {
  const { pathname } = new URL(q.url, "http://x");
  const send = (status, type, body) => { r.writeHead(status, { "Content-Type": type, "Content-Security-Policy": csp }); r.end(body); };
  if (pathname === "/steps") {
    let body = "";
    q.on("data", (part) => { body += part; }).on("end", async () => {
      const answer = await onRequestPost({ request: new Request(base + q.url, { method: "POST", headers: q.headers, body }), env: { STEPS } });
      told.push({ url: q.url, body, referer: q.headers.referer, status: answer.status });
      r.writeHead(answer.status).end();
    });
    return;
  }
  if (/^\/assets\/[0-9a-f]{12}\/ruby-worker\.js$/.test(pathname)) { send(200, "text/javascript", WORKER); return; }
  const file = [pathname, pathname + ".html", pathname + "index.html"].map((p) => path.join(dir, p)).find((p) => fs.existsSync(p) && fs.statSync(p).isFile());
  if (!file) { send(404, "text/html", "not found"); return; }
  const type = TYPES[path.extname(file)];
  // The pages tell their steps only on the site itself: here, this server is it.
  if (type === TYPES[".html"]) send(200, type, fs.readFileSync(file, "utf8").replaceAll('data-site="https://asobi.myura.me"', `data-site="${base}"`));
  else send(200, type || "application/octet-stream", fs.readFileSync(file));
});
await new Promise((ok) => server.listen(0, "127.0.0.1", ok));
base = `http://127.0.0.1:${server.address().port}`;

const c = await launch();
const errors = [];
c.on((m) => { if (m.method === "Runtime.exceptionThrown") errors.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text); });
await c.send("Browser.grantPermissions", { origin: base, permissions: ["clipboardReadWrite", "clipboardSanitizedWrite"] }).catch(() => {});
const until = async (what) => {
  for (let i = 0; i < 200; i++) { if (await c.evaluate(what).catch(() => false)) return; await sleep(50); }
  throw new Error("never: " + what + " at " + await c.evaluate("location.href") + " " + JSON.stringify(told));
};
// Chrome driven by a program says so (navigator.webdriver), and such a visit is not counted: here it plays a person.
// X's page is never opened. alert() is written down.
const person = await c.send("Page.addScriptToEvaluateOnNewDocument", { source: `Object.defineProperty(navigator, "webdriver", { get: () => false });` });
await c.send("Page.addScriptToEvaluateOnNewDocument", { source: `
  const by = (id) => document.getElementById(id), knob = () => document.querySelector("#stage .asobi-knobs input");
  addEventListener("click", (e) => { if (e.target.closest && e.target.closest("#share-x")) e.preventDefault(); });
  window.alert = (text) => { sessionStorage.setItem("said", text); };
  const tools = {};
  Object.defineProperty(navigator, "modelContext", { value: { registerTool: (t) => { tools[t.name] = t; } } });` });

// ---- a hand -----------------------------------------------------------------
const mouse = (type, x, y) => c.send("Input.dispatchMouseEvent", { type, x, y, button: "left", buttons: type === "mouseReleased" ? 0 : 1, clickCount: 1 });
const middle = async (what, at = 0.5) => {
  const b = await c.evaluate(`(() => { const e = ${what}; e.scrollIntoView({ block: "nearest" }); const b = e.getBoundingClientRect(); return [b.left, b.top, b.width, b.height]; })()`);
  return [b[0] + b[2] * at, b[1] + b[3] / 2];
};
const click = async (what) => { const [x, y] = await middle(what); await mouse("mousePressed", x, y); await mouse("mouseReleased", x, y); };
const slide = async (from, to) => { // (the sliders come out when the mouse moves)
  await until("!!knob()");
  await mouse("mouseMoved", ...await middle("knob()", from)); await until(`!!document.querySelector("#stage .asobi-knobs.asobi-on")`);
  await mouse("mousePressed", ...await middle("knob()", from)); await mouse("mouseMoved", ...await middle("knob()", to)); await mouse("mouseReleased", ...await middle("knob()", to));
};
const key = async (k) => { for (const type of ["keyDown", "keyUp"]) await c.send("Input.dispatchKeyEvent", { type, key: k, code: "Digit" + k, text: type === "keyDown" ? k : "", windowsVirtualKeyCode: k.charCodeAt(0) }); };
const write = async (code) => { await c.evaluate(`(() => { const e = by("code"); e.focus(); e.select(); })()`); await c.send("Input.insertText", { text: codes[code] }); };
const share = async (id) => { await click(`by("share")`); await click(`by("${id}")`); await sleep(100); };

const hash = (code) => "#code=" + Buffer.from(codes[code]).toString("base64url");
// What the page does next opens another one, here: wait until it is another.
const anew = async (what) => { await c.evaluate(`window.before = true; ${what}`); await until("!window.before"); };
const goto = async (address) => { await c.goto("about:blank"); await c.goto(base + address); };
const drawn = (page) => until(`location.pathname === "${page}" && !!document.querySelector("#stage canvas")`);
const toRemix = async (lang) => { await until(`!by("remix").hidden`); await click(`by("remix")`); await drawn(lang + "/remix"); };

// One visit: what() in a tab that remembers nothing, and the totals it added.
const out = { visits: {} };
const visit = async (name, what) => {
  await goto("/404"); await c.evaluate("sessionStorage.clear()");
  db.exec("DELETE FROM steps");
  await what();
  for (let n = -1; n !== told.length;) { n = told.length; await sleep(300); } // the last ones are on their way
  out.visits[name] = db.prepare("SELECT what, entry, lang, time, n FROM steps").all().map((r) => [r.what, r.entry, r.lang, r.n].join(" ")).sort();
  out.day = db.prepare("SELECT day, time FROM steps").all()[0] || out.day;
};

await visit("looks", async () => { await goto("/ja/view" + hash("dial")); await drawn("/ja/view"); await sleep(300); });
await visit("moves a slider, shares", async () => {
  await goto("/ja/view" + hash("dial")); await drawn("/ja/view"); await toRemix("/ja");
  await slide(0.1, 0.7); await slide(0.7, 0.3);
  await share("copy"); await share("copy");
});
await visit("changes the code, shares", async () => {
  await goto("/view" + hash("dial")); await drawn("/view"); await toRemix("");
  await write("mistake"); await until(`!!document.querySelector("#stage .asobi-error.asobi-on")`); await sleep(100);
  out.mistake = db.prepare("SELECT what FROM steps").all().map((r) => r.what).sort();
  await write("red"); await until(`!document.querySelector("#stage .asobi-error.asobi-on")`); await sleep(100);
  await share("copy"); await share("share-x"); await share("share-x");
  await anew("location.reload()"); await drawn("/remix");
  await write("blue"); await sleep(500); await share("copy");
  await click(`document.querySelector("a[data-keep-hash]")`); await drawn("/ja/playground"); await sleep(100); // (the other language of /remix)
  await c.evaluate("history.back()"); await drawn("/remix");
});
await visit("starts afresh after Remix", async () => {
  await goto("/remix" + hash("dial")); await drawn("/remix");
  await click(`[...document.querySelectorAll("a")].find((a) => a.getAttribute("href") === "playground" && a.getBoundingClientRect().width)`); await drawn("/playground");
});
await visit("moves a slider before Remix", async () => {
  await goto("/view" + hash("dial")); await drawn("/view"); await slide(0.1, 0.7); await sleep(100);
  out.beforeRemix = db.prepare("SELECT what FROM steps").all().map((r) => r.what);
  await toRemix(""); await share("share-x");
});
await visit("goes back and to Remix again", async () => {
  await goto("/view" + hash("dial")); await drawn("/view"); await toRemix("");
  await c.evaluate("history.back()"); await drawn("/view"); await toRemix("");
});
await visit("presses a switch", async () => { await goto("/remix" + hash("pad")); await drawn("/remix"); await sleep(100); await key("1"); await sleep(100); });
await visit("shares as it is", async () => { await goto("/playground" + hash("red")); await drawn("/playground"); await share("copy"); });
await visit("comes from a piece, undoes", async () => {
  await goto("/examples/flower"); await click(`document.querySelector(".work-edit a")`); await drawn("/playground"); await sleep(400);
  const was = await c.evaluate(`by("code").value`);
  await c.evaluate(`by("code").focus()`); await c.send("Input.insertText", { text: "# " }); await sleep(20); await click(`by("undo")`); await sleep(600);
  out.undone = await c.evaluate(`by("code").value`) === was;
});
await visit("an agent runs code", async () => {
  await goto("/playground"); await drawn("/playground"); await sleep(300);
  out.agent = JSON.parse(await c.evaluate(`tools.asobi_run_code.execute({ code: ${JSON.stringify(codes.blue)} }).then((r) => r.content[0].text)`)).error;
});
await visit("two sketches in one tab", async () => {
  await goto("/view" + hash("dial")); await drawn("/view");
  await anew(`location.hash = ${JSON.stringify(hash("red"))}`); await drawn("/view");
});
await visit("is not to be counted", async () => {
  await goto("/ja/playground?count=off" + hash("red")); await drawn("/ja/playground");
  out.off = [await c.evaluate(`sessionStorage.getItem("said")`), await c.evaluate("location.search")];
  await goto("/view" + hash("dial")); await drawn("/view"); await toRemix(""); await share("copy");
});
await visit("is counted again", async () => {
  await goto("/playground?count=on"); await drawn("/playground");
  out.on = await c.evaluate(`sessionStorage.getItem("said")`);
});
await c.send("Page.removeScriptToEvaluateOnNewDocument", { identifier: person.identifier });
await visit("a program", async () => { await goto("/view" + hash("dial")); await drawn("/view"); out.program = await c.evaluate("navigator.webdriver"); });

out.told = told.map((t) => ({ ...t, referer: String(t.referer).replace(base, "") }));
out.errors = errors;
console.log(JSON.stringify(out));
c.close();
process.exit(0);
