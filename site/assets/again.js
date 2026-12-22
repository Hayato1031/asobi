/* asobi site: opens the page again when one of its parts does not come.
 * The parts (the site's scripts and styles) are in assets/VERSION/, one folder
 * per build. After a deploy, Cloudflare's servers do not all have the new
 * files at the same moment: for a short while a page can be the new one and
 * one of its parts still a 404. Nobody keeps a 404, so opening the page again
 * a little later is enough.
 *
 * Every page loads this first, before any part, and under a fixed name (it is
 * there before and after a deploy; an old copy of it does no harm).
 *
 *   asobiAgain(url) -> true when the page will open again soon, because the
 *       part at +url+ did not come (for the ones a script asks for later);
 *       false when it will not, and the caller should go on without it
 */
(function () {
  "use strict";
  // Seconds to wait before each try. No more tries than this for one version
  // in one tab: a part that never comes must not keep the page reloading.
  var WAITS = [1, 3, 8, 20];
  var coming = false;

  function again(url) {
    var part = /\/assets\/([0-9a-f]{12})\//.exec(String(url)), key, tries;
    if (!part || !/^https?:$/.test(location.protocol)) return false;
    if (navigator.onLine === false) return false; // nothing would come: keep what is here
    if (coming) return true;
    key = "asobi-again-" + part[1];
    try {
      tries = Number(sessionStorage.getItem(key)) || 0;
      if (tries >= WAITS.length) return false;
      sessionStorage.setItem(key, String(tries + 1));
    } catch (e) { return false; } // it cannot count here, so it could not stop
    coming = true;
    setTimeout(function () { location.reload(); }, WAITS[tries] * 1000);
    return true;
  }
  window.asobiAgain = again;

  // A script or a style in the page's own HTML (such an error does not bubble,
  // but it is heard here on its way down).
  window.addEventListener("error", function (e) {
    var el = e.target;
    if (el && (el.tagName === "SCRIPT" || el.tagName === "LINK")) again(el.src || el.href);
  }, true);
})();
