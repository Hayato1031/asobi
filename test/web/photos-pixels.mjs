// Photos in headless Chrome (DESIGN.md section 18, 写真とロゴ).
//
//   node test/web/photos-pixels.mjs LIVE_URL PHOTO_ID SONG_ID SAVED_HTML
//
// LIVE_URL is a live view (asobi live) of a Canvas reel with a photo and a
// song, SAVED_HTML a page saved of such a picture. Prints a JSON object:
//   flat, side, stage  the four colours of the photo's squares on the canvas
//                      of the live view, its side view and its stage window
//   saved              the same of the saved page, opened with the network cut,
//                      and asked: what it asked for besides itself
//   own, other         whether the photo and the song load in a page of the
//                      live view's and in one of another address (the photo
//                      also as an <object>, which tells what an <img> does not)
// test/live_test.rb runs it.
import http from "node:http";
import path from "node:path";
import { launch } from "./chrome-lib.mjs";

const [live, photo, song, saved] = process.argv.slice(2);
const other = http.createServer((q, a) => a.setHeader("Content-Type", "text/html").end("<!doctype html><title>another site</title>"));
await new Promise((r) => other.listen(0, "127.0.0.1", r));
const chrome = await launch({ width: 400, height: 400 });

// Once the player's canvas shows something else than its background, the
// colours in the middle of the quarters of that; null after 15 seconds.
const quarters = () => chrome.evaluate(`(async () => {
  for (const until = Date.now() + 15000; Date.now() < until; await new Promise((r) => setTimeout(r, 50))) {
    const c = document.querySelector("canvas.asobi-canvas");
    if (!c || !c.width || !c.height) continue;
    const { data } = c.getContext("2d").getImageData(0, 0, c.width, c.height), paper = data.slice(0, 4).join();
    let x0 = c.width, y0 = c.height, x1 = -1, y1 = -1;
    for (let i = 0; i < data.length; i += 4) {
      if (data.slice(i, i + 4).join() === paper) continue;
      const x = i / 4 % c.width, y = (i / 4 - x) / c.width;
      x0 = Math.min(x0, x); x1 = Math.max(x1, x); y0 = Math.min(y0, y); y1 = Math.max(y1, y);
    }
    const at = (u, v) => [...data.slice(4 * (Math.round(y0 + v * (y1 - y0)) * c.width + Math.round(x0 + u * (x1 - x0)))).slice(0, 3)];
    if (x1 >= 0) return [at(1 / 4, 1 / 4), at(3 / 4, 1 / 4), at(1 / 4, 3 / 4), at(3 / 4, 3 / 4)];
  }
  return null;
})()`);
const loads = () => chrome.evaluate(`(async () => {
  const photo = ${JSON.stringify(`${live}image/${photo}`)}, song = ${JSON.stringify(`${live}song/${song}`)};
  const load = (tag, src, there) => new Promise((r) => {
    const e = document.createElement(tag);
    e.addEventListener(there, () => r("shown"));
    e.addEventListener("error", () => r("refused"));
    if (tag !== "object") return e.src = src;
    e.data = src;
    document.body.append(e);
  });
  return { photo: await load("img", photo, "load"), song: await load("audio", song, "loadedmetadata"), object: await load("object", photo, "load") };
})()`);
const press = (key) => chrome.evaluate(`document.dispatchEvent(new KeyboardEvent("keydown", { key: ${JSON.stringify(key)}, bubbles: true }))`);

const out = {};
try {
  await chrome.goto(live);
  out.flat = await quarters();
  out.own = await loads();
  await press("3");
  await chrome.evaluate("new Promise((r) => setTimeout(r, 300))");
  out.side = await quarters();
  await chrome.goto(live + "stage");
  out.stage = await quarters();
  await chrome.goto(`http://localhost:${other.address().port}/`); // (another port alone is the same site, with the same cache)
  out.other = await loads();

  const asked = [];
  chrome.on((m) => { if (m.method === "Network.requestWillBeSent") asked.push(m.params.request.url); });
  await chrome.send("Network.enable");
  await chrome.send("Network.emulateNetworkConditions", { offline: true, latency: 0, downloadThroughput: 0, uploadThroughput: 0 });
  await chrome.goto("file://" + path.resolve(saved));
  out.saved = await quarters();
  out.asked = asked.filter((url) => !/^(file|data|blob):/.test(url));
} finally {
  chrome.close();
  other.close();
}
console.log(JSON.stringify(out));
process.exit(0);
