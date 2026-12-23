// Starts Chrome and talks to it over the DevTools protocol (Node built-ins only).
// Shared by pixels.mjs and bench.mjs. Chrome is found at the usual macOS place,
// as google-chrome / chromium on Linux, or at $CHROME.
import { spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

const MAC = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const NAMES = ["google-chrome", "google-chrome-stable", "chromium", "chromium-browser"];

// The path of a Chrome we can run, or null.
export function findChrome() {
  if (process.env.CHROME) return fs.existsSync(process.env.CHROME) ? process.env.CHROME : null;
  if (fs.existsSync(MAC)) return MAC;
  for (const name of NAMES) {
    for (const dir of (process.env.PATH || "").split(path.delimiter)) {
      const p = path.join(dir, name);
      try { fs.accessSync(p, fs.constants.X_OK); return p; } catch {}
    }
  }
  return null;
}

export function needChrome() {
  const chrome = findChrome();
  if (!chrome) {
    console.error("Chrome not found. Install Google Chrome or Chromium, or set CHROME=/path/to/chrome.");
    process.exit(2);
  }
  return chrome;
}

// The folder of a built site's parts (its scripts and styles), from the
// site's root: "assets/0123456789ab". There is one (site/build.rb).
export function partsOf(site) {
  return "assets/" + fs.readdirSync(path.join(site, "assets")).find((name) => /^[0-9a-f]{12}$/.test(name));
}

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// Launches Chrome with a throwaway profile and a DevTools port picked by Chrome
// itself (port 0, read back from DevToolsActivePort). Answers { send, evaluate,
// on, close }. close() kills Chrome and removes the profile; it also runs at exit.
// profileIn: the folder to make the profile in (default: the system's temp folder).
export async function launch({ headless = true, width = 1280, height = 800, scale = 1, emulate = true, extraArgs = [], profileIn = os.tmpdir() } = {}) {
  const chromePath = needChrome();
  fs.mkdirSync(profileIn, { recursive: true });
  const profile = fs.mkdtempSync(path.join(profileIn, "asobi-chrome-"));
  const args = [
    ...(headless ? ["--headless=new"] : []),
    "--hide-scrollbars", "--no-first-run", "--no-default-browser-check", "--force-color-profile=srgb",
    "--disable-background-timer-throttling", "--disable-renderer-backgrounding", "--disable-backgrounding-occluded-windows",
    "--remote-debugging-port=0", `--user-data-dir=${profile}`, `--window-size=${width},${height}`,
    ...extraArgs, "about:blank",
  ];
  const chrome = spawn(chromePath, args, { stdio: "ignore", detached: false });
  let ws, closed = false;
  const close = () => {
    if (closed) return;
    closed = true;
    try { ws && ws.close(); } catch {}
    try { chrome.kill("SIGKILL"); } catch {}
    try { fs.rmSync(profile, { recursive: true, force: true, maxRetries: 5, retryDelay: 50 }); } catch {} // Chrome's helpers may still write
  };
  process.on("exit", close);
  for (const sig of ["SIGINT", "SIGTERM"]) process.on(sig, () => { close(); process.exit(130); });

  let port, target;
  for (let i = 0; i < 200 && !target; i++) {
    try {
      if (!port) port = +fs.readFileSync(path.join(profile, "DevToolsActivePort"), "utf8").split("\n")[0];
      target = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find((t) => t.type === "page");
    } catch {}
    if (!target) await sleep(100);
  }
  if (!target) { close(); throw new Error("Chrome did not start (no DevTools page)"); }

  ws = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => { ws.addEventListener("open", resolve); ws.addEventListener("error", () => reject(new Error("DevTools socket failed"))); });
  let id = 0;
  const waiting = {}, listeners = [];
  ws.addEventListener("message", (e) => {
    const m = JSON.parse(e.data);
    if (m.id && waiting[m.id]) { waiting[m.id](m); delete waiting[m.id]; }
    else if (m.method) for (const l of listeners) l(m);
  });
  const send = (method, params = {}) => new Promise((resolve, reject) => {
    const i = ++id;
    waiting[i] = (r) => (r.error ? reject(new Error(method + ": " + r.error.message)) : resolve(r.result));
    ws.send(JSON.stringify({ id: i, method, params }));
  });
  const on = (fn) => listeners.push(fn);
  // Runs an expression in the page; answers its value (awaits promises). Throws on a page exception.
  const evaluate = async (expression) => {
    const r = await send("Runtime.evaluate", { expression, returnByValue: true, awaitPromise: true });
    if (r.exceptionDetails) throw new Error("page: " + (r.exceptionDetails.exception?.description || r.exceptionDetails.text));
    return r.result?.value;
  };
  await send("Page.enable");
  await send("Runtime.enable");
  // emulate: false keeps the real window and display scale (a visible run).
  if (emulate) await send("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor: scale, mobile: false });

  // Loads a URL and waits for the load event.
  const goto = async (url) => {
    const loaded = new Promise((resolve) => { const h = (m) => { if (m.method === "Page.loadEventFired") { listeners.splice(listeners.indexOf(h), 1); resolve(); } }; listeners.push(h); });
    await send("Page.navigate", { url });
    await loaded;
  };
  return { send, evaluate, on, goto, close, chromePath };
}
