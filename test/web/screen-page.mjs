// The page the screen-effect tools open (screen-check.mjs, screen-look.mjs,
// screen-bench.mjs): a server on a free port of 127.0.0.1 that answers a few
// files under the site's Content-Security-Policy (scripts only from the page's
// own address: no eval, no inline script, no blob: worker), and Chrome on it.
// Node built-ins only; Chrome as chrome-lib.mjs finds it.
import fs from "node:fs";
import http from "node:http";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { launch } from "./chrome-lib.mjs";

const here = path.dirname(fileURLToPath(import.meta.url));
export const ROOT = path.resolve(here, "../..");
export const WEB = path.join(ROOT, "lib/asobi/web");
// The site's policy (site/build.rb) without the places it adds for Ruby and analytics.
export const CSP = "default-src 'self'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; " +
  "media-src 'self' data: blob:; worker-src 'self'; object-src 'none'; base-uri 'self'";

const TYPES = { ".js": "text/javascript", ".html": "text/html", ".json": "application/json" };

// Serves files: { "/name": a path on disk, or { body, type } }. "/" is a page that loads
// every .js file in the order given. Answers { base, close }.
export async function serve(files) {
  const scripts = Object.keys(files).filter((k) => k.endsWith(".js"));
  const index = `<!doctype html><meta charset="utf-8"><title>asobi screen</title><body style="margin:0;background:#000">` +
    scripts.map((s) => `<script src="${s}"></script>`).join("");
  const server = http.createServer((req, res) => {
    const name = new URL(req.url, "http://x").pathname;
    let f = name === "/" ? { body: index, type: "text/html" } : files[name];
    if (typeof f === "string") f = fs.existsSync(f) ? { body: fs.readFileSync(f), type: TYPES[path.extname(f)] } : null;
    if (!f) { res.writeHead(404); res.end("not found"); return; }
    const body = Buffer.from(f.body);
    res.writeHead(200, { "content-type": (f.type || "text/plain") + "; charset=utf-8", "content-length": body.length,
      "cache-control": "no-store", "content-security-policy": CSP });
    res.end(body);
  });
  await new Promise((r) => server.listen(0, "127.0.0.1", r));
  return { base: `http://127.0.0.1:${server.address().port}`, close: () => server.close() };
}

// Opens the page in Chrome (headless unless visible) and answers { chrome, base, gl, close },
// gl: the WebGL renderer's name, or null when no WebGL could be made. Headless Chrome on a
// machine without a GPU may have no WebGL: then it tries once more with SwiftShader (software).
export async function open(files, { visible = false, width = 1280, height = 800, profileIn } = {}) {
  const server = await serve(files);
  let chrome, gl = null;
  for (const extra of visible ? [[]] : [[], ["--use-angle=swiftshader", "--enable-unsafe-swiftshader"]]) {
    chrome = await launch({ headless: !visible, width, height, emulate: !visible, extraArgs: extra, ...(profileIn ? { profileIn } : {}) });
    await chrome.goto(server.base + "/");
    gl = await chrome.evaluate(`(() => {
      if (!window.AsobiScreen || !AsobiScreen.ok) return null;
      const gl = AsobiScreen._gl(), d = gl.getExtension("WEBGL_debug_renderer_info");
      return d ? gl.getParameter(d.UNMASKED_RENDERER_WEBGL) : gl.getParameter(gl.RENDERER);
    })()`);
    if (gl) break;
    chrome.close();
  }
  return { chrome, base: server.base, gl, close: () => { chrome.close(); server.close(); } };
}
