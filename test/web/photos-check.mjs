// A person's own files on the pages that run sketches (site/assets/files.js, in
// the playground and on the page a shared link opens) in headless Chrome:
//
//   node test/web/photos-check.mjs _site input.json
//
// input.json: { still: a still Canvas reel, reels: { code: JSON of its Reel },
//   files: { name: { path, photo: what Asobi::Web.read_photo says of it,
//   bytes and copy: the file's and its copy's, base64, quarters: its colours as
//   it is seen, "RGBW" } }, mark: words that are in the photos and must stay there }.
// Serves the built site with its own Content-Security-Policy, and a pretend
// ruby-worker.js (no ruby.wasm, no network) that answers like pretend-files.js.
// Files are chosen with the button and dropped as a hand does it. Prints what
// the pages showed, saved and handed on as JSON; test/playground_test.rb checks
// it. Exits with 2 when there is no Chrome (chrome-lib.mjs).
import fs from "node:fs";
import http from "node:http";
import path from "node:path";
import { pathToFileURL } from "node:url";
import { launch, partsOf } from "./chrome-lib.mjs";
import pretend from "./pretend-files.js";

const [dir, inputFile] = process.argv.slice(2);
const { still, reels, files, mark } = JSON.parse(fs.readFileSync(inputFile, "utf8"));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const csp = fs.readFileSync(path.join(dir, "_headers"), "utf8").match(/Content-Security-Policy: (.*)/)[1];
const TYPES = { ".html": "text/html; charset=utf-8", ".js": "text/javascript", ".css": "text/css", ".svg": "image/svg+xml", ".png": "image/png", ".jpg": "image/jpeg" };
const WORKER = `${pretend.answer}
  const still = ${JSON.stringify(still)}, reels = ${JSON.stringify(reels)}, files = ${JSON.stringify(files)}, songs = {}, photos = {};
  const read = (name, bytes) => {
    const file = files[name];
    if (!file || !file.photo || btoa(String.fromCharCode(...bytes)) !== file.bytes) return { error: "not what is in " + name };
    return { ...file.photo, bytes: Uint8Array.from(atob(file.copy), (c) => c.charCodeAt(0)) };
  };
  postMessage({ type: "ready" });
  onmessage = ({ data: m }) => {
    if (m.type === "song") songs[m.name] = m.id;
    else if (m.type === "photo") photos[m.name] = m.photo;
    else if (m.type === "read") postMessage({ id: m.id, photo: read(m.name, m.bytes) });
    else postMessage({ id: m.id, json: reels[m.code] || JSON.stringify(answer(m.code, songs, photos, still)) });
  };`;
const nowhere = []; // what a page asked for that is not there
const server = http.createServer((q, r) => {
  const { pathname } = new URL(q.url, "http://x");
  const send = (status, type, body) => { r.writeHead(status, { "Content-Type": type, "X-Content-Type-Options": "nosniff", "Content-Security-Policy": csp }); r.end(body); };
  if (/^\/assets\/[0-9a-f]{12}\/ruby-worker\.js$/.test(pathname)) { send(200, "text/javascript", WORKER); return; }
  const file = [pathname, pathname + ".html"].map((p) => path.join(dir, p)).find((p) => fs.existsSync(p) && fs.statSync(p).isFile());
  if (!file) { nowhere.push(pathname); send(404, "text/html", "not found"); return; }
  const body = fs.readFileSync(file);
  send(200, TYPES[path.extname(file)] || "application/octet-stream", body);
});
await new Promise((ok) => server.listen(0, "127.0.0.1", ok));
const base = `http://127.0.0.1:${server.address().port}`;

