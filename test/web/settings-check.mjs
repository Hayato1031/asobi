// How a picture's sliders and switches are set stays with it: from a page of
// the site into the playground, over a shared link and Remix to the form for
// "Made with asobi", and from a piece shown there back into the playground.
// And the tools for AI agents (WebMCP, site/assets/site.js), called on each
// kind of page. In headless Chrome:
//
//   node test/web/settings-check.mjs _site answers.json
//
// Serves the built site as beside-check.mjs does, with a pretend
// ruby-worker.js that answers each code from answers.json. ASK (in the
// environment): { flower, fewer, plain, started, pad: codes; sent, switches: ids of pieces
// people sent; word }. Prints what the pages said as JSON;
// test/settings_test.rb checks it. Exits with 2 when there is no Chrome.
import fs from "node:fs";
import http from "node:http";
import path from "node:path";
import { launch } from "./chrome-lib.mjs";

const [dir, answersFile] = process.argv.slice(2);
const answers = fs.readFileSync(answersFile, "utf8"), ask = JSON.parse(process.env.ASK);
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const csp = fs.readFileSync(path.join(dir, "_headers"), "utf8").match(/Content-Security-Policy: (.*)/)[1];
const TYPES = { ".html": "text/html; charset=utf-8", ".js": "text/javascript", ".css": "text/css", ".svg": "image/svg+xml", ".md": "text/markdown; charset=utf-8" };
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
const until = async (what) => {
  for (let i = 0; i < 200; i++) { if (await c.evaluate(what).catch(() => false)) return; await sleep(50); }
  throw new Error("never: " + what + " at " + await c.evaluate("location.href"));
};
// knob: the slider of a picture. The tools are kept as a browser with WebMCP would.
await c.send("Page.addScriptToEvaluateOnNewDocument", { source: `
  const by = (id) => document.getElementById(id), knob = (box) => document.querySelector(box + " .asobi-knobs input");
  const slide = (box, v) => { knob(box).value = v; for (const type of ["input", "change"]) knob(box).dispatchEvent(new Event(type, { bubbles: true })); };
  const press = (a) => { a.dispatchEvent(new PointerEvent("pointerdown", { bubbles: true })); a.click(); };
  const sent = () => { by("share").click(); const art = new URL(by("share-art").href).searchParams, link = new URL(by("share-x").href).searchParams.get("url");
    by("share").click(); return { code: art.get("code"), settings: art.get("settings"), link }; };
  const tools = {};
  Object.defineProperty(navigator, "modelContext", { value: { registerTool: (t) => { tools[t.name] = t; } } });
  const call = async (name, args) => JSON.parse((await tools[name].execute(args)).content[0].text);` });
const open = async (address) => { await c.goto("about:blank"); await c.goto(address.startsWith("http") ? address : base + address); };
const inPlayground = () => until(`/\\/(playground|remix)$/.test(location.pathname) && !!knob("#stage")`);
const value = () => c.evaluate(`+knob("#stage").value`);
const out = {};

// ---- a piece's page: set by hand, away and back, then "Edit this sketch" --------------
const page = ".work-pic";
await open("/ja/examples/knob-flower");
await until(`!!knob("${page}")`);
out.untouched = await c.evaluate(`(() => { const a = document.querySelector(".work-edit a"); a.dispatchEvent(new PointerEvent("pointerdown", { bubbles: true })); return a.hash.includes("&set="); })()`);
await c.evaluate(`slide("${page}", 0.5)`);
await c.evaluate(`document.body.style.paddingTop = "4000px"`);
await until(`!knob("${page}")`);
await c.evaluate(`document.body.style.paddingTop = ""`);
await until(`!!knob("${page}")`);
out.back = await c.evaluate(`+knob("${page}").value`);
await c.evaluate(`press(document.querySelector(".work-edit a"))`);
await inPlayground();
out.edit = [await c.evaluate("location.pathname"), await value()];

// ---- its shared link, another value there, Remix, a change of the code, the form ---------
await open((await c.evaluate("sent()")).link);
await until(`!!knob("#stage") && !by("remix").hidden`);
out.view = [await c.evaluate("location.pathname"), await value()];
await c.evaluate(`slide("#stage", 0.51)`);
await c.evaluate(`press(by("remix"))`);
await inPlayground();
out.remix = [await c.evaluate("location.pathname"), await value()];
await c.evaluate(`(() => { const e = by("code"); e.focus(); e.select(); document.execCommand("insertText", false, ${JSON.stringify(ask.fewer)}); })()`);
await until(`AsobiCodeURL.fromHash(location.hash) === ${JSON.stringify(ask.fewer)}`);
await sleep(300);
out.sent = await c.evaluate("sent()");

