// Cloudflare Pages Function: GET /stars answers {"stars":45}, the stars asobi
// has on GitHub, for the GitHub button at the top of every page. The site asks
// for the visitors, so their browsers never talk to GitHub, and the answer is
// kept for an hour. GitHub limits how often an address may ask without a key,
// and Cloudflare's addresses are shared: when it says no, shields.io (the
// badges of the README) is asked. With no number at all the answer is 503 and
// the button stays a plain link (site.js).

const HOUR = 3600;
const SOURCES = [
  ["https://api.github.com/repos/Hayato1031/asobi", (d) => d.stargazers_count],
  ["https://img.shields.io/github/stars/Hayato1031/asobi.json", (d) => (/^\d+$/.test(d.value) ? Number(d.value) : null)]
];

export async function countStars(get = fetch) {
  for (const [url, read] of SOURCES) {
    try {
      const res = await get(url, {
        headers: { Accept: "application/json", "User-Agent": "stars-button" },
        signal: AbortSignal.timeout(3000)
      });
      const stars = res.ok ? read(await res.json()) : null;
      if (Number.isInteger(stars) && stars >= 0) return stars;
    } catch {
      // too slow, unreachable or not JSON: ask the next one
    }
  }
  return null;
}

export async function onRequestGet({ request, waitUntil }) {
  const cache = globalThis.caches?.default;
  const key = new Request(new URL("/stars", request.url));
  const kept = await cache?.match(key);
  if (kept) return kept;

  const stars = await countStars();
  const res = Response.json(stars === null ? { error: "no number right now" } : { stars }, {
    status: stars === null ? 503 : 200,
    headers: { "Cache-Control": stars === null ? "no-store" : `public, max-age=${HOUR}`, "X-Robots-Tag": "noindex" }
  });
  if (cache && stars !== null) waitUntil(cache.put(key, res.clone()));
  return res;
}
