// What a page does when one of its parts (assets/VERSION/) does not come, as
// right after a deploy, while Cloudflare's servers do not all have the new
// files yet (site/assets/again.js, sketch-engine.js, site/stage/main.js):
// a built site in headless Chrome, from a server that answers 404 for the
// parts a case names, for a while. Prints a JSON object;
// test/parts_test.rb checks it. Exits 2 without Chrome.
//
//   node test/web/parts-check.mjs _site reel.json
//
// reel.json: a Canvas reel with a screen effect, which a pretend Ruby worker
// answers for any sketch. The waits between tries are cut to a few hundredths.
import fs from "node:fs";
import http from "node:http";
import path from "node:path";
import { launch, partsOf } from "./chrome-lib.mjs";

const [site, reelFile] = process.argv.slice(2);
const parts = "/" + partsOf(site) + "/";
const reel = fs.readFileSync(reelFile, "utf8");
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const csp = fs.readFileSync(path.join(site, "_headers"), "utf8").match(/Content-Security-Policy: (.*)/)[1];
const TYPES = { ".html": "text/html; charset=utf-8", ".js": "text/javascript", ".css": "text/css", ".svg": "image/svg+xml", ".png": "image/png", ".txt": "text/plain" };
const WORKER = `postMessage({ type: "ready" }); onmessage = (e) => { if (e.data.id) postMessage({ id: e.data.id, json: ${JSON.stringify(reel)} }); };`;

let step = "";
setTimeout(() => { process.stderr.write(`stuck at ${step}\n`); process.exit(1); }, 150000).unref();
let missing = {}; // a part -> how many times it is a 404 when it is asked for
let absent = {};  // a part -> for how many openings of the page it is a 404 (Chrome can ask twice in one)
let asked = {};   // a path -> how many times it was asked for
let page = "";    // the page's own path
const server = http.createServer((q, r) => {
  const { pathname } = new URL(q.url, "http://x");
  asked[pathname] = (asked[pathname] || 0) + 1;
  const send = (status, type, body) => {
    r.writeHead(status, { "Content-Type": type, "X-Content-Type-Options": "nosniff", "Content-Security-Policy": csp,
                          "Cache-Control": status === 404 || type.startsWith("text/html") ? "no-store" : "public, max-age=14400" });
    r.end(body);
  };
  const part = pathname.startsWith(parts) ? pathname.slice(parts.length) : null;
  if (part && (asked[pathname] <= missing[part] || asked[page] <= absent[part])) { send(404, "text/html", "not found"); return; }
  if (part === "ruby-worker.js") { send(200, "text/javascript", WORKER); return; }
  const file = [pathname + (pathname.endsWith("/") ? "index.html" : ""), pathname + ".html"].map((p) => path.join(site, p))
    .find((p) => fs.existsSync(p) && fs.statSync(p).isFile());
  if (!file) { send(404, "text/html", "not found"); return; }
  let body = fs.readFileSync(file);
  if (pathname === "/assets/again.js") body = String(body).replace("[1, 3, 8, 20]", "[0.05, 0.05, 0.05, 0.05]");
  if (part === "sketch-engine.js") body = String(body).replace("[1000, 3000]", "[50, 50]");
  send(200, TYPES[path.extname(file)] || "application/octet-stream", body);
});
await new Promise((ok) => server.listen(0, "127.0.0.1", ok));
const base = `http://127.0.0.1:${server.address().port}`;
const c = await launch({ extraArgs: ["--enable-unsafe-swiftshader"] });

