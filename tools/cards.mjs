// Draws the pictures for links to the gallery's pieces in headless Chrome
// (tools/cards.rb runs it with a list of what to draw):
//
//   node tools/cards.mjs LIST.json
//
// Each piece is drawn by the site's own player, stopped a third of the way
// into its loop, with its sliders (and the knobs of a MIDI controller) in the
// middle and, when it listens to a song, a loud moment of one. The logo goes
// on top, at the bottom right.
// A piece with `hits` (OSC addresses) is drawn while those keep arriving; with
// `meter` it is the live view's own look instead, with the L meter and no logo
// (and with a pretend controller whose knobs turn, when it listens to MIDI).
import fs from "node:fs";
import http from "node:http";
import path from "node:path";
import { launch, partsOf } from "../test/web/chrome-lib.mjs";

const { site, out, flower, pieces } = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
const parts = partsOf(site);
const AT = 0.3;
const TYPES = { ".js": "text/javascript", ".html": "text/html; charset=utf-8" };

// The page one card is drawn on: the picture without the player's own notes, and the logo.
function page({ key, light, background, size: [w, h], meter }) {
  const ink = light ? "#15151a" : "#ffffff", paper = background.join(",");
  return `<!doctype html><meta charset="utf-8"><style>
html, body { margin: 0; }
#card { position: relative; width: ${w}px; height: ${h}px; overflow: hidden; background: rgb(${paper}); }
#picture { position: absolute; inset: 0; }
${meter ? "#logo, .asobi-listen" : ".asobi-listen, .asobi-note, .asobi-corner"} { display: none !important; }
#logo { position: absolute; right: 0; bottom: 0; padding: 70px 40px 32px 90px; display: flex; align-items: center; gap: 13px; color: ${ink};
  font: 800 50px/1 system-ui, -apple-system, sans-serif; letter-spacing: -0.045em;
  background: radial-gradient(ellipse 100% 100% at 100% 100%, rgba(${paper},.94) 0%, rgba(${paper},.86) 48%, rgba(${paper},0) 100%); }
#logo svg { width: 48px; height: 53px; display: block; }
#logo span { position: relative; top: -3px; }
</style><div id="card"><div id="picture"></div><div id="logo">${flower}<span>asobi</span></div></div>
<script>window.asobiReel = (key, reel) => { window.reel = reel; };</script>
${["check", "paint", "player", "screen"].map((name) => `<script src="/${parts}/${name}.js"></script>`).join("\n")}
<script src="/reels/${key}.js"></script>`;
}

// Runs in the page. The player follows a lead (as the stage window does), so
// the clock, the sliders and the song are what this says they are.
function draw(at, hits, meter) {
  const values = window.reel.values || {}, id = "card", n = values.bands || 0;
  const controller = { name: "My controller", state: "connected" };
  if (meter && values.midi) {
    navigator.permissions.query = async () => ({ state: "granted" });
    navigator.requestMIDIAccess = async () => ({ inputs: new Map([["1", controller]]) });
  }
  const player = AsobiPlayer.mount(document.getElementById("picture"), { controls: false, knobs: false, keys: meter, language: "en" });
  player.update(window.reel);
  if (hits) {
    player.osc({ on: 4568 });
    setInterval(() => hits.forEach((a) => player.osc({ a })), 20);
  } else if (meter) {
    setInterval(() => values.midi.forEach((name, i) => {
      const [kind, number] = name.split(":"); // the knobs at about a half, and the pad at rest
      if (kind === "cc") controller.onmidimessage?.({ data: [0xb0, +number, 76 - i * 12], timeStamp: performance.now() });
    }), 20);
  }
  if (meter) document.dispatchEvent(new KeyboardEvent("keydown", { key: "l", code: "KeyL", bubbles: true }));
  if (hits || meter) return true;
  const bands = Array.from({ length: n }, (_, i) => Math.min(1, 0.25 + 0.75 * Math.abs(Math.sin(i * 0.55 + 1)) * (1 - (i / n) * 0.45)));
  const said = [
    { type: "clock", id, origin: performance.timeOrigin, paused: at, hidden: false },
    { type: "values", id, sliders: Object.fromEntries((values.sliders || []).map((name) => [name, 0.5])), mouse: null,
      midi: (values.midi || []).map((name) => [name, name.startsWith("cc:") ? 0.5 : 0]) }
  ];
  if (window.reel.song) said.push({ type: "sound", id, mic: null, music: { beat: at - 0.06, volume: 0.8, low: 0.9, mid: 0.6, high: 0.6, pitch: 0.5, bands } });
  return said.every((message) => player.follow(message));
}

const server = http.createServer((request, response) => {
  const url = new URL(request.url, "http://127.0.0.1");
  const piece = url.pathname === "/card" && pieces.find((p) => p.id === url.search.slice(1));
  const file = path.join(site, path.normalize(url.pathname));
  if (!piece && !(fs.existsSync(file) && fs.statSync(file).isFile())) return response.writeHead(404).end();
  response.writeHead(200, { "Content-Type": piece ? TYPES[".html"] : TYPES[path.extname(file)] || "application/octet-stream" });
  response.end(piece ? page(piece) : fs.readFileSync(file));
});
await new Promise((ready) => server.listen(0, "127.0.0.1", ready));

const left = [...pieces], failed = [];
await Promise.all(Array.from({ length: Math.min(3, left.length) }, async () => {
  const chrome = await launch({ width: 1200, height: 630 });
  const errors = [];
  chrome.on((m) => { if (m.method === "Runtime.exceptionThrown") errors.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text); });
  for (let piece; (piece = left.shift());) {
    errors.length = 0;
    const [width, height] = piece.size;
    await chrome.send("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor: 1, mobile: false });
    await chrome.goto(`http://127.0.0.1:${server.address().port}/card?${piece.id}`);
    const ok = await chrome.evaluate(`(${draw})(${AT * (piece.every || 4)}, ${JSON.stringify(piece.hits || null)}, ${!!piece.meter})`);
    await new Promise((done) => setTimeout(done, 400)); // a few frames: the screen effects come with the second
    const { data } = await chrome.send("Page.captureScreenshot", { format: "png" });
    fs.writeFileSync(path.join(out, piece.file), Buffer.from(data, "base64"));
    if (!ok || errors.length) failed.push(`${piece.id}: ${errors[0] || "the player did not take the moment"}`);
  }
  chrome.close();
}));
server.close();
if (failed.length) console.error(failed.join("\n"));
process.exit(failed.length ? 1 : 0);
