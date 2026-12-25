// What a sketch can reach from the worker its Ruby runs in (shut in
// site/playground/ruby-worker.js, and the worker's own policy in _headers), in
// headless Chrome:
//
//   node test/web/reach-check.mjs _site
//
// A link can carry anybody's Ruby, and Ruby can use what the worker has as
// JavaScript would (JS.global). Serves the built site with every header its
// _headers gives a file, and the real ruby-worker.js with a pretend engine
// (no ruby.wasm, no network): the engine tries the network while Ruby is still
// coming, and its "sketch" tries all there is, next to a page that would answer
// a stage window. Prints what went through as JSON; test/playground_test.rb
// checks it. Exits with 2 when there is no Chrome (chrome-lib.mjs).
import fs from "node:fs";
import http from "node:http";
import path from "node:path";
import { launch } from "./chrome-lib.mjs";

const dir = process.argv[2], version = fs.readdirSync(path.join(dir, "assets")).find((name) => /^[0-9a-f]{12}$/.test(name));
const worker = `/assets/${version}/ruby-worker.js`, engine = `/assets/${version}/ruby-engine.js`;

// The headers of a file: of every rule that matches (a * is anything), equal
// names joined, as Cloudflare Pages does it.
const rules = [];
for (const line of fs.readFileSync(path.join(dir, "_headers"), "utf8").split("\n").filter(Boolean)) {
  if (/^\S/.test(line)) rules.push({ files: line.split("*"), headers: [] });
  else rules.at(-1).headers.push(line.trim().match(/^([^:]+):\s*(.*)$/).slice(1));
}
function headersOf(file) {
  const headers = {};
  for (const { files: [start, end], headers: more } of rules) {
    if (end === undefined ? file !== start : !(file.startsWith(start) && file.endsWith(end))) continue;
    for (const [name, value] of more) headers[name] = headers[name] ? `${headers[name]}, ${value}` : value;
  }
  return headers;
}

const ENGINE = `
  const tries = {}, attempt = async (name, go) => { try { await go(); tries[name] = "went"; } catch (e) { tries[name] = "stopped"; } };
  const hello = () => { const c = new BroadcastChannel("asobi-stage"); c.postMessage({ type: "hello" }); };
  self.AsobiRubyEngine = {
    boot: async () => {
      await attempt("this site, while Ruby comes", () => fetch("/steps", { method: "POST" }));
      await attempt("another site, while Ruby comes", () => fetch(${"`http://${location.hostname}:${1 * location.port + 1}/`"}, { mode: "no-cors" }));
    },
    start: () => {
      const all = [["the stage's channel", hello], ["fetch", () => fetch("/steps", { method: "POST" })], ["XMLHttpRequest", () => new XMLHttpRequest()],
        ["WebSocket", () => new WebSocket("ws://127.0.0.1:1")], ["EventSource", () => new EventSource("/")], ["a worker", () => new Worker("/api.js")],
        ["a script", () => importScripts("/api.js")], ["words in the worker's name", () => postMessage({ id: 1, working: true })],
        ["the worker's ear", () => onmessage({ data: { id: 2, code: "", lang: "en" } })], ["the engine", () => AsobiRubyEngine.start], ["databases", () => indexedDB.open("a")], ["caches", () => caches.open("a")], ["navigator", () => navigator.storage]];
      for (const [name, go] of all) { try { go(); tries[name] = "went"; } catch (e) { tries[name] = "stopped"; } }
      return { pending: false, json: JSON.stringify({ tries }) };
    }
  };`;
const asked = [];
const server = http.createServer((q, r) => {
  const { pathname } = new URL(q.url, "http://x"), file = path.join(dir, pathname);
  const send = (status, type, body) => { r.writeHead(status, { "Content-Type": type, ...headersOf(pathname) }); r.end(body); };
  asked.push(`${q.method} ${pathname.replace(version, "VERSION")}`);
  if (pathname === engine) send(200, "text/javascript", ENGINE);
  else if (pathname === "/api.js") send(200, "text/javascript", "");
  else if (pathname === "/") send(200, "text/html", "<!doctype html><title>a page of the site</title>");
  else if (fs.existsSync(file) && fs.statSync(file).isFile()) send(200, file.endsWith(".js") ? "text/javascript" : "text/html", fs.readFileSync(file));
  else send(404, "text/plain", "not found");
});
await new Promise((ok) => server.listen(0, "127.0.0.1", ok));

const c = await launch();
let failed;
try {
  await c.goto(`http://127.0.0.1:${server.address().port}/`);
  const config = Buffer.from(JSON.stringify({ api: "/api.js", wasm: "/ruby.wasm" })).toString("base64url");
  const got = await c.evaluate(`new Promise((ok) => {
    const heard = [], stage = new BroadcastChannel("asobi-stage"), w = new Worker("${worker}#${config}");
    stage.onmessage = (e) => heard.push(e.data);
    w.onerror = (e) => ok({ error: e.message || "the worker did not start" });
    w.onmessage = ({ data: m }) => {
      if (m.type === "failed" || m.fatal) ok({ error: m.message || m.fatal });
      if (m.type === "ready") w.postMessage({ id: 1, code: "", lang: "en", preview: true }); // it hears without the name onmessage, too
      if (m.json) setTimeout(() => ok({ ...JSON.parse(m.json), heard }), 200);
    };
  })`);
  console.log(JSON.stringify({ ...got, asked, policies: headersOf(worker)["Content-Security-Policy"].split(", ").length }));
} catch (e) { failed = e; } finally { c.close(); server.close(); server.closeAllConnections?.(); }
if (failed) { console.error(failed.stack); process.exit(1); }
process.exit(0);
