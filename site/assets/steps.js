/* asobi site: how far a visit gets, on the playground and on a shared
 * sketch's page. Each step is told to the site itself (/steps:
 * functions/steps.js), which only adds one to that day's total.
 *
 * What goes out is four names and nothing else: the step, where the visit
 * came in, the page's language, and how long it took ("1m": up to a minute).
 * Never the code, a link or a part of one, the sliders, a file's name, a
 * song or an error. Nothing says who it was: no id is made. This tab
 * remembers which steps it has told (sessionStorage), so each counts once
 * for a visit: also over a reload, the other language, and from a shared
 * sketch into Remix.
 *
 * Steps (functions/steps.js has the list):
 *   view        a shared sketch is on the screen
 *   open        the playground is open (from Remix: entry "remix")
 *   code        a hand changed the code, and that code made a picture
 *   knobs       a hand moved a slider or turned a switch
 *   copy, x     the link is on the clipboard; X's page for a post was opened
 *   share_code, share_knobs, share_same
 *               copy or x, after the code was changed, after only the
 *               sliders or switches were, or with neither
 *
 * Told only on the site itself (data-site of this script), and never by a
 * browser that a program drives. A browser that has opened
 * /playground?count=off is not counted either, until ?count=on.
 */
(function () {
  "use strict";
  var KEY = "asobi-steps", OFF = "asobi-steps-off";
  var html = document.documentElement;
  var script = document.currentScript;
  // The pages a visit goes on from. A shared sketch and its Remix are one
  // visit, and the other language of /remix is /playground with the sketch.
  var VISITS = { view: ["view", "remix"], remix: ["view", "remix", "playground"], playground: ["playground", "remix"] };

  // A page's name: "view", "remix", "playground", "examples/knob-flower", "" (home).
  function nameOf(path) { return path.replace(/^\/(ja(\/|$))?/, "").replace(/\.html$/, ""); }
  var here = nameOf(location.pathname);

  function get(kind, key) { try { return window[kind].getItem(key); } catch (e) { return null; } }
  function put(kind, key, value) {
    try {
      if (value === null) window[kind].removeItem(key); else window[kind].setItem(key, value);
      return true;
    } catch (e) { return false; }
  }

  // ---- "do not count this browser" ------------------------------------------
  var choice = /[?&]count=(on|off)(&|$)/.exec(location.search);
  if (choice) {
    var kept = put("localStorage", OFF, choice[1] === "off" ? "1" : null), ja = html.lang === "ja";
    history.replaceState(null, "", location.pathname + location.hash);
    window.alert(!kept ? (ja ? "このブラウザーには覚えておけませんでした。" : "This browser could not remember that.")
      : choice[1] === "off" ? (ja ? "このブラウザーは、もう数えません。" : "This browser is not counted any more.")
      : (ja ? "このブラウザーを、また数えます。" : "This browser is counted again."));
  }

  var counted = Object.prototype.hasOwnProperty.call(VISITS, here) && !!script && location.origin === script.getAttribute("data-site") &&
    !navigator.webdriver && !!navigator.sendBeacon && get("localStorage", OFF) === null;

  // ---- the visit -------------------------------------------------------------
  // { page, entry, at (ms), done: [steps told], moved: a slider was moved on the shared page }
  var visit = null;
  function load() {
    var was = null;
    try { was = JSON.parse(get("sessionStorage", KEY)); } catch (e) { was = null; }
    return was && Array.isArray(was.done) ? was : null;
  }
  function save() { put("sessionStorage", KEY, JSON.stringify(visit)); }

  // The page of this site that led here, or null.
  function cameFrom() {
    try {
      var u = new URL(document.referrer);
      return u.origin === location.origin ? nameOf(u.pathname) : null;
    } catch (e) { return null; }
  }

  function entry(from) {
    if (here !== "playground") return here === "view" ? "shared" : "remix";
    if (!/[#&]code=/.test(location.hash)) return "plain";
    return from === null ? "link" : from === "" ? "home" : /^examples(\/|$)/.test(from) ? "piece" : "doc";
  }

  function begin() {
    var nav = performance.getEntriesByType("navigation")[0], from = cameFrom(), was = load(), pages = VISITS[here];
    var goesOn = was && pages.indexOf(was.page) >= 0 && ((nav && nav.type !== "navigate") || (from !== null && pages.indexOf(from) >= 0));
    // (The menu's link to the playground has no sketch: that is a visit of its own.)
    if (here === "playground" && was && was.page === "remix" && !/[#&]code=/.test(location.hash)) goesOn = false;
    visit = goesOn ? was : { at: Date.now(), done: [], moved: false };
    if (!goesOn || here !== "playground") visit.entry = entry(from);
    visit.page = here;
    save();
    if (here === "view") return; // (view.js tells it once there is a picture)
    took("open");
    if (visit.moved) took("knobs"); // moved on the shared page, and taken along
  }

  function time() {
    var s = (Date.now() - visit.at) / 1000;
    return s <= 10 ? "10s" : s <= 60 ? "1m" : s <= 300 ? "5m" : "later";
  }

  function took(what) {
    if (!counted) return;
    visit = load() || visit; // (another page of this visit may have gone on: Remix, and back)
    if (visit.done.indexOf(what) >= 0) return;
    visit.done.push(what);
    save();
    navigator.sendBeacon("/steps",
      JSON.stringify({ what: what, entry: visit.entry, lang: html.lang === "ja" ? "ja" : "en", time: time() }));
  }

  function did(what) { return visit.done.indexOf(what) >= 0; }

  window.AsobiSteps = {
    took: took,
    // "copy" or "x"
    shared: function (how) {
      if (!counted) return;
      took(how);
      took(did("code") ? "share_code" : did("knobs") ? "share_knobs" : "share_same");
    },
    // A hand moved a slider in box, or turned a switch (settings(): how the
    // picture is set now, as AsobiSketch.settings says it). What a script
    // sets, from a link say, is no hand.
    hands: function (box, settings) {
      if (!counted) return;
      var before = null;
      function moved() {
        if (here !== "view") { took("knobs"); return; }
        visit = load() || visit;
        visit.moved = true;
        save();
      }
      function on() { var set = settings() || {}; return JSON.stringify([set.k || [], set.p || []]); }
      box.addEventListener("input", function (e) { if (e.isTrusted && e.target.closest(".asobi-knobs")) moved(); });
      ["keydown", "pointerdown"].forEach(function (type) {
        window.addEventListener(type, function (e) {
          if (e.isTrusted && !e.repeat && !/^(TEXTAREA|INPUT)$/.test(e.target.tagName || "")) before = on();
        }, true);
      });
      ["keyup", "pointerup"].forEach(function (type) {
        window.addEventListener(type, function () {
          var was = before;
          before = null;
          if (was !== null) setTimeout(function () { if (on() !== was) moved(); }, 0);
        }, true);
      });
    },
    // Another sketch is coming to this tab: a new visit.
    over: function () { put("sessionStorage", KEY, null); }
  };
  if (counted) begin();
})();