const c = await launch({ extraArgs: ["--enable-unsafe-swiftshader"] }); // the stage window is 3D, also on a computer without a graphics card
const errors = [], asked = [];
c.on((m) => {
  if (m.method === "Runtime.exceptionThrown") errors.push(m.params.exceptionDetails.exception?.description || m.params.exceptionDetails.text);
  if (m.method === "Runtime.consoleAPICalled" && /^(?:warning|error)$/.test(m.params.type)) errors.push(m.params.args.map((a) => a.value ?? a.description).join(" "));
  if (m.method === "Network.requestWillBeSent") asked.push(m.params.request.url);
});
await c.send("Network.enable");
await c.send("Page.setInterceptFileChooserDialog", { enabled: true });
// What the page does, noted down on every page and in every frame: the options
// of each player and the Reel it shows, each Blob that gets an address, each
// picture read, what the page's own rules forbid.
await c.send("Page.addScriptToEvaluateOnNewDocument", { source: `
  const by = (id) => document.getElementById(id), seen = (e) => !!e && e.getClientRects().length > 0;
  window.players = [], window.blobs = [], window.read = [], window.forbidden = [];
  addEventListener("securitypolicyviolation", (e) => forbidden.push(e.blockedURI));
  { let api; Object.defineProperty(window, "AsobiPlayer", { get: () => api, set: (given) => {
      api = { ...given, mount: (host, options) => { const player = given.mount(host, options), note = { host, options, reel: null };
        players.push(note);
        return { ...player, update: (reel) => { note.reel = reel; return player.update(reel); } }; } }; } });
    const address = URL.createObjectURL;
    URL.createObjectURL = (blob) => { const url = address.call(URL, blob); blobs.push({ blob, url }); return url; };
    const src = Object.getOwnPropertyDescriptor(HTMLImageElement.prototype, "src");
    Object.defineProperty(HTMLImageElement.prototype, "src", { ...src, set(url) { read.push(url); src.set.call(this, url); } }); }
  // The middle of each quarter of picture +i+ on a player's canvas (pretend-files.js draws it 80 wide):
  // R, G, B or W for red, green, blue or white (the paper, too), x for any other colour, "-" for none yet.
  window.quarters = ({ host, reel }, i) => {
    const canvas = host.querySelector("canvas.asobi-canvas"), [k, x, y] = AsobiPaint.fit(reel.view, canvas.width, canvas.height);
    return [[-20, -20], [20, -20], [-20, 20], [20, 20]].map(([right, down]) => {
      const color = [...canvas.getContext("2d").getImageData(x + k * (100 * i + right), y + k * down, 1, 1).data].map((v) => (v > 220 ? 1 : v < 35 ? 0 : 2));
      return { "1,0,0,1": "R", "0,1,0,1": "G", "0,0,1,1": "B", "1,1,1,1": "W", "0,0,0,0": "-" }[color] || "x";
    }).join("");
  };
  const base64 = async (blob) => btoa(String.fromCharCode(...new Uint8Array(await blob.arrayBuffer())));` });