// ---- pieces people sent: as they were set, and so into the playground -----------------------
for (const id of [ask.sent, ask.switches]) {
  await open("/ja/examples#" + id);
  await until(`!!document.querySelector("#${id} .is-live")`);
  const shown = await c.evaluate(`(() => { const pic = document.querySelector("#${id} .pic"); return AsobiSketch.settings(pic._player, pic._reel); })()`);
  await c.evaluate(`press(document.querySelector("#${id} .to-play"))`);
  await until(`/\\/playground$/.test(location.pathname) && !!document.querySelector("#stage canvas")`);
  await sleep(300);
  out[id] = { shown, sent: await c.evaluate("sent()") };
}

// ---- a link from before there were settings, and one made with nothing touched ------------------
await open("/ja/playground#code=" + Buffer.from(ask.flower).toString("base64url"));
await inPlayground();
out.plain = [await value(), (await c.evaluate("sent()")).settings];

// ---- a slider that starts half way (start: 0.5): untouched, moved to 0, and opened again ---------
await open("/ja/playground#code=" + Buffer.from(ask.started).toString("base64url"));
await inPlayground();
const untouched = [await value(), (await c.evaluate("sent()")).settings];
await c.evaluate(`slide("#stage", 0)`);
const zero = await c.evaluate("sent()");
await open(zero.link);
await until(`!!knob("#stage") && !by("remix").hidden`);
out.started = [untouched, [await value(), zero.settings]];

// ---- a pad of a MIDI controller (a stand-in): connected at a click, hit, shared, opened, Remix ------
await open("/ja/playground#code=" + Buffer.from(ask.pad).toString("base64url"));
const pad = `document.querySelector("#stage canvas")`, hint = `(document.querySelector("#stage .asobi-listen") || {}).textContent`;
await until(`${pad} && ${pad}.width > 0`);
await c.evaluate(`(() => { window.pads = { id: "1", name: "Pads", state: "connected", onmidimessage: null };
  navigator.requestMIDIAccess = async () => ({ inputs: new Map([["1", pads]]), onstatechange: null }); })()`);
await until(`!!${hint}`);
const off = [await c.evaluate(hint), (await c.evaluate("sent()")).settings ?? null];
await c.evaluate(`${pad}.dispatchEvent(new PointerEvent("pointerdown", { bubbles: true, clientX: 5, clientY: 5 }))`);
await until(`!!pads.onmidimessage`);
await c.evaluate(`pads.onmidimessage({ data: Uint8Array.from([0x90, 36, 100]), timeStamp: performance.now() })`);
await until(`!!sent().settings && !${hint}`);
const hit = await c.evaluate("sent()"), on = [await c.evaluate(hint), hit.settings];
await open(hit.link);
await until(`!!document.querySelector("#stage canvas") && !by("remix").hidden`);
await c.evaluate(`window.looks = new Set(); (function look() { const c = ${pad}; if (c && c.width) looks.add(c.toDataURL()); requestAnimationFrame(look); })()`);
const turns = await until("looks.size > 3").then(() => true, () => false);
const seenAt = await c.evaluate("location.pathname");
await c.evaluate(`press(by("remix"))`);
await until(`/\\/remix$/.test(location.pathname) && !!document.querySelector("#stage canvas")`);
await sleep(300);
out.pad = [off, on, hit.link, [seenAt, turns, JSON.parse((await c.evaluate("sent()")).settings || "null")]];

// ---- the tools for AI agents, on every kind of page ---------------------------------------------
out.tools = {};
for (const lang of ["", "/ja"]) for (const from of ["/examples/knob-flower", "/learn/first-flower", "/integrations/sonic-pi", "/examples", "/playground"]) {
  await open(lang + from);
  await until(`!!tools.asobi_open_in_playground`);
  const word = await c.evaluate(`call("asobi_lookup_word", { word: ${JSON.stringify(ask.word)} })`);
  const play = await c.evaluate(`call("asobi_open_in_playground", { code: ${JSON.stringify(ask.plain)} })`);
  const md = await fetch(word.markdownReferenceUrl);
  await open(word.referenceUrl);
  const there = await c.evaluate(`!!document.getElementById(decodeURIComponent(location.hash.slice(1)))`);
  await open(play.url);
  await until(`!!by("code")`);
  out.tools[lang + from] = [word.referenceUrl, word.markdownReferenceUrl, play.url.replace(/#.*/, "")].map((u) => u.replace(base, ""))
    .concat(there, md.status, (await md.text()).includes(ask.word), await c.evaluate(`by("code").value`) === ask.plain);
}

out.errors = errors;
console.log(JSON.stringify(out).replaceAll(base, ""));
c.close();
process.exit(0);
