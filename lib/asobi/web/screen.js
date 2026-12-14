/* asobi: the screen effects (crt, chromatic, glitch, pixelated, feedback) for
 * the pages whose Reel has a "screen" field (DESIGN.md section 16, "④ の細部").
 * Stage 4 writes it; until then there are no effects (AsobiScreen.ok is false).
 */
(function (g) {
  "use strict";
  g.AsobiScreen = { ok: false };
})(typeof window !== "undefined" ? window : globalThis);