const until = async (what) => {
  for (let i = 0; i < 600; i++) { if (await c.evaluate(what).catch(() => false)) return; await sleep(50); }
  throw new Error("never: " + what + " at " + await c.evaluate("location.href") + "\n" + JSON.stringify([await look().catch(String), errors, nowhere]) + "\n" + new Error().stack);
};
const hash = (code) => "#code=" + Buffer.from(code).toString("base64url");
const codeOf = (link) => Buffer.from(/#code=([^&]*)/.exec(link)[1], "base64url").toString();
const open = async (address, { width = 1280, height = 800 } = {}) => {
  await c.goto("about:blank");
  await c.send("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor: 1, mobile: false });
  await c.goto(address.startsWith("file:") ? address : base + address);
};
// Which file a Blob is the copy of ("cat.jpg"), or the file itself of ("cat.jpg itself").
const nameOf = (data) => Object.keys(files).map((n) => (data === files[n].copy ? n : data === files[n].bytes ? n + " itself" : null)).find(Boolean) || null;
// The pictures of what player +n+ of a window shows: the src in the Reel, what is at the
// address its player is given for it (a Blob; in a saved page, the src itself), and what of
// it is on the canvas: looked at until it is what the file has (its quarters in input.json;
// one of the site's own: any colours), for 10 s at most.
const pictures = async (n = 0, win = "window") => {
  const list = await c.evaluate(`(async () => { const { players, blobs, quarters } = ${win}, note = players[${n}], { options, reel } = note;
    if (!reel || reel.error) return null;
    const colors = new Map(${JSON.stringify(Object.values(files).map((f) => [f.copy, f.quarters]))});
    return Promise.all((reel.images || []).map(async ({ src, turn }, i) => {
      const url = options?.image ? options.image(src) : src, one = blobs.find((b) => b.url === url), inside = /^data:([^;]+);base64,(.*)$/.exec(url);
      const type = one ? one.blob.type : inside?.[1], data = one ? await base64(one.blob) : inside?.[2], right = colors.get(data);
      let drawn;
      for (let t = 0; t < 200; t++) {
        drawn = quarters(note, i);
        if (right ? drawn === right : !/[-W]/.test(drawn)) break;
        await new Promise((r) => setTimeout(r, 50));
      }
      return { src: inside ? "data" : src, turn: turn || 1, url: one ? "blob" : inside ? "data" : url, type, data, drawn };
    })); })()`);
  return list && list.map(({ data, type, ...p }) => (data ? { ...p, src: p.src.replace(/[0-9a-f]{12}$/, "ID"), type, copy: nameOf(data) } : p));
};
const look = async () => ({ ...(await c.evaluate(`({ code: by("code") ? by("code").value : by("view-code").textContent, error: (() => { const e = document.querySelector("#stage .asobi-error.asobi-on") || (seen(by("view-error")) && by("view-error")); return e ? e.textContent : null; })(),
  status: by("status").textContent, button: seen(by("choose")) })`)), pictures: await pictures().catch(() => null) });
const shows = (n) => until(`players.length > 0 && players[0].reel && !players[0].reel.error && (players[0].reel.images || []).length === ${n}`);
const names = (n) => `JSON.stringify((players[0].reel.images || []).map((i) => i.src))`;
const middle = async (selector) => c.evaluate(`(() => { const r = document.querySelector("${selector}").getBoundingClientRect(); return { x: r.left + r.width / 2, y: r.top + r.height / 2 }; })()`);
const click = async (selector) => { const at = await middle(selector); for (const type of ["mousePressed", "mouseReleased"]) await c.send("Input.dispatchMouseEvent", { type, ...at, button: "left", clickCount: 1 }); };
const paths = (list) => list.map((name) => files[name].path);
// The button, and the files taken in the window it opens.
const choose = async (...list) => {
  const opened = new Promise((ok) => c.on((m) => { if (m.method === "Page.fileChooserOpened") ok(m.params); }));
  await click("#choose");
  const { backendNodeId, mode } = await opened;
  await c.send("DOM.setFileInputFiles", { files: paths(list), backendNodeId });
  return mode;
};
const drag = async (type, at, list) => c.send("Input.dispatchDragEvent", { type, ...at, data: { items: [], files: paths(list), dragOperationsMask: 1 } });
const drop = async (selector, ...list) => {
  const at = await middle(selector), frame = `document.querySelector(".dropping") !== null`;
  await drag("dragEnter", at, list);
  await drag("dragOver", at, list);
  const over = await c.evaluate(frame);
  await drag("drop", at, list);
  return { over, after: await c.evaluate(frame) };
};
const write = (code) => c.evaluate(`(() => { const e = by("code"); e.focus(); e.select(); document.execCommand("insertText", false, ${JSON.stringify(code)}); })()`);
const changed = async (act) => { const was = await c.evaluate(names()); const got = await act(); await until(`players[0].reel && !players[0].reel.error && ${names()} !== ${JSON.stringify(was)}`); return got; };

const out = {};

// ---- the playground ------------------------------------------------------------
await open("/playground" + hash('show image("marbles.jpg", 80)\n'));
await shows(1);
out.start = await look();
out.mode = await changed(() => choose("cat.jpg"));
out.chosen = await look();
out.address = codeOf(await c.evaluate("location.href"));
// An edit that keeps the photo: it is not read again (nor would it be gone for a moment).
const were = await c.evaluate("read.length");
await write('show image("cat.jpg", 60)\n');
await until(`players[0].reel.code.includes("60")`);
out.edited = { ...(await look()), read: await c.evaluate("read.length") - were };
out.drop = await changed(() => drop(".play", "dog.png"));
out.dropped = await look();
await changed(() => c.evaluate(`by("undo").click()`));
out.undone = await look();
await changed(() => write('show image("dog.png") + image("cat.jpg").move(up: 40)\n'));
out.written = await look();
// kept beside: a player of its own, with the same files
await c.evaluate(`by("keep").click()`);
await until("players.length === 2 && players[1].reel");
out.beside = await pictures(1);

// Save HTML: opened from the disk, with nothing asked of anywhere.
const saved = async () => {
  await c.evaluate(`by("download").click()`);
  await until(`blobs.some((b) => /^text\\/html/.test(b.blob.type))`);
  return c.evaluate(`blobs.find((b) => /^text\\/html/.test(b.blob.type)).blob.text()`);
};
// (every Blob so far: the saved page is one, too)
out.blobs = (await c.evaluate(`Promise.all(blobs.map(async ({ blob }) => ({ type: blob.type, data: await base64(blob) })))`)).map(({ type, data }) => ({ type, copy: nameOf(data), mark: Buffer.from(data, "base64").includes(mark) }));
const html = await saved();
await c.evaluate(`by("share").click()`);
out.shared = codeOf(await c.evaluate(`new URL(by("share-x").href).searchParams.get("url")`));
await c.evaluate(`by("share").click()`);

// The stage window, in a frame of this page: its own player asks for the pictures.
await c.evaluate(`(() => { const f = document.createElement("iframe"); f.id = "window"; f.src = "/stage"; f.style.cssText = "position:fixed;right:0;bottom:0;width:320px;height:200px"; document.body.append(f); })()`);
const stage = `by("window").contentWindow`;
await until(`${stage}.players.length > 0 && ${stage}.players[0].reel && (${stage}.players[0].reel.images || []).length === 2`);
out.stage = await pictures(0, stage);
out.stageRead = await c.evaluate(`${stage}.read.length`); // (measured, and drawn on the 3D art)
out.stageForbidden = await c.evaluate(`${stage}.forbidden`);
// It makes an address only of a picture's Blob, and only for a picture of the Reel that is not the site's.
out.stageTakes = await c.evaluate(`(async () => {
  const { photosOf } = await import(${JSON.stringify("/" + partsOf(dir) + "/stage/reel-tools.js")}), png = new Blob(["x"], { type: "image/png" });
  const images = [["a", "user/a"], ["b", "assets/marbles.jpg"], ["c", "user/c"], ["d", "user/d"], ["e", "user/f"], ["g", "user/g"]].map(([id, src]) => ({ id, src }));
  return Object.keys(photosOf({ images }, { a: png, b: png, c: "https://example.com/x.png", d: new Blob(["x"], { type: "text/html" }), e: png, other: png }));
})()`);
await c.evaluate(`by("window").remove()`);

// A file no sketch can use: why, over the picture.
await choose("notes.txt");
await until(`players[0].reel.error`);
out.refused = await look();
await write('show image("cat.jpg")\n');
await shows(1);
out.after = await look();

// A new tab, or this one read again: only the code is left.
await c.evaluate("window.before = true; location.reload()");
await until(`!window.before && players.length > 0 && players[0].reel && players[0].reel.error`);
out.gone = await look();
out.stored = await c.evaluate(`(async () => ({ here: { ...localStorage }, tab: { ...sessionStorage }, databases: await indexedDB.databases(), caches: await caches.keys(), cookies: document.cookie }))()`);
out.forbidden = await c.evaluate("forbidden");

// OSC goes out only from the live view: L says so.
await open("/playground" + hash(Object.keys(reels)[0]));
await until("players.length > 0 && players[0].reel");
await c.evaluate("document.activeElement.blur()");
for (const type of ["keyDown", "keyUp"]) await c.send("Input.dispatchKeyEvent", { type, key: "l", code: "KeyL", windowsVirtualKeyCode: 76, ...(type === "keyDown" && { text: "l" }) });
const notes = `[...document.querySelectorAll(".asobi-note")].filter(seen).map((n) => n.textContent)`;
await until(`${notes}.length > 0`);
out.osc = { L: await c.evaluate(notes), error: (await look()).error };

// ---- the page a shared link opens ----------------------------------------------------
const link = hash('name = "mine.jpg"\nshow image(name, 80)\n');
const waits = `!by("view-error").hidden && !by("choose").hidden`;
await open("/view" + link);
await until(waits);
out.link = { ...(await look()), scripts: await c.evaluate(`[...document.scripts].map((s) => s.src.split("/").pop()).filter((s) => s === "files.js").length`) };
out.linkDrop = await drop("main", "cat.jpg");
await shows(1);
out.linkDropped = { ...(await look()), href: codeOf(await c.evaluate("location.href")), remix: codeOf(await c.evaluate(`by("remix").href`)) };
await drop("main", "dog.png"); // another one, in its place
await until(`players[0].reel.images[0].src !== ${JSON.stringify("user/" + files["cat.jpg"].photo.id)}`);
out.linkAgain = await look();
await drop("main", "notes.txt");
await until("players[0].reel.error");
out.linkRefused = (await look()).error;
out.linkBlobs = (await c.evaluate(`Promise.all(blobs.map(async ({ blob }) => base64(blob)))`)).map((data) => ({ copy: nameOf(data), mark: Buffer.from(data, "base64").includes(mark) }));

// on a phone, in Japanese: a song and a photo, one after the other; the photo comes too soon and waits
await open("/ja/view" + hash('play "my song.mp3"\nshow image("mine.jpg", 80)\n'), { width: 375, height: 700 });
await until(waits);
const phone = async () => ({ ...(await look()), over: await c.evaluate("document.documentElement.scrollWidth - innerWidth") });
out.phone = [await phone()];
await c.evaluate(`by("view-error").textContent = ""`);
await choose("cat.jpg");
await until(`${waits} && by("view-error").textContent !== ""`);
out.phone.push(await phone());
await choose("tune.mp3");
await shows(1);
out.phone.push(await phone());
out.phoneSong = await c.evaluate(`(() => { const { options, reel } = players[0]; return { src: reel.song.src.replace(/[0-9a-f]{12}$/, "ID"), url: options.song(reel.song.src).split(":")[0] }; })()`);

// both dropped at once
await open("/view" + hash('play "my song.mp3"\nshow image("mine.jpg", 80)\n'));
await until(waits);
await drop("main", "cat.jpg", "tune.mp3");
await shows(1);
out.both = { ...(await look()), song: await c.evaluate("!!players[0].reel.song") };

// ---- the row of buttons ----------------------------------------------------------------
out.bars = {};
for (const lang of ["", "/ja"]) {
  for (const width of [375, 1280]) {
    await open(lang + "/playground", { width });
    await until(`!by("download").disabled`);
    out.bars[(lang ? "ja" : "en") + width] = await c.evaluate(`(() => { const parts = [...document.querySelectorAll(".play-bar .small")].filter(seen).map((e) => e.getBoundingClientRect());
      return { rows: new Set(parts.map((r) => Math.round(r.top))).size, buttons: parts.length, out: parts.filter((r) => r.left < 0 || r.right > innerWidth).length,
               cut: [...document.querySelectorAll(".play-bar .small")].filter((e) => e.scrollWidth > e.clientWidth + 1).length, over: document.documentElement.scrollWidth - innerWidth }; })()`);
  }
}

out.elsewhere = [...new Set(asked.filter((url) => !url.startsWith(base) && !/^(?:blob:|data:|about:)/.test(url)))];
// (A picture made when the site was built is looked for first, and the stars are not in its files.)
out.nowhere = nowhere.filter((pathname) => !/^\/(?:stars|reels\/r[0-9a-f]{8}\.js)$/.test(pathname));

// ---- the saved page --------------------------------------------------------------------
const page = path.join(path.dirname(inputFile), "saved.html");
fs.writeFileSync(page, html);
asked.length = 0;
await open(pathToFileURL(page).href);
await until("players.length > 0 && players[0].reel");
out.saved = {
  error: await c.evaluate("players[0].reel.error"), pictures: await pictures(), mark: html.includes(mark) || html.includes(Buffer.from(mark).toString("base64").slice(4, -4)),
  addresses: /blob:|user\/[0-9a-f]{12}/.test(html), asked: asked.filter((url) => !/^(?:data:|blob:)/.test(url)).map((url) => url.split("/").pop())
};

out.errors = errors;
console.log(JSON.stringify(out));
c.close();
process.exit(0);
