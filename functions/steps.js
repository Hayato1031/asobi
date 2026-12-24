// Cloudflare Pages Function: POST /steps adds one to a day's total of a step
// taken in the playground or on a shared sketch's page (site/assets/steps.js
// sends it: {"what":"copy","entry":"remix","lang":"en","time":"1m"}).
// The table (site/steps.sql) has only those four names, the day and how many:
// no address, no browser, no code, no link. Anything but the names below is
// refused, so nothing else can get in. Without the database (binding STEPS:
// previews, and before it is made) it answers and keeps nothing.

const PLAY = ["open", "code", "knobs", "copy", "x", "share_code", "share_knobs", "share_same"];
// Where a visit came in, and the steps it can take.
export const STEPS = {
  shared: ["view"], // a shared sketch's page
  remix: PLAY,      // the playground, from Remix
  piece: PLAY,      // from a piece of the gallery
  home: PLAY,       // from the home page's stage
  doc: PLAY,        // from an example on another page
  link: PLAY,       // a link with a sketch, from outside
  plain: PLAY       // without a sketch
};
export const TIMES = ["10s", "1m", "5m", "later"]; // since the visit began: up to that long
const KEYS = ["entry", "lang", "time", "what"];
const LIMIT = 200; // characters

const ADD = `INSERT INTO steps (day, what, entry, lang, time, n) VALUES (?, ?, ?, ?, ?, 1)
  ON CONFLICT (day, what, entry, lang, time) DO UPDATE SET n = n + 1`;

// The step in the text of a request, or null.
export function readStep(text) {
  if (text.length > LIMIT) return null;
  let step;
  try {
    step = JSON.parse(text);
  } catch {
    return null;
  }
  if (!step || typeof step !== "object" || Object.keys(step).sort().join() !== KEYS.join()) return null;
  const { what, entry, lang, time } = step;
  const known = Object.hasOwn(STEPS, entry) && STEPS[entry].includes(what) && ["en", "ja"].includes(lang) && TIMES.includes(time);
  return known ? { what, entry, lang, time } : null;
}

// The day in Japan, "2026-12-24".
export function dayOf(now) {
  return new Date(now + 9 * 3600 * 1000).toISOString().slice(0, 10);
}

export async function onRequestPost({ request, env }) {
  const answer = (status) => new Response(null, { status, headers: { "Cache-Control": "no-store" } });
  if (request.headers.get("Origin") !== new URL(request.url).origin) return answer(403);
  if (Number(request.headers.get("Content-Length")) > LIMIT) return answer(400);
  const step = readStep(await request.text());
  if (!step) return answer(400);
  if (!env.STEPS) return answer(204);
  try {
    await env.STEPS.prepare(ADD).bind(dayOf(Date.now()), step.what, step.entry, step.lang, step.time).run();
  } catch {
    return answer(503); // the database is full for today or away: the step is lost, the page does not care
  }
  return answer(204);
}
