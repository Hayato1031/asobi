/* asobi site: plays the live examples while they are on screen, and the
 * small things around them (time readouts, where-you-are, copy, code).
 *
 * Each picture is already on the page as its picture at 0 seconds (plain
 * SVG, written by Ruby). One that moves, reacts or has screen effects has
 * data-reel: its reel lives in reels/<key>.js, a script that registers
 * itself (so this also works when the page is opened straight from
 * file://), and the player draws it over the SVG while it is in view.
 */
(function () {
  "use strict";
  var html = document.documentElement;
  var root = html.getAttribute("data-root") || "";
  var lang = html.lang === "ja" ? "ja" : "en";
  // Clean page addresses on the web; ".html" when the files are opened from the disk.
  var ext = location.protocol === "file:" ? ".html" : "";
  var reels = {}, waiting = {}, requested = {};
  var still = window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  // Where a reel's song and its pictures are (the player's song and image
  // options, asked for every reel that has some). The reel keeps the src as
  // Ruby wrote it, "assets/beat.wav" for the song the site ships: only
  // assets/<name> becomes a URL from this page's root, so it is found from
  // /ja/ too. Anything else: no song, no picture.
  var SHIPPED = /^assets\/[\w-][\w.-]{0,254}$/;
  function fileUrl(src) { return typeof src === "string" && SHIPPED.test(src) ? root + src : null; }

  // The page's clock starts when it mounts its first player: player.js draws
  // every Canvas reel on that clock (from its T0, the same moment), and the
  // readouts count on it too. Sliders only with data-knobs (PAGE_KNOBS in
  // build.rb); never the buttons.
  var t0 = null;
  var knobs = html.hasAttribute("data-knobs");
  function mount(host) {
    if (t0 === null) t0 = performance.now();
    var options = { controls: false, keys: false, language: lang, song: fileUrl, image: fileUrl };
    if (knobs) options.knobs = true;
    return AsobiPlayer.mount(host, options);
  }
  // Seconds on the page's clock (0 before the first player).
  function clock(now) { return t0 === null ? 0 : ((now === undefined ? performance.now() : now) - t0) / 1000; }
  // "2.4": seconds in a loop of +every+, in tenths, as the readouts show them.
  // Never below 0.0: a frame's time can be a moment before its clock started.
  function inLoop(seconds, every) {
    seconds = seconds > 0 ? seconds : 0;
    return (Math.floor((every > 0 ? seconds % every : seconds) * 10) / 10).toFixed(1);
  }

  // A reel's name is its code's, and the same code can be drawn differently by
  // another asobi: so it is asked for with this build's version, the name of
  // the folder this script is in (see Builder#write_parts in site/build.rb).
  var here = document.currentScript && document.currentScript.src;
  var version = /\/assets\/([0-9a-f]{12})\//.exec(here || "");

  // reels/<key>.js calls this.
  window.asobiReel = function (key, reel) {
    reels[key] = reel;
    (waiting[key] || []).forEach(function (fn) { fn(reel); });
    delete waiting[key];
  };

  function loadReel(key, done, failed) {
    if (reels[key]) { done(reels[key]); return; }
    (waiting[key] = waiting[key] || []).push(done);
    if (requested[key]) return;
    requested[key] = true;
    var s = document.createElement("script");
    s.src = root + "reels/" + key + ".js" + (version ? "?v=" + version[1] : "");
    s.async = true;
    s.onerror = function () { requested[key] = false; delete waiting[key]; if (failed) failed(); };
    document.head.appendChild(s);
  }

  // The frame a player shows a SVG reel at: the same rule as player.js
  // (seconds since it was mounted, times fps, wrapped round the frame count).
  function frameAt(t0, fps, count, now) {
    return Math.floor(((now - t0) / 1000) * (fps > 0 ? fps : 1)) % count;
  }
  function pad(n, count) {
    var s = String(n), w = String(count).length;
    while (s.length < w) s = "0" + s;
    return s;
  }

  // Readouts ("2.4") next to playing pictures: one shared loop. A counter
  // { el, from, every } shows the seconds since from (ms) in its loop.
  var counters = [];
  var counting = 0;
  function countLoop(now) {
    counters.forEach(function (c) {
      var f = inLoop((now - c.from) / 1000, c.every);
      if (c.el.textContent !== f) c.el.textContent = f;
    });
    counting = counters.length ? requestAnimationFrame(countLoop) : 0;
  }
  function addCounter(c) { counters.push(c); if (!counting) counting = requestAnimationFrame(countLoop); }
  function removeCounter(el) { counters = counters.filter(function (c) { return c.el !== el; }); }

  // Keep the actual link up to date for clicks, new tabs and copied links.
  var languageLink = document.querySelector("a[data-keep-hash]");
  function setLanguageHash(hash) {
    if (languageLink) languageLink.hash = hash;
  }
  setLanguageHash(location.hash);
  window.addEventListener("hashchange", function () { setLanguageHash(location.hash); });

  window.AsobiSite = {
    loadReel: loadReel, language: lang, root: root, still: still,
    mount: mount, clock: clock, inLoop: inLoop, fileUrl: fileUrl,
    frameAt: frameAt, pad: pad, addCounter: addCounter, removeCounter: removeCounter,
    setLanguageHash: setLanguageHash
  };

  // ---- pictures a hand can set (sliders, switches) --------------------------
  // How such a picture is set stays when it leaves the screen (its player
  // goes) and goes with its code into the playground: a link that opens the
  // code of a picture has data-of, the picture's data-reel. A picture that
  // came with settings (a piece someone sent) has them in data-set, and so has
  // its link. (A page with such a picture loads sketch-engine.js: layout.)
  //   pic._set: as AsobiSketch.settings says it, once the picture has played
  function setNow(pic) {
    return pic._player && window.AsobiSketch ? AsobiSketch.settings(pic._player, pic._reel) : pic._set;
  }
  function setAgain(pic) {
    if (!window.AsobiSketch) return;
    var link = pic._set === undefined ? "&set=" + (pic.getAttribute("data-set") || "") : AsobiCodeURL.withSettings("", pic._set);
    var set = AsobiCodeURL.settings(link);
    if (set) AsobiSketch.setTo(pic._player, pic, pic._reel, set);
  }
  function setupSets() {
    // (pointerdown: for a new tab, or the link copied from its menu, too)
    function carry(e) {
      var a = e.target.closest && e.target.closest("a[data-of]");
      var pic = a && document.querySelector('.pic[data-reel="' + a.getAttribute("data-of") + '"]');
      if (!pic || !pic._player && pic._set === undefined) return; // never played here: the link is right as it came
      a.hash = AsobiCodeURL.withSettings(a.hash, setNow(pic));
    }
    document.addEventListener("pointerdown", carry, true);
    document.addEventListener("click", carry, true);
  }

  // ---- pictures: play while on screen --------------------------------------
  function setupPictures() {
    var pics = document.querySelectorAll(".pic[data-reel]");
    if (!pics.length || !window.AsobiPlayer || !("IntersectionObserver" in window) || still) return;

    function start(pic) {
      pic._want = true;
      if (pic._player) return;
      loadReel(pic.getAttribute("data-reel"), function (reel) {
        if (!pic._want || pic._player) return;
        var host = document.createElement("div");
        host.className = "pic-live";
        host.setAttribute("aria-hidden", "true");
        pic.appendChild(host);
        pic._player = mount(host);
        pic._player.update(reel);
        pic._reel = reel;
        setAgain(pic);
        pic.classList.add("is-live");
        // A Canvas reel is on the page's clock; a SVG reel counts from its mount.
        var el = pic.parentNode.querySelector("[data-t]"), every = Number(pic.getAttribute("data-every"));
        if (el && every > 0) { pic._t = el; addCounter({ el: el, from: reel.asobi === "canvas" ? t0 : performance.now(), every: every }); }
      });
    }
    function stop(pic) {
      pic._want = false;
      if (!pic._player) return;
      pic._set = setNow(pic);
      pic._player.destroy();
      pic._player = null;
      pic.classList.remove("is-live");
      if (pic._t) { removeCounter(pic._t); pic._t.textContent = "0.0"; pic._t = null; } // the SVG under it is at 0 s
      var host = pic.querySelector(".pic-live");
      if (host) host.remove();
    }
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (e) { e.isIntersecting ? start(e.target) : stop(e.target); });
    }, { rootMargin: "150px 0px" });
    Array.prototype.forEach.call(pics, function (p) { io.observe(p); });
  }

  // ---- where you are: the sidebar follows the reading -------------------------
  function setupSpy() {
    var nav = document.querySelector("[data-spy]");
    if (!nav || !("IntersectionObserver" in window)) return;
    var links = {};
    Array.prototype.forEach.call(nav.querySelectorAll('a[href^="#"]'), function (a) { links[a.getAttribute("href").slice(1)] = a; });
    var targets = document.querySelectorAll("[data-spy-target]");
    var visible = {};
    var current = null;
    function mark() {
      var best = null;
      Array.prototype.forEach.call(targets, function (t) { if (visible[t.id] && !best) best = t; });
      if (!best || best === current) return;
      current = best;
      Array.prototype.forEach.call(nav.querySelectorAll('[aria-current="true"]'), function (a) { a.removeAttribute("aria-current"); });
      var link = links[best.id];
      if (link) {
        link.setAttribute("aria-current", "true");
        var group = best.closest(".group");
        if (group && links[group.id]) links[group.id].setAttribute("aria-current", "true");
        var box = nav.getBoundingClientRect(), r = link.getBoundingClientRect();
        if (nav.scrollHeight > nav.clientHeight && (r.top < box.top + 40 || r.bottom > box.bottom - 40)) {
          nav.scrollTop += r.top - box.top - nav.clientHeight / 3;
        }
      }
    }
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (e) { visible[e.target.id] = e.isIntersecting; });
      mark();
    }, { rootMargin: "-80px 0px -55% 0px" });
    Array.prototype.forEach.call(targets, function (t) { io.observe(t); });
  }

  // ---- copy buttons and code toggles --------------------------------------------
  function setupButtons() {
    document.addEventListener("click", function (e) {
      var copy = e.target.closest && e.target.closest("[data-copy]");
      if (copy) {
        var text = document.getElementById(copy.getAttribute("data-copy")).textContent;
        var label = copy.textContent;
        var done = function () { copy.textContent = copy.getAttribute("data-copied"); setTimeout(function () { copy.textContent = label; }, 1800); };
        if (navigator.clipboard && navigator.clipboard.writeText) navigator.clipboard.writeText(text).then(done, function () {});
        return;
      }
      var toggle = e.target.closest && e.target.closest("[data-toggle-code]");
      if (toggle) {
        var piece = toggle.closest(".piece");
        var on = !piece.classList.contains("show-code");
        piece.classList.toggle("show-code", on);
        toggle.setAttribute("aria-expanded", on ? "true" : "false");
      }
    });
  }

  // ---- how to install: start with the visitor's own system -----------------------
  // The switch itself is radios and CSS, and starts at Mac. A phone (Android says
  // Linux, too) stays there, and so does a choice that the browser kept.
  function setupInstall() {
    var chosen = document.querySelector(".install-on :checked");
    if (!chosen || !chosen.defaultChecked || /android/i.test(navigator.userAgent)) return;
    var name = (navigator.userAgentData && navigator.userAgentData.platform) || navigator.platform || "";
    var system = /^win/i.test(name) ? "windows" : /^linux/i.test(name) ? "linux" : "";
    if (system) document.getElementById("install-" + system).checked = true;
  }

  // ---- the menu of a small screen (the button only shows there: site.css) -----
  // Esc, a press outside, following a link and leaving the menu with Tab close it.
  function setupMenu() {
    var bar = document.querySelector(".top"), button = bar && bar.querySelector(".menu-btn"), menu = bar && bar.querySelector(".menu");
    if (!button || !menu) return;
    function isOpen() { return bar.classList.contains("menu-open"); }
    function set(open) {
      bar.classList.toggle("menu-open", open);
      button.setAttribute("aria-expanded", open ? "true" : "false");
    }
    button.addEventListener("click", function () { set(!isOpen()); });
    menu.addEventListener("click", function (e) { if (e.target.closest("a")) set(false); });
    document.addEventListener("pointerdown", function (e) { if (isOpen() && !menu.contains(e.target) && !button.contains(e.target)) set(false); });
    document.addEventListener("keydown", function (e) {
      if (e.key !== "Escape" || !isOpen()) return;
      set(false);
      button.focus();
    });
    bar.addEventListener("focusout", function (e) {
      if (isOpen() && e.relatedTarget && !menu.contains(e.relatedTarget) && e.relatedTarget !== button) set(false);
    });
    window.addEventListener("pageshow", function () { set(false); }); // back to a page kept as it was left
  }

  // ---- the stars on the GitHub button --------------------------------------------
  // The number comes from the site itself (functions/stars.js), never from
  // GitHub. Without one (opened from the disk, or no answer) nothing shows and
  // the button is a plain link.
  function setupStars() {
    var box = document.querySelector("[data-stars]");
    if (!box || !window.fetch || location.protocol === "file:") return;
    fetch(root + "stars").then(function (r) { return r.ok ? r.json() : null; }).then(function (d) {
      if (!d || !(d.stars >= 0)) return;
      box.querySelector("b").textContent = Number(d.stars).toLocaleString("en");
      box.hidden = false;
    }).catch(function () {});
  }

  // ---- WebMCP: expose read & navigation tools to AI agents when supported ----
  function registerWebMCP(tools) {
    var contexts = [document.modelContext, navigator.modelContext].filter(function (c, i, a) {
      return c && typeof c.registerTool === "function" && a.indexOf(c) === i;
    });
    if (!contexts.length) return;

    var ac = typeof AbortController === "function" ? new AbortController() : null;
    if (ac) window.addEventListener("pagehide", function () { ac.abort(); }, { once: true });
    var opts = ac ? { signal: ac.signal } : undefined;

    contexts.forEach(function (ctx) {
      tools.forEach(function (tool) {
        try {
          var res = opts ? ctx.registerTool(tool, opts) : ctx.registerTool(tool);
          if (res && typeof res.catch === "function") res.catch(function () {});
        } catch (e) {}
      });
    });
  }

  function setupWebMCP() {
    var page = document.documentElement.getAttribute("data-page") || "index";

    function jsonResult(data, isError) {
      var out = { content: [{ type: "text", text: JSON.stringify(data, null, 2) }] };
      if (isError) out.isError = true;
      return out;
    }
    // A page (or its Markdown) in this page's language, from any page of the site.
    function address(file) { return new URL(root + (lang === "ja" ? "ja/" : "") + file, location.href).href; }

    registerWebMCP([
      {
        name: "asobi_get_page_summary",
        description: "Return metadata, Markdown mirror URL, llms.txt URL, and Ruby code examples shown on the current asobi documentation page.",
        inputSchema: { type: "object", properties: {} },
        execute: function () {
          var markdown = document.querySelector('link[rel="alternate"][type="text/markdown"]'); // (a shared sketch's page has none)
          var examples = Array.prototype.slice.call(document.querySelectorAll("pre.code")).slice(0, 20).map(function (el) {
            return el.textContent.trim();
          });
          return jsonResult({
            title: document.title,
            lang: lang,
            page: page,
            url: location.href,
            markdownUrl: markdown ? markdown.href : null,
            llmsTxtUrl: new URL(root + "llms.txt", location.href).href,
            examplesCount: examples.length,
            examples: examples
          });
        }
      },
      {
        name: "asobi_lookup_word",
        description: "Look up an asobi Ruby word (e.g. to_art, petal, spin, orbit) and return its reference URL and details if on the reference page.",
        inputSchema: {
          type: "object",
          properties: { word: { type: "string", description: "Word name such as to_art, circle, in_ring, or spin." } },
          required: ["word"]
        },
        execute: function (args) {
          var word = String((args && args.word) || "").trim();
          if (!word) return jsonResult({ error: "word is required" }, true);
          // A word's place on the reference page (AsobiSite.anchor in site/build.rb); an operator's: the page.
          var id = /^[a-z_][a-z0-9_]*:?$/.test(word) ? word.replace(":", "") : "";
          var el = page === "reference" && id ? document.getElementById(id) : null;
          var sig = el && el.querySelector(".signature");
          var sum = el && el.querySelector(".summary");
          return jsonResult({
            word: word,
            referenceUrl: address("reference" + ext + (id ? "#" + id : "")),
            markdownReferenceUrl: address("reference.md"),
            signature: sig ? sig.textContent.trim() : null,
            summary: sum ? sum.textContent.trim() : null
          });
        }
      },
      {
        name: "asobi_open_in_playground",
        description: "Build a shareable Playground URL for an asobi Ruby sketch and optionally navigate to it.",
        inputSchema: {
          type: "object",
          properties: {
            code: { type: "string", description: "Complete Ruby sketch using asobi words ending with show." },
            navigate: { type: "boolean", description: "Set true to navigate the browser to the playground with this sketch." }
          },
          required: ["code"]
        },
        execute: function (args) {
          var code = String((args && args.code) || "");
          if (!code.trim()) return jsonResult({ error: "code is required" }, true);
          var target = address("playground" + ext + "#code=" + AsobiCodeURL.encode(code));
          if (args && args.navigate) location.href = target;
          return jsonResult({ url: target, code: code });
        }
      }
    ]);
  }

  window.AsobiWebMCP = { register: registerWebMCP };

  function setup() { setupPictures(); setupSets(); setupSpy(); setupButtons(); setupInstall(); setupMenu(); setupStars(); setupWebMCP(); }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", setup);
  else setup();
})();