// Opens an address, waits until the page has been opened +opens+ times and
// +ready+ is true in it, then a little longer: nothing more may happen.
// Answers how often each path was asked for.
async function open(address, gone, ready, { opens = 1, tabKeepsCount = false, later = {} } = {}) {
  step = `${address} without ${JSON.stringify(gone)}`;
  await c.goto("about:blank");
  await c.send("Network.clearBrowserCache");
  if (!tabKeepsCount) { await c.goto(base + "/robots.txt"); await c.evaluate("sessionStorage.clear()"); await c.goto("about:blank"); }
  absent = gone;
  missing = later;
  asked = {};
  page = address.split("#")[0];
  await c.goto(base + address).catch(() => {}); // (it may open again while it loads)
  const at = Date.now();
  while (asked[page] < opens || !(await c.evaluate(`document.readyState === "complete" && ${ready}`).catch(() => false))) {
    if (Date.now() - at > 40000) throw new Error(`never: ${ready} at ${address}, asked ${JSON.stringify(asked)}`);
    await sleep(30);
  }
  await sleep(400);
  const count = (name) => asked[parts + name] || 0;
  return { opened: asked[page], address: await c.evaluate("location.pathname + location.hash"), ready: await c.evaluate(ready), count };
}
const brief = ({ opened, address, ready }, more = {}) => ({ opened, address, ready, ...more });
const status = `document.getElementById("status").textContent`;
const lead = (name) => `!!(document.styleSheets.length && window.${name})`;
const code = "#code=" + Buffer.from("show circle(3), crt: true\n").toString("base64url");
const result = {};
try {
  await c.send("Network.enable");
  // All here: opened once.
  result.fine = brief(await open("/", {}, lead("AsobiSite")));
  // A script of the page, once; a style, twice.
  result.script = brief(await open("/playground" + code, { "playground.js": 1 }, `${lead("AsobiSketch")} && !!document.querySelector("#stage canvas")`, { opens: 2 }));
  result.style = brief(await open("/ja/", { "site.css": 2 }, `[...document.styleSheets].some((s) => (s.href || "").endsWith("/site.css"))`, { opens: 3 }));
  // Never: four tries, then the page stays as it is, also when it is opened once more in this tab.
  result.never = brief(await open("/guide", { "site.js": Infinity }, `!!document.querySelector("h1")`, { opens: 5 }));
  result.after = brief(await open("/guide", { "site.js": Infinity }, `!!document.querySelector("h1")`, { tabKeepsCount: true }));
  // What the page asks for later: again, without opening the page again.
  let r = await open("/playground" + code, {}, `!!document.querySelector("#stage canvas") && !!window.AsobiScreen`, { later: { "ruby-worker.js": 2 } });
  result.worker = brief(r, { asked: r.count("ruby-worker.js") });
  r = await open("/playground" + code, {}, `/Ruby could not be loaded/.test(${status})`, { later: { "ruby-worker.js": Infinity } });
  result.noWorker = brief(r, { asked: r.count("ruby-worker.js") });
  r = await open("/playground" + code, {}, `!!document.querySelector("#stage canvas") && !!window.AsobiScreen`, { later: { "screen.js": 1 } });
  result.screen = brief(r, { asked: r.count("screen.js") });
  r = await open("/playground" + code, {}, `/effects could not be loaded/.test(${status})`, { later: { "screen.js": Infinity } });
  result.noScreen = brief(r, { asked: r.count("screen.js"), picture: await c.evaluate(`!!document.querySelector("#stage canvas")`) });
  // The stage window: its own script, a module that one imports, the 3D view's, its worker.
  const flat = `!!document.querySelector("#black.clear")`;
  result.stage = {};
  for (const name of ["main.js", "flat.js", "reel-worker.js"]) {
    result.stage[name] = brief(await open("/stage#side", { ["stage/" + name]: 1 }, flat, { opens: 2 }));
  }
  r = await open("/stage#fog&bg=off", { "stage/stage3d.js": 1 }, flat, { opens: 2 });
  result.stage["stage3d.js"] = brief(r, { asked: r.count("stage/stage3d.js") });
  // A reel comes with this build's version.
  await open("/", {}, lead("AsobiSite"));
  result.reel = await c.evaluate(`(() => { AsobiSite.loadReel("r00000000", () => {}); return document.head.querySelector('script[src*="r00000000"]').getAttribute("src"); })()`);
  console.log(JSON.stringify(result));
} finally {
  c.close();
  server.close();
}
process.exit(0);
