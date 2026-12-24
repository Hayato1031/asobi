/* asobi playground: code on one side, the picture on the other.
 * Ruby runs in the browser with ruby.wasm (sketch-engine.js, which the page a
 * shared link opens uses too).
 * The code lives in the address (#code=<base64url>), so a reload keeps it.
 * Share hands out the same code at the address that only shows it (view.js),
 * and Remix there opens this page again, at remix.html (the same bytes).
 * Anyone can write that code, so whatever an engine answers is untrusted:
 * a Canvas reel goes through AsobiCheck (check.js), an SVG reel
 * (renderer: :svg) through AsobiSafeReel (safe-reel.js), before the player
 * sees it or a file is saved from it (see fromEngine).
 * A song file the person chooses ("Choose song", or dropped on the page)
 * stays in this tab: see "songs chosen on this page" below.
 * Undo, and the picture kept in the corner to compare with ("Keep beside"),
 * have a section of their own below: "Undo" and "a picture kept beside".
 */
(function () {
  "use strict";
  // The count of steps (steps.js). Without it, the page works the same.
  var Steps = window.AsobiSteps || { took: function () {}, shared: function () {}, hands: function () {}, over: function () {} };
  var cfg = JSON.parse(document.getElementById("play-config").textContent);
  var U = cfg.ui;
  var CodeURL = window.AsobiCodeURL;
  var editor = document.getElementById("code");
  var stage = document.getElementById("stage");
  var statusEl = document.getElementById("status");
  var viewEl = document.getElementById("play-view");
  var undoBtn = document.getElementById("undo");
  var keepBtn = document.getElementById("keep");
  var besideEl = document.getElementById("beside");        // the corner a kept picture plays in
  var besideBox = document.getElementById("beside-stage"); // its player goes in here
  var selftest = /[?&]selftest=1\b/.test(location.search);

  // The player asks songSource where a Reel's song plays from (see "songs
  // chosen on this page"): the Reel itself keeps the src it was checked with.
  var player = AsobiPlayer.mount(stage, { controls: true, keys: true, language: cfg.lang,
                                         song: function (src) { return songSource({ src: src }); } });
  var playerT0 = performance.now(); // the player's own clock starts at mount and never resets

  // ---- the stage window: a second window that shows code and picture big ----
  // It only receives (BroadcastChannel "asobi-stage"); Ruby, sound and
  // reactions stay here. While no stage window is listening this costs
  // nothing. A stage counts as alive while its hello / here was heard within
  // the last 6 s (they come as messages, which a hidden page still gets).
  // The stage gets the code as typed, the error, and the Reel on show
  // (without the song, which plays here). It checks the Reel as this page
  // does (check.js or AsobiSafeReel) and plays it by its own clock, so this
  // page does no work per frame for it. A Canvas reel's moments come from
  // the player here: on every hello and here, player.lead(post) sends the
  // clock, the values and the reacts (then, for 5 s, what changes and the
  // sound heard), which the stage's player follows (DESIGN.md section 16,
  // 窓どうしのメッセージ; those types sit beside the site's own on this channel).
  // Only an SVG Reel with reacting parts is
  // mirrored: then this page also sends a snapshot of its player's <svg>
  // whenever it changes (at most once per frame), so a click here shows
  // there; while this page is hidden (no animation frames), the stage plays
  // that Reel itself too, its parts at rest. Every shown Reel gets a seq
  // (this page's own prefix, then a count); a hello names the seq the stage
  // has, so a big Reel goes over once, not with every hello. visibility
  // tells the stage when to play by itself and when to mirror again.
  // The Reel itself goes on a channel of its own ("asobi-stage-reel"), which
  // only the stage's worker listens to: its text (tens of MB for a big Reel)
  // never reaches the stage's main thread, where its copies and their garbage
  // collection would stop the picture for a moment.
  var channel = null, reelChannel = null, aliveUntil = 0, observer = null, observed = null;
  var sendQueued = false, watchTimer = 0, stageError = null;
  var reelPrefix = Math.random().toString(36).slice(2, 8), reelCount = 0, reelSeq = null, reelOnShow = null;
  var rawJson = typeof WeakMap === "function" ? new WeakMap() : null; // Reel -> the engine's JSON for it
  try { if (window.BroadcastChannel) channel = new BroadcastChannel("asobi-stage"); } catch (e) { channel = null; }
  try { if (channel) reelChannel = new BroadcastChannel("asobi-stage-reel"); } catch (e) { reelChannel = null; }

  function stageAlive() { return !!channel && performance.now() < aliveUntil; }
  function post(message) { try { channel.postMessage(message); } catch (e) { /* a closed channel: nothing to tell */ } }

  // The player's lead goes (back) to the stage window, while there is one.
  function leadStage() { if (stageAlive()) player.lead(post); }
  function postCode() { if (stageAlive()) post({ type: "code", code: editor.value }); }
  function postError() { if (stageAlive()) post({ type: "error", error: stageError }); }

  // The player's svg as standalone markup for the stage (which draws it as an image only).
  function serialisePicture() {
    var svg = stage.querySelector("svg.asobi-svg");
    var box = svg && svg.getAttribute("viewBox");
    if (!svg || !box) return null;
    var view = box.trim().split(/[\s,]+/).map(Number);
    if (view.length !== 4 || view.some(function (n) { return !isFinite(n); })) return null;
    var copy = svg.cloneNode(true);
    copy.setAttribute("xmlns", "http://www.w3.org/2000/svg");
    copy.removeAttribute("class");
    copy.removeAttribute("width");
    copy.removeAttribute("height");
    var rect = svg.querySelector("rect");
    return {
      type: "picture",
      svg: new XMLSerializer().serializeToString(copy),
      view: view,
      background: (rect && rect.getAttribute("fill")) || ""
    };
  }

  // The song as asobi writes it in a Reel's JSON (an SVG reel's after
  // "error", before "parts"; a Canvas reel's after "error" or "controls",
  // before "pending"), to take out of the text the stage gets.
  var SONG_JSON = /,"song":\{"id":"[A-Za-z0-9._-]{1,64}","src":"(?:assets\/[A-Za-z0-9._-]+|user\/[0-9a-f]{12})"(?:,"volume":-?[0-9][0-9.eE+-]*)?\}/;

  // The Reel on show, for the stage to play. A Reel from the engine goes as
  // the JSON text it came in (a big one is tens of MB: making it again would
  // stop this page), without its song: sound stays here, and nothing about
  // a song chosen on this page goes to the stage (the stage checks the Reel
  // again and drops any song that is left).
  function postReel() {
    if (!stageAlive() || !reelOnShow) return;
    var r = reelOnShow, json = rawJson && rawJson.get(r);
    if (json && json.indexOf('"song":{') !== -1) {
      json = json.replace(SONG_JSON, "");
      rawJson.set(r, json); // once per Reel, not with every hello
    }
    if (!json) {
      var copy = {};
      for (var k in r) if (k !== "song") copy[k] = r[k];
      json = JSON.stringify(copy);
    }
    // (A Canvas reel has no frames to count: its "frames", if any, is its table of frames parts.)
    var m = { type: "reel", seq: reelSeq, json: json, frames: r.frames ? r.frames.length : 1, fps: Number(r.fps) || 1,
              parts: !!r.parts, canvas: r.asobi === "canvas", at: Date.now() };
    try { (reelChannel || channel).postMessage(m); } catch (e) { /* a closed channel: nothing to tell */ }
  }

  // At most one picture per animation frame; the newest state wins.
  function queuePicture() {
    if (sendQueued) return;
    sendQueued = true;
    requestAnimationFrame(function () {
      sendQueued = false;
      if (!stageAlive()) { detach(); return; }
      var m = serialisePicture();
      if (m) post(m);
    });
  }

  // Pictures go to the stage only for an SVG Reel with reacting parts (it
  // plays the rest itself; a Canvas reel has no parts, see lead above).
  function mirrored() { return !!(reelOnShow && reelOnShow.parts); }

  function attach() {
    if (!mirrored()) { detach(); return; }
    var svg = stage.querySelector("svg.asobi-svg");
    if (!svg || (observer && observed === svg)) return;
    detach();
    observer = new MutationObserver(queuePicture);
    observer.observe(svg, { subtree: true, childList: true, attributes: true, characterData: true });
    observed = svg;
  }
  function detach() {
    if (observer) observer.disconnect();
    observer = observed = null;
  }

  // Every 2 s (the stage's heartbeat) check the stage is still there; once it
  // has been silent for 6 s, stop watching the picture.
  function watchStage() {
    if (stageAlive()) { watchTimer = setTimeout(watchStage, 2000); return; }
    watchTimer = 0;
    detach();
  }

  function hearStage() {
    aliveUntil = performance.now() + 6000;
    attach();
    if (!watchTimer) watchTimer = setTimeout(watchStage, 2000);
  }

  if (channel) {
    channel.onmessage = function (e) {
      var m = e.data;
      if (!m || typeof m !== "object") return;
      if (m.type === "here") { hearStage(); player.lead(post); return; }
      // A stage's bye has no id; one with an id is another playground's player leaving.
      if (m.type === "bye") { if (m.id === undefined) { aliveUntil = 0; detach(); } return; }
      if (m.type !== "hello") return;
      hearStage();
      post({ type: "setup", lang: cfg.lang, words: cfg.words, playground: location.href.split("#")[0], hidden: !!document.hidden });
      postCode();
      postError();
      if (m.seq !== reelSeq) postReel();
      var picture = mirrored() ? serialisePicture() : null;
      if (picture) post(picture);
      // The clock, values and reacts now: a stage that has just put up a new
      // Reel says hello (with the seq it has) and gets them again at once.
      player.lead(post);
    };
    window.addEventListener("pagehide", function () { post({ type: "bye" }); });
    if (document.addEventListener) {
      document.addEventListener("visibilitychange", function () {
        if (!stageAlive()) return;
        post({ type: "visibility", hidden: !!document.hidden });
        if (!document.hidden) attach();
      });
    }
  }
  var stageBtn = document.getElementById("stage-window");
  // A phone or tablet without a pointer has no second window to put it in.
  var touchOnly = !!(window.matchMedia && window.matchMedia("(hover: none) and (pointer: coarse)").matches);
  if (stageBtn) {
    if (!channel || touchOnly) stageBtn.hidden = true;
    else {
      stageBtn.hidden = false;
      // noopener: the stage gets a browsing context group of its own, so
      // (normally) its own process and main thread: its drawing cannot stall
      // this page and this page's work cannot stall it. The channel still
      // joins them. Each click opens another stage (two screens, two stages).
      stageBtn.addEventListener("click", function () {
        window.open(cfg.stage, "_blank", "popup,noopener,width=1280,height=720");
      });
    }
  }

  // A small truthful readout in the bar: which moment is on screen (an SVG
  // Reel: which frame of how many, and how long a loop is).
  var fcEl = document.getElementById("play-fc");
  var downloadBtn = document.getElementById("download");
  var onScreen = null;     // the checked Reel on screen (never an error Reel)
  // How the link says the sketch is set (sliders, switches), until its whole picture has it.
  var linkSet = CodeURL.settings(location.hash);
  var onScreenCode = null; // the code that made it
  var onScreenLook = null; // what it is (see look), worked out once
  // A motion's whole Reel is on its way while something else stays on
  // screen (its quick preview was not shown: see show).
  var pendingBuild = false;
  // What a checked Reel is: moving (it plays by the clock) and dynamic (more
  // than one still picture: saving makes asobi.html). A Canvas reel: what
  // AsobiPaint makes of it moves or reacts, or it has a song, screen effects
  // or values. An SVG Reel: more than one frame, reacting parts or a song.
  function look(reel) {
    if (reel.asobi !== "canvas") {
      var many = reel.frames.length > 1;
      return { moving: many, dynamic: !!(many || reel.parts || reel.song) };
    }
    var pic = null;
    try { pic = window.AsobiPaint ? AsobiPaint.prepare(reel) : null; } catch (e) { pic = null; }
    var moving = !pic || pic.moving; // (the page cannot draw it without the painter: count it as moving)
    return { moving: moving, dynamic: !!(moving || pic.reacts.length || reel.song || reel.screen || reel.values) };
  }
  function isDynamic() { return !!(onScreenLook && onScreenLook.dynamic); }
  function updateDownloadButton() {
    if (!downloadBtn) return;
    if (!onScreen) { downloadBtn.disabled = true; return; }
    downloadBtn.disabled = false;
    downloadBtn.textContent = (pendingBuild || onScreen.pending || isDynamic()) ? U.save_html : U.save_svg;
  }

  // ---- songs chosen on this page (play "my-song.mp3") --------------------
  // A song file chosen with "Choose song" or dropped on the playground never
  // leaves this tab: nothing is uploaded or stored. Ruby is told only its
  // name and an id made from the file (Asobi::Web.offer_song), and a Reel
  // names it "user/<id>". Only this page turns that into the file (a blob:
  // URL made from the File itself, see songSource), and only for a file it
  // was given: a link's code can write "user/<any id>", but then nothing
  // plays. The blob: URL never goes to Ruby, into the address, into a Reel
  // or to the stage.
  var userSongs = Object.create(null); // id -> { blobUrl, file, mime, name }, for this tab
  var offered = [];                    // [{ name, id }], oldest first: told to every new engine

  // Where a song of a checked Reel plays from on this page, or null (then it
  // does not play). A Reel keeps the src it was checked with (check.js and
  // AsobiSafeReel let the playground's through only as "assets/<file>" and
  // "user/<id>"): the player asks here for each song it is about to play
  // (mount's song option), and saving asks too.
  //   "assets/<file>": the site's own song, from this page's assets folder
  //                    (so it plays from /ja/ too)
  //   "user/<id>":     a song chosen on this page, from its file
  var SITE_SONG = /^assets\/[A-Za-z0-9_-][A-Za-z0-9._-]{0,254}$/;
  var USER_SONG = /^user\/([0-9a-f]{12})$/;
  function songSource(s) {
    var src = s && typeof s.src === "string" ? s.src : "", user = USER_SONG.exec(src);
    if (SITE_SONG.test(src)) return cfg.assets + s.src.slice(7);
    return user && userSongs[user[1]] ? userSongs[user[1]].blobUrl : null;
  }

  // A Reel with screen effects: until screen.js is here the picture is drawn
  // without them; then the player gets the same Reel again (a still one is
  // not drawn again by itself).
  function withScreen(reel) {
    if (window.AsobiScreen) return;
    AsobiSketch.loadScreen(cfg.parts).then(function () {
      if (!window.AsobiScreen) status(U.effects_failed, 8000);
      else if (onScreen === reel) player.update(reel);
    });
  }

  // Sets the picture on screen (of this Reel) as the link says, once.
  function setFromLink(reel) {
    if (!linkSet) return;
    AsobiSketch.setTo(player, stage, reel, linkSet, leadStage);
    if (!reel.pending) linkSet = null; // (a motion's first look: the whole one comes)
  }

  function show(reel, code) {
    // While something is on screen, a motion's quick preview (one still
    // frame, "pending") is not shown: the picture here and on the stage
    // goes on moving until the whole Reel comes, so an edit never freezes
    // it. (Before anything is on screen, the preview shows at once.)
    if (reel && !reel.error && reel.pending === true && onScreen !== null) {
      pendingBuild = true;
      updateDownloadButton();
      if (stageError !== null) {
        // The code works again: the error goes away, and the picture on
        // screen is shown once more (it goes on from the same moment).
        stageError = null;
        postError();
        player.update(onScreen);
      }
      return;
    }
    pendingBuild = false;
    player.update(reel);
    if (reel && !reel.error) setFromLink(reel);
    stageError = reel && reel.error ? String(reel.error) : null;
    postError();
    if (stageAlive()) attach();
    if (reel && !reel.error) {
      onScreen = reel;
      onScreenCode = typeof code === "string" ? code : null;
      onScreenLook = look(reel);
      updateDownloadButton();
      keepBtn.hidden = !!kept;
      reelOnShow = reel;
      reelSeq = reelPrefix + "-" + (++reelCount);
      postReel();
      if (stageAlive()) attach(); // watch the picture only when it is mirrored
      if (reel.screen) withScreen(reel);
    }
  }
  (function readout() {
    if (onScreen && fcEl) {
      var text;
      if (pendingBuild || onScreen.pending) text = "…"; // a motion's frames are on their way
      else if (onScreen.asobi === "canvas") {
        // No frames: the moment on the player's clock (0.1 s steps) while it
        // moves or has effects (they go by the clock too).
        if (onScreenLook.moving || onScreen.screen) text = (Math.floor((performance.now() - playerT0) / 100) / 10).toFixed(1) + "s";
        else text = onScreenLook.dynamic ? U.reacts : U.still;
      } else {
        var n = onScreen.frames.length;
        if (n < 2) text = onScreen.parts || onScreen.song ? U.reacts : U.still;
        else {
          var f = window.AsobiSite ? AsobiSite.pad(AsobiSite.frameAt(playerT0, Number(onScreen.fps), n, performance.now()), n) : "";
          text = f + "/" + n + " · " + U.every.replace("%s", String(Math.round(n / Number(onScreen.fps) * 10) / 10));
        }
      }
      if (fcEl.textContent !== text) fcEl.textContent = text;
    }
    requestAnimationFrame(readout);
  })();

  // ---- status line ---------------------------------------------------
  var statusTimer = 0;
  function status(text, linger) {
    clearTimeout(statusTimer);
    statusEl.textContent = text || "";
    statusEl.title = text || ""; // a long one is cut off in the bar
    if (text && linger) statusTimer = setTimeout(function () { statusEl.textContent = statusEl.title = ""; }, linger);
  }
  // A UI text with each %s filled in, in order (a value is taken as it is).
  function fill(text) {
    var values = Array.prototype.slice.call(arguments, 1);
    return String(text).replace(/%s/g, function () { return values.length ? String(values.shift()) : "%s"; });
  }

  // ---- the first picture, before Ruby is here ---------------------------
  var fromAddress = CodeURL.fromHash(location.hash);
  if (fromAddress !== null) editor.value = fromAddress;
  // For the count of steps (steps.js): the code this page began with, and
  // whether a hand has written since.
  var beganWith = editor.value, byHand = false;
  function beginWith(code) { beganWith = code; byHand = false; }
  var shownFor = null; // the code whose picture is on screen
  // The default sketch, and every example on the site, was drawn when the
  // site was built: show that picture at once, while Ruby downloads. It is
  // checked like the engine's (the page saves files from what it shows);
  // one that does not pass waits for Ruby.
  function showPrebuilt(code) {
    if (!window.AsobiSite) return;
    var key = code === cfg.defaultCode ? cfg.defaultKey : CodeURL.key(code);
    AsobiSite.loadReel(key, function (value) {
      var reel = AsobiSketch.checked(value);
      if (reel && !reel.error && shownFor === null && editor.value === code) { show(reel, code); shownFor = code; }
    });
  }
  showPrebuilt(editor.value);

  // A Reel from an engine (a JSON string) as the page may show it: parsed
  // once and checked (see sketch-engine.js), or an error Reel saying it was not shown.
  function fromEngine(json, code) {
    var value = null;
    try { value = typeof json === "string" ? JSON.parse(json) : null; } catch (e) { value = null; }
    var reel = AsobiSketch.checked(value);
    if (reel && !reel.error && rawJson) rawJson.set(reel, json); // the stage gets this text as it came (no second JSON.stringify)
    return reel || { error: U.blocked, code: code };
  }

  var engine = null, rubyFailed = false;
  // afterCrash: Ruby worked before and broke. Start a fresh engine of the same
  // kind; if that fails too, stop there (no restart loop, no switching).
  function boot(afterCrash) {
    status(U.loading_ruby);
    AsobiSketch.start(cfg, { lost: lost, again: afterCrash }).then(function (e) {
      engine = e;
      rubyFailed = false;
      // A new engine (the first, or one after a crash or a stop) knows no
      // song chosen on this page yet: tell it every one, before any run.
      offered.forEach(function (s) { e.offer(s.name, s.id); });
      status(U.ruby_ready, 2500);
      if (selftest || editor.value !== shownFor) request();
      drawKept();
    }, function (err) {
      rubyFailed = true;
      status(U.ruby_failed);
      if (window.console) console.error("asobi playground:", err);
    });
  }

  // The engine broke (Ruby crashed inside ruby.wasm): start a fresh one.
  // The newest code runs on it once it is ready (see boot); the code that
  // crashed waits until it is changed (see runAndShow).
  function lost() {
    engine = null;
    boot(true);
  }

  // ---- running -------------------------------------------------------------
  // Every edit is sent at once, without waiting for the run before it: the
  // engine skips work that a newer edit has made out of date. Answers can
  // still arrive late, so each run has a number and the screen only moves
  // forward: an answer older than the one on screen is dropped.
  var debounce = 0;
  var stuck = null;     // code that ran too long: not run again until it changes
  var newestRun = 0;    // the number of the newest run
  var onScreenRun = 0;  // the number of the run whose answer is on screen
  var running = 0;      // how many runs have no answer yet

  function request() {
    if (!engine) return;            // runs once Ruby is ready
    if (editor.value === stuck) return;
    runAndShow(editor.value);
  }

  // Show an answer of run number +run+ (of +code+), unless a newer run is already on screen.
  function showAnswer(run, reel, code) {
    if (run < onScreenRun) return false;
    onScreenRun = run;
    show(reel, code);
    return true;
  }

  // Run the code and show what comes back: a motion's preview first, then
  // the whole Reel. Resolves with the whole Reel (an object), or null when a
  // newer run made it out of date.
  function runAndShow(code) {
    var run = ++newestRun;
    running++;
    var hint = setTimeout(function () { status(U.running); }, 300);
    function quiet() {
      clearTimeout(hint);
      if (statusEl.textContent === U.running) status("");
    }
    function onFirst(json) {
      quiet();
      showAnswer(run, fromEngine(json, code), code);
    }
    return engine.run(code, cfg.lang, onFirst).then(function (json) {
      if (json === null) return null;
      var reel = fromEngine(json, code);
      if (showAnswer(run, reel, code) && !reel.error) {
        shownFor = code;
        if (byHand && code !== beganWith) Steps.took("code");
      }
      mark(reel);
      return reel;
    }, function (err) {
      if (err && err.restart) return null; // the engine is restarting; boot() runs the newest code again
      var message;
      if (err && err.timeout) {
        message = err.previewed ? U.too_slow_whole : U.too_slow;
        stuck = code;
        engine = null;
        boot();
      } else if (err && err.crashed) {
        message = U.crashed; // a fresh engine is already on its way (lost)
        stuck = code;
        if (window.console) console.error("asobi playground: Ruby crashed:", err.message);
      } else {
        message = String((err && err.message) || err);
      }
      showAnswer(run, { error: message, code: code }, code);
      mark({ error: "engine: " + String((err && err.message) || (err && err.crashed ? "crashed" : "timeout")) });
      return { error: message };
    }).then(function (reel) {
      quiet();
      if (!reel && run === newestRun && pendingBuild) {
        // No whole Reel is coming for the newest run: stop saying one is.
        pendingBuild = false;
        updateDownloadButton();
      }
      running--;
      drawKept();
      return reel;
    });
  }

  // ?selftest=1 : leave a marker for automated checks once Ruby has run.
  function mark(reel) {
    if (!selftest) return;
    var out = document.getElementById("selftest") || document.body.appendChild(document.createElement("output"));
    out.id = "selftest";
    out.hidden = true;
    var svg = !reel.error && reel.asobi !== "canvas" && reel.frames; // a Canvas reel has no frames of SVG
    out.textContent = JSON.stringify({
      error: reel.error || null,
      canvas: reel.asobi === "canvas",
      frames: svg ? reel.frames.length : 0,
      first: svg ? String(reel.frames[0]).slice(0, 300) : null
    });
  }

  // ---- tint: a tinted copy of the code sits under the (see-through) editor --
  var tintBox = document.getElementById("code-tint");
  var tintCode = tintBox && tintBox.firstChild;
  function retint() {
    if (!tintCode || !window.AsobiTint) return;
    var text = editor.value;
    tintCode.innerHTML = AsobiTint(text, cfg.words) + (text.endsWith("\n") ? " " : "");
    syncScroll();
  }
  function syncScroll() {
    if (tintBox) { tintBox.scrollTop = editor.scrollTop; tintBox.scrollLeft = editor.scrollLeft; }
  }
  editor.addEventListener("scroll", syncScroll);
  retint();

  // ---- a picture kept beside ------------------------------------------------
  // "Keep beside" leaves the picture on screen in the corner, small and
  // moving, while the code goes on to something else. A click on it swaps the
  // two: the big one is always the one whose code is in the editor. Another
  // player plays it, at the same moment as the big one. It has no buttons and
  // makes no sound, but hears what plays on the page; its sliders are there
  // only for setTo (site.css hides them).
  // kept: { code, reel, of, set, failed }
  //   reel: its picture, made from the code +of+. That is another code than
  //         its own when the two were swapped before its own had a picture (a
  //         mistake in it, say), and reel is null after a reload. Then Ruby
  //         makes the picture once there is nothing else to run (drawKept).
  //   set:  how its sliders and switches are, as in a link; null: at their start
  var kept = null;
  var second = null;      // its player, while there is one
  var secondShows = null; // the Reel that player has

  // Settings as setTo takes them: with every part, also those with nothing in them.
  function whole(set) {
    return { s: (set && set.s) || Object.create(null), k: (set && set.k) || [], p: (set && set.p) || [] };
  }
  // How the big picture is set by hand now (as in a link), or null: all at its start.
  function setNow() {
    if (!linkSet) return AsobiSketch.settings(player, onScreen, leadStage);
    var out = {};
    if (Object.keys(linkSet.s).length) out.s = linkSet.s;
    if (linkSet.k.length) out.k = linkSet.k;
    if (linkSet.p.length) out.p = linkSet.p;
    return out.s || out.k || out.p ? out : null;
  }

  // The kept picture is what its own code makes, all of it.
  function isOwn(k) { return !!k.reel && !k.reel.error && !k.reel.pending && k.of === k.code; }

  // The corner as +kept+ says.
  function placeKept() {
    keepBtn.hidden = !!kept || !onScreen;
    besideEl.hidden = !kept;
    viewEl.classList.toggle("has-beside", !!kept);
    if (!kept) {
      if (second) { second.destroy(); second = secondShows = null; }
      return;
    }
    if (!second) {
      second = AsobiPlayer.mount(besideBox, { controls: false, knobs: true, keys: false, code: false, sound: false, language: cfg.lang });
    }
    var reel = kept.reel;
    if (reel && reel !== secondShows) {
      secondShows = reel;
      besideEl.style.aspectRatio = reel.view ? reel.view[2] + " / " + reel.view[3] : "";
      second.update(reel);
      if (reel.screen && !window.AsobiScreen) {
        AsobiSketch.loadScreen(cfg.parts).then(function () { if (window.AsobiScreen && secondShows === reel) second.update(reel); });
      }
    }
    if (reel) AsobiSketch.setTo(second, besideBox, reel, whole(kept.set));
    AsobiSketch.keepTime(player, second, leadStage);
  }

  // Ruby draws the kept picture where it is not its own code's yet: only when
  // nothing else runs (the engine drops a run once a newer one is asked for).
  function drawKept() {
    var k = kept;
    if (!k || k.failed || isOwn(k) || running || !engine) return;
    function drawn(reel) {
      if (!reel.error) { k.reel = reel; k.of = k.code; }
      else { k.failed = true; if (!k.reel) k.reel = reel; } // (the picture it had stays)
      if (kept === k) placeKept();
    }
    if (onScreen && onScreenCode === k.code && !onScreen.pending) { drawn(onScreen); return; }
    engine.run(k.code, cfg.lang, function () {}).then(function (json) {
      if (json !== null) drawn(fromEngine(json, k.code)); // (null: an edit came first; drawKept runs again after it)
    }, function (err) {
      if (err && err.restart) return; // boot() calls drawKept again
      drawn({ error: err && err.timeout ? U.too_slow : U.crashed, code: k.code });
      if (err && err.timeout) { engine = null; boot(); } // (after a crash a fresh engine is on its way: lost)
    });
  }

  // Puts the picture of +k+ (kept until now) up big: its code is in the editor already.
  function bringBack(k) {
    clearTimeout(debounce);
    onScreenRun = ++newestRun; // an answer still on its way is of the code that has just left
    linkSet = whole(k.set);
    shownFor = null;
    if (k.reel) {
      show(k.reel, k.of);
      if (isOwn(k)) shownFor = k.code;
    }
    if (shownFor === null) request();
  }

  keepBtn.addEventListener("click", function () {
    if (!onScreen || kept) return;
    var hadFocus = byKeyboard(keepBtn);
    change(function () { kept = { code: onScreenCode, reel: onScreen, of: onScreenCode, set: setNow() }; });
    placeKept();
    if (hadFocus) document.getElementById("beside-swap").focus();
  });
  document.getElementById("beside-drop").addEventListener("click", function () {
    var hadFocus = byKeyboard(this);
    change(function () { kept = null; });
    placeKept();
    if (hadFocus) keepBtn.focus();
  });
  document.getElementById("beside-swap").addEventListener("click", function () {
    var other = kept;
    change(function () {
      kept = { code: editor.value, reel: onScreen, of: onScreenCode, set: setNow() };
      editor.value = other.code;
    });
    retint();
    postCode();
    bringBack(other);
    replaceHash(sketchHash());
    placeKept();
  });
  // P stops both. (The big picture's player has heard the key first: it was there before.)
  document.addEventListener("keydown", function (e) {
    if (second && String(e.key).toLowerCase() === "p") AsobiSketch.keepTime(player, second, leadStage);
  });
  // A button that goes away hands the focus on, but only to someone on the
  // keyboard: on a phone the editor would bring up its keys.
  function byKeyboard(button) { return button === document.activeElement && button.matches(":focus-visible"); }

  // The kept picture's code stays with this tab, not in the address: a link
  // copied from there is the sketch in the editor and nothing else. It comes
  // back with the code it was beside (a reload, Back, the other language).
  var KEPT = "asobi-beside";
  function remember() {
    try {
      if (kept) sessionStorage.setItem(KEPT, JSON.stringify({ beside: editor.value, code: kept.code, set: kept.set }));
      else sessionStorage.removeItem(KEPT);
    } catch (e) { /* no storage, or it is full: a reload forgets the kept picture */ }
  }
  (function recall() {
    var was = null;
    try { was = JSON.parse(sessionStorage.getItem(KEPT)); } catch (e) { was = null; }
    if (!was || was.beside !== editor.value || typeof was.code !== "string") return;
    kept = { code: was.code, reel: null, of: null, set: CodeURL.settings(CodeURL.withSettings("#", was.set)) };
    placeKept();
  })();

  // ---- Undo --------------------------------------------------------------------
  // The browser's own undo forgets everything once a script writes to the
  // editor (Start again, a swap), so the playground keeps its steps itself:
  // the code, where the caret was, and the kept picture. The arrow at the
  // code's corner (there once there is something to undo), Cmd+Z or Ctrl+Z and
  // the browser's menu all go through go(). Shift+Cmd+Z, or Ctrl+Y, goes
  // forward again.
  // Typing is one step until it rests for 0.7 s or turns into another kind
  // (writing, deleting); a new line, a paste or a cut is a step of its own.
  // whole: a step that puts another sketch in (change), so going over it puts
  // the sliders and switches back too; over typing they stay as they are.
  var STEPS = 300, REST = 700;
  var past = [], ahead = [];
  var here = { code: editor.value, caret: [0, 0], kept: kept, whole: false, set: null };
  var typedAt = -Infinity, typedAs = "", composing = false;

  function caret() { return [editor.selectionStart, editor.selectionEnd]; }
  function begin() { past.push(here); if (past.length > STEPS) past.shift(); }
  function arrive(isWhole) {
    ahead = [];
    here = { code: editor.value, caret: caret(), kept: kept, whole: isWhole, set: null };
    tell();
  }
  function tell() {
    var hadFocus = !past.length && byKeyboard(undoBtn);
    undoBtn.hidden = !past.length;
    if (hadFocus) editor.focus();
    remember();
  }

  // After the editor's text has changed (e: its input event, if it was typed).
  function typed(e) {
    var type = (e && e.inputType) || "", t = performance.now();
    var as = /Composition|^insertText$/.test(type) ? "write" : /^delete(Content|Word|SoftLine|HardLine)/.test(type) ? "delete" : "";
    var goesOn = composing || (as !== "" && as === typedAs && t - typedAt < REST);
    composing = !!(e && e.isComposing);
    typedAt = t;
    typedAs = as;
    if (!goesOn) begin();
    arrive(false);
  }
  // Changes the sketch, or what is kept, in one go: how() does it.
  function change(how) {
    here.caret = caret();
    here.set = setNow();
    begin();
    how();
    typedAt = -Infinity;
    arrive(true);
  }

  function go(from, to) {
    if (!from.length) return;
    var next = from.pop(), isWhole = (from === past ? here : next).whole, was = kept, top = editor.scrollTop;
    here.caret = caret();
    if (isWhole) here.set = setNow();
    to.push(here);
    here = next;
    kept = here.kept;
    typedAt = -Infinity;
    var swapped = !!was && !!kept && was !== kept; // (their code can be the same, set another way)
    if (swapped || here.code !== editor.value) {
      editor.value = here.code;
      editor.setSelectionRange(here.caret[0], here.caret[1]);
      editor.scrollTop = top;
      retint();
      postCode();
      if (isWhole) linkSet = whole(here.set);
      clearTimeout(debounce);
      if (swapped) bringBack(was); // its picture is here already
      else request();
      replaceHash(sketchHash());
    }
    placeKept();
    tell();
  }

  undoBtn.addEventListener("click", function () { go(past, ahead); });
  editor.addEventListener("beforeinput", function (e) {
    if (!composing) here.caret = caret();
    if (e.inputType !== "historyUndo" && e.inputType !== "historyRedo") return;
    e.preventDefault();
    if (e.inputType === "historyUndo") go(past, ahead); else go(ahead, past);
  });
  editor.addEventListener("compositionend", function () { composing = false; });
  var onMac = /Mac|iPhone|iPad/.test(navigator.platform || "");
  document.addEventListener("keydown", function (e) {
    var key = String(e.key).toLowerCase(), y = key === "y" && !onMac;
    if (!(onMac ? e.metaKey : e.ctrlKey) || e.altKey || e.isComposing || (key !== "z" && !y)) return;
    e.preventDefault();
    if (y || e.shiftKey) go(ahead, past); else go(past, ahead);
  });

  // ---- the address keeps the code -----------------------------------------
  // The code, and what is set by hand: the sliders, and the switches that are on.
  function sketchHash() {
    return CodeURL.withSettings("#code=" + CodeURL.encode(editor.value), setNow());
  }
  // The link Share hands out: the page that shows the sketch (view.js).
  function viewLink() { return new URL(cfg.view + sketchHash(), location.href).href; }
  function replaceHash(hash) {
    try { history.replaceState(null, "", location.pathname + location.search + hash); } catch (e) { location.hash = hash; }
    AsobiSite.setLanguageHash(hash);
  }

  editor.addEventListener("input", function (e) {
    if (e.isTrusted) byHand = true;
    typed(e);
    retint();
    postCode();
    replaceHash(sketchHash());
    clearTimeout(debounce);
    debounce = setTimeout(request, 350);
  });

  // So does what is set by hand, once a slider is let go, or a key or a click
  // may have switched something. A sketch with nothing to set writes nothing.
  function keepSettings(e) {
    if (e.target === editor) return;
    var hash = sketchHash();
    if (hash !== location.hash && (hash + location.hash).indexOf("&set=") >= 0) replaceHash(hash);
  }
  stage.addEventListener("change", keepSettings);
  stage.addEventListener("pointerup", keepSettings);
  window.addEventListener("keyup", keepSettings);
  Steps.hands(stage, setNow);

  window.addEventListener("hashchange", function () {
    var code = CodeURL.fromHash(location.hash);
    if (code !== null && location.hash !== sketchHash()) {
      var set = whole(CodeURL.settings(location.hash));
      if (code !== editor.value) {
        change(function () { editor.value = code; linkSet = set; });
        beginWith(code);
        retint();
        postCode();
        request();
      } else {
        linkSet = set;
        if (onScreen) setFromLink(onScreen);
      }
    }
    // Jumping to the word list changes the fragment. Keep the edited sketch in the translation link.
    if (code === null && editor.value !== cfg.defaultCode) AsobiSite.setLanguageHash(sketchHash());
  });

  // ---- editing: Tab inserts two spaces; Esc then Tab leaves --------------
  var escaped = false;
  editor.addEventListener("keydown", function (e) {
    if (e.key === "Escape") { escaped = true; return; }
    if (e.key === "Tab" && !escaped && !e.shiftKey && !e.metaKey && !e.ctrlKey && !e.altKey) {
      e.preventDefault();
      here.caret = caret(); // (no beforeinput comes for this one)
      if (!document.execCommand || !document.execCommand("insertText", false, "  ")) {
        editor.setRangeText("  ", editor.selectionStart, editor.selectionEnd, "end");
        editor.dispatchEvent(new Event("input"));
      }
      return;
    }
    if (e.key !== "Shift") escaped = false;
  });

  // ---- the clipboard -------------------------------------------------------------
  // The old way: a hidden box and execCommand("copy"). It is done before the
  // click that asks for it is over. True when it worked.
  function copyNow(text) {
    var box = document.createElement("textarea");
    box.value = text; box.setAttribute("readonly", ""); box.style.position = "fixed"; box.style.opacity = "0";
    document.body.appendChild(box); box.select();
    var ok = false;
    try { ok = document.execCommand("copy"); } catch (e) { ok = false; }
    box.remove();
    return ok;
  }
  // The Clipboard API, or the old way where it is missing or refuses; then done(true or false).
  function copyText(text, done) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(function () { done(true); }, function () { done(copyNow(text)); });
    } else done(copyNow(text));
  }

  // ---- buttons -----------------------------------------------------------------
  // Copy link (the first item of the Share menu, below)
  document.getElementById("copy").addEventListener("click", function () {
    replaceHash(sketchHash());
    copyText(viewLink(), function (ok) {
      status(ok ? U.copied : U.copy_failed, 3000);
      if (ok) Steps.shared("copy");
    });
  });

  // ---- the Share menu: Copy link, Post on X, Send to Made with asobi ----------
  // One button in the bar opens a small menu under it (the menu button
  // pattern): the first item takes the focus; Up and Down move (and wrap),
  // Home and End jump, Enter or Space chooses; Esc closes it and goes back to
  // Share; Tab closes it and goes on from Share; a click (or tap) outside it
  // closes it; so does choosing an item.
  // The two places outside are real links that open a new tab. Their
  // addresses are set when the menu opens and again on the click itself,
  // before the browser follows the link, so a middle click gets them too.
  var shareBtn = document.getElementById("share");
  var shareMenu = document.getElementById("share-menu");
  var xLink = document.getElementById("share-x");
  var artLink = document.getElementById("share-art");
  var shareItems = [document.getElementById("copy"), xLink, artLink];
  // The longest address the issue form is opened with, its code in it. GitHub
  // refuses much longer ones; a longer sketch goes on the clipboard instead,
  // and the form's Code field gets a note that says to paste it.
  var ART_URL_MAX = 8000;

  // The two links, for the code in the editor now. X gets the same link as
  // Copy link. The address bar gets the code too, as Copy link does.
  function shareLinks() {
    replaceHash(sketchHash());
    xLink.href = CodeURL.postOnX(cfg.postOnX, U.share_text, viewLink(), cfg.hashtags);
    var art = CodeURL.submitArt(cfg.submitArt, editor.value, ART_URL_MAX, U.art_code_note, setNow());
    artLink.href = art.url;
    return art;
  }

  // The menu hangs under Share with their left edges lined up. Where that
  // would leave the window (Share near its right edge) their right edges line
  // up instead; and where even that leaves it (a very narrow window), the
  // menu stops 8 px inside the window's left edge.
  function placeMenu() {
    var s = shareMenu.style, width = document.documentElement.clientWidth, r;
    s.left = "0"; s.right = "auto";
    if (shareMenu.getBoundingClientRect().right <= width - 8) return;
    s.left = "auto"; s.right = "0";
    r = shareMenu.getBoundingClientRect();
    if (r.left < 8) s.right = (r.left - 8) + "px";
  }

  function openMenu(first) {
    shareLinks();
    shareMenu.hidden = false;
    shareBtn.setAttribute("aria-expanded", "true");
    placeMenu();
    // (pointerdown: a tap counts on phones too, and the click that opened the menu is past it)
    document.addEventListener("pointerdown", pressOutside, true);
    shareItems[first].focus();
  }
  function closeMenu(refocus) {
    if (shareMenu.hidden) return;
    shareMenu.hidden = true;
    shareBtn.setAttribute("aria-expanded", "false");
    document.removeEventListener("pointerdown", pressOutside, true);
    if (refocus) shareBtn.focus();
  }
  function pressOutside(e) {
    if (!shareBtn.contains(e.target) && !shareMenu.contains(e.target)) closeMenu(false);
  }

  shareBtn.addEventListener("click", function () {
    if (shareMenu.hidden) openMenu(0); else closeMenu(true);
  });
  shareBtn.addEventListener("keydown", function (e) {
    if (e.key !== "ArrowDown" && e.key !== "ArrowUp") return;
    e.preventDefault();
    e.stopPropagation(); // (a sketch's key reactions do not get the keys that work the menu)
    openMenu(e.key === "ArrowDown" ? 0 : shareItems.length - 1);
  });
  shareMenu.addEventListener("keydown", function (e) {
    var n = shareItems.length, at = shareItems.indexOf(document.activeElement);
    if (e.key === "Tab") { closeMenu(true); return; } // the Tab itself then goes on from Share
    if (e.key === "Escape") closeMenu(true);
    else if (e.key === "ArrowDown") shareItems[(at + 1) % n].focus();
    else if (e.key === "ArrowUp") shareItems[at <= 0 ? n - 1 : at - 1].focus();
    else if (e.key === "Home") shareItems[0].focus();
    else if (e.key === "End") shareItems[n - 1].focus();
    else if (e.key === " " && at >= 0) shareItems[at].click(); // as Enter does (on a link, Space would scroll the page)
    else return;
    e.preventDefault();
    e.stopPropagation();
  });
  window.addEventListener("resize", function () { if (!shareMenu.hidden) placeMenu(); });

  function toX(e) {
    if (e.type === "auxclick" && e.button !== 1) return;
    shareLinks();
    Steps.shared("x");
  }
  xLink.addEventListener("click", toX);
  xLink.addEventListener("auxclick", toX);
  // A sketch too long for the form's address: the form opens with the note
  // (U.art_code_note) in its Code field and the code goes on the clipboard. The old way first: it is done before the new
  // tab takes the focus, which the Clipboard API wants.
  function sendArt(e) {
    if (e.type === "auxclick" && e.button !== 1) return;
    if (shareLinks().filled) return;
    var code = editor.value;
    if (copyNow(code)) status(U.art_code_copied);
    else copyText(code, function (ok) { status(ok ? U.art_code_copied : U.art_code_copy_failed); });
  }
  artLink.addEventListener("click", sendArt);
  artLink.addEventListener("auxclick", sendArt);
  // Choosing an item closes the menu (after the item's own click above).
  shareItems.forEach(function (item) { item.addEventListener("click", function () { closeMenu(true); }); });

  // Back to the default sketch. It takes the code away (and the link in the address bar,
  // which holds it), so it asks first, unless the code is the default sketch already.
  // Undo brings it back, but only until the page is left.
  document.getElementById("reset").addEventListener("click", function () {
    if (editor.value !== cfg.defaultCode && !window.confirm(U.reset_confirm)) return;
    if (editor.value !== cfg.defaultCode) change(function () { editor.value = cfg.defaultCode; });
    beginWith(cfg.defaultCode);
    linkSet = null;
    retint();
    postCode();
    replaceHash("");
    if (engine) request(); else { shownFor = null; showPrebuilt(cfg.defaultCode); }
    editor.focus();
  });

  // ---- choosing a song: the button, or a file dropped on the playground ----
  // (What happens to the file: see "songs chosen on this page" above.)

  // The file's own name as play takes it: the last part only (no folders),
  // without line breaks or other control characters (Asobi::Web.offer_song
  // refuses the same).
  function songName(file) {
    var name = String((file && file.name) || "").replace(/[\u0000-\u001f\u007f]/g, "");
    return name.split(/[\/\\]/).pop().trim();
  }

  // The kind of a song file by its name (".mp3", ...: one play takes), or
  // null. Like Ruby's File.extname: dots at the start are not a kind.
  function songKind(name) {
    if (!name || name.length > 255) return null;
    var m = /^\.*[^.][\s\S]*(\.[^.]+)$/.exec(name);
    var kind = m ? m[1].toLowerCase() : "";
    return Object.prototype.hasOwnProperty.call(cfg.songKinds, kind) ? kind : null;
  }

  // The name as a Ruby string literal: "..." with \ and " escaped, and #
  // before { $ @ too (in "..." Ruby would run #{...} as code).
  function rubyQuoted(name) {
    return '"' + name.replace(/[\\"]|#(?=[{$@])/g, "\\$&") + '"';
  }

  // The code with its play line naming +name+: the first play "..." (or
  // play '...') gets the new name and keeps the rest (", volume: 0.5");
  // without one, a play line goes right after require "asobi", or first.
  var PLAY_LINE = /^([ \t]*play[ \t]*\(?[ \t]*)("(?:[^"\\\r\n]|\\.)*"|'(?:[^'\\\r\n]|\\.)*')/m;
  var REQUIRE_LINE = /^[ \t]*require[ \t(]*["']asobi["'][ \t)]*(\r?\n|$)/m;
  function withSong(code, name) {
    var literal = rubyQuoted(name);
    if (PLAY_LINE.test(code)) return code.replace(PLAY_LINE, function (all, head) { return head + literal; });
    var req = REQUIRE_LINE.exec(code);
    if (!req) return "play " + literal + "\n" + code;
    var at = req.index + req[0].length;
    return code.slice(0, at) + (req[1] ? "" : "\n") + "play " + literal + "\n" + code.slice(at);
  }

  // The bytes of a Blob (a File, or a slice of one).
  function readBytes(blob) {
    if (typeof blob.arrayBuffer === "function") {
      return blob.arrayBuffer().then(function (b) { return new Uint8Array(b); });
    }
    return new Promise(function (resolve, reject) {
      var reader = new FileReader();
      reader.onload = function () { resolve(new Uint8Array(reader.result)); };
      reader.onerror = function () { reject(reader.error || new Error("could not read the file")); };
      reader.readAsArrayBuffer(blob);
    });
  }

  // A song's id: the first 12 hex digits of the SHA-256 of its size (as
  // decimal digits), its first MiB and its last MiB (the whole file up to
  // 2 MiB). The same file always gets the same id, so the song goes on
  // while the code changes, and an hour-long file is not read whole just
  // to name it.
  var MIB = 1024 * 1024;
  function songId(file) {
    var size = file.size;
    var pieces = size <= 2 * MIB ? [file] : [file.slice(0, MIB), file.slice(size - MIB, size)];
    return Promise.all(pieces.map(readBytes)).then(function (chunks) {
      var digits = String(size), total = digits.length, at = 0, i;
      chunks.forEach(function (c) { total += c.length; });
      var bytes = new Uint8Array(total);
      for (i = 0; i < digits.length; i++) bytes[at++] = digits.charCodeAt(i);
      chunks.forEach(function (c) { bytes.set(c, at); at += c.length; });
      return sha256(bytes);
    }).then(function (hex) { return hex.slice(0, 12); });
  }

  function hexOf(bytes) {
    var out = "";
    for (var i = 0; i < bytes.length; i++) out += (bytes[i] < 16 ? "0" : "") + bytes[i].toString(16);
    return out;
  }

  // SHA-256 as hex. The browser's own (crypto.subtle) where there is one;
  // a page that is not a secure context (http:// on a home network, say)
  // has none, so the same SHA-256 is written out below: both give the same
  // id for the same bytes.
  function sha256(bytes) {
    var subtle = window.crypto && window.crypto.subtle;
    if (!subtle || typeof subtle.digest !== "function") return Promise.resolve(sha256Js(bytes));
    return Promise.resolve().then(function () { return subtle.digest("SHA-256", bytes); }).then(
      function (buf) { return hexOf(new Uint8Array(buf)); },
      function () { return sha256Js(bytes); }
    );
  }

  // SHA-256 (FIPS 180-4) of a Uint8Array, as hex.
  var SHA_K = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
  ];
  function sha256Js(data) {
    var h = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19];
    var n = data.length, end = Math.ceil((n + 9) / 64) * 64, p = new Uint8Array(end), w = new Int32Array(64);
    var hi = Math.floor(n / 0x20000000), lo = (n * 8) >>> 0, i, t, j;
    p.set(data);
    p[n] = 0x80;
    for (i = 0; i < 4; i++) {                // the length in bits, big-endian, in the last 8 bytes
      p[end - 1 - i] = (lo >>> (8 * i)) & 255;
      p[end - 5 - i] = (hi >>> (8 * i)) & 255;
    }
    for (var off = 0; off < end; off += 64) {
      for (t = 0; t < 16; t++) {
        j = off + 4 * t;
        w[t] = (p[j] << 24) | (p[j + 1] << 16) | (p[j + 2] << 8) | p[j + 3];
      }
      for (t = 16; t < 64; t++) {
        var x = w[t - 15], y = w[t - 2];
        w[t] = (((x >>> 7) | (x << 25)) ^ ((x >>> 18) | (x << 14)) ^ (x >>> 3)) +
               (((y >>> 17) | (y << 15)) ^ ((y >>> 19) | (y << 13)) ^ (y >>> 10)) + w[t - 16] + w[t - 7] | 0;
      }
      var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], k = h[7];
      for (t = 0; t < 64; t++) {
        var t1 = k + (((e >>> 6) | (e << 26)) ^ ((e >>> 11) | (e << 21)) ^ ((e >>> 25) | (e << 7))) +
                 ((e & f) ^ (~e & g)) + SHA_K[t] + w[t] | 0;
        var t2 = (((a >>> 2) | (a << 30)) ^ ((a >>> 13) | (a << 19)) ^ ((a >>> 22) | (a << 10))) +
                 ((a & b) ^ (a & c) ^ (b & c)) | 0;
        k = g; g = f; f = e; e = d + t1 | 0; d = c; c = b; b = a; a = t1 + t2 | 0;
      }
      h[0] = h[0] + a | 0; h[1] = h[1] + b | 0; h[2] = h[2] + c | 0; h[3] = h[3] + d | 0;
      h[4] = h[4] + e | 0; h[5] = h[5] + f | 0; h[6] = h[6] + g | 0; h[7] = h[7] + k | 0;
    }
    var out = "";
    for (i = 0; i < 8; i++) out += ("0000000" + (h[i] >>> 0).toString(16)).slice(-8);
    return out;
  }

  // Tell Ruby (now, and every engine after this one) that play "name"
  // plays the song with this id. A newer file under the same name wins.
  function offerSong(name, id) {
    offered = offered.filter(function (s) { return s.name !== name; });
    offered.push({ name: name, id: id });
    if (engine) engine.offer(name, id);
  }

  // Keep a chosen file for this tab (the same file twice is kept once, so
  // the song that plays from it goes on) and offer it to Ruby.
  function keepSong(file) {
    var name = songName(file), kind = songKind(name);
    return songId(file).then(function (id) {
      if (!userSongs[id]) {
        // A blob: URL of the File itself: the bytes stay in the file, not
        // in memory, so it lasts the tab and the code can switch back.
        userSongs[id] = { blobUrl: URL.createObjectURL(file), file: file, mime: cfg.songKinds[kind], name: name };
      }
      offerSong(name, id);
      return { name: name, id: id };
    });
  }

  // Files chosen with the button or dropped: every one of a kind play takes
  // is kept and offered; the code plays the first, and runs at once.
  function chooseSongs(files) {
    var list = Array.prototype.slice.call(files || []);
    if (!list.length) return;
    var good = list.filter(function (f) { return songKind(songName(f)) !== null; });
    if (!good.length) { status(fill(U.song_kind, songName(list[0]) || "?"), 8000); return; }
    Promise.all(good.map(keepSong)).then(function (songs) {
      var name = songs[0].name, code = withSong(editor.value, name);
      if (code !== editor.value) {
        editor.value = code;
        typed();
        retint();
        postCode();
        replaceHash(sketchHash());
      }
      status(fill(U.song_ready, name), 6000);
      clearTimeout(debounce);
      request();
    }, function (err) {
      status(fill(U.song_unread, songName(good[0])), 6000);
      if (window.console) console.error("asobi playground:", err);
    });
  }

  var songBtn = document.getElementById("song");
  var songFile = document.getElementById("song-file");
  if (songBtn && songFile) {
    songBtn.addEventListener("click", function () { songFile.click(); });
    songFile.addEventListener("change", function () {
      chooseSongs(songFile.files);
      songFile.value = ""; // so choosing the same file again is a change too
    });
  }

  // Dropping a song file anywhere on the playground. Only a drag that
  // carries files is taken: dragging selected text in the code works as usual.
  var playEl = document.querySelector ? document.querySelector(".play") : null;
  var dragDepth = 0; // dragenter / dragleave come for every element inside
  function carriesFiles(e) {
    var types = e.dataTransfer && e.dataTransfer.types;
    return !!types && Array.prototype.indexOf.call(types, "Files") !== -1;
  }
  if (playEl) {
    playEl.addEventListener("dragenter", function (e) {
      if (!carriesFiles(e)) return;
      e.preventDefault();
      dragDepth++;
      playEl.classList.add("dropping");
    });
    playEl.addEventListener("dragover", function (e) {
      if (!carriesFiles(e)) return;
      e.preventDefault(); // or the browser would open the file instead
      e.dataTransfer.dropEffect = "copy";
    });
    playEl.addEventListener("dragleave", function (e) {
      if (!carriesFiles(e)) return;
      dragDepth = Math.max(0, dragDepth - 1);
      if (!dragDepth) playEl.classList.remove("dropping");
    });
    playEl.addEventListener("drop", function (e) {
      if (!carriesFiles(e)) return;
      e.preventDefault();
      dragDepth = 0;
      playEl.classList.remove("dropping");
      chooseSongs(e.dataTransfer.files);
    });
  }

  // ---- saving: files made only from what passed a check -------------------
  // A still picture saves as asobi.svg: asobi's own SVG, as AsobiSafeReel let
  // it through. For a Canvas reel the engine draws the same code again with
  // the SVG drawer (Asobi::Web.svg) when the button is pressed, and that SVG
  // Reel goes through AsobiSafeReel too. (Ruby's own rand can come out
  // differently in the second run; asobi's scattered and noise do not.)
  // Anything that moves, reacts, plays or has effects saves as asobi.html:
  // the Reel on screen as its check let it through (check.js's copy, or
  // AsobiSafeReel's), its song inside, and the site's own player.js, with
  // check.js, paint.js (and screen.js for effects) for a Canvas reel, in
  // Reel.page's order. The saved page checks the Reel again as it opens.
  function fmtNumber(n) {
    var r = Math.round(Number(n) * 1000) / 1000;
    if (r === 0) r = 0;
    return String(r);
  }
  function escapeAttr(text) {
    return String(text).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
  }
  function buildSvg(reel) {
    var v = reel.view, x = v[0], y = v[1], w = v[2], h = v[3];
    var k = 512 / Math.max(w, h, 1e-9);
    var bg = reel.background;
    var rect = bg && bg !== "none" && bg !== "transparent"
      ? '<rect x="' + fmtNumber(x) + '" y="' + fmtNumber(y) + '" width="' + fmtNumber(w) + '" height="' + fmtNumber(h) + '" fill="' + escapeAttr(bg) + '"/>'
      : "";
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="' + [x, y, w, h].map(fmtNumber).join(" ") + '" ' +
      'width="' + fmtNumber(w * k) + '" height="' + fmtNumber(h * k) + '" ' +
      'stroke-linejoin="round" stroke-linecap="round">' +
      rect + reel.frames[0] + "</svg>\n";
  }
  function scriptJson(data) {
    return JSON.stringify(data).replace(/</g, "\\u003c");
  }
  // scripts: the texts of player.js and what goes after it (see saveHtml).
  function buildHtml(reel, scripts, songDataUri) {
    var copy, k;
    if (reel.asobi === "canvas") { // check.js's copy has only its own fields, in their order
      copy = {};
      for (k in reel) if (k !== "song" && k !== "pending") copy[k] = reel[k];
    } else {
      copy = {
        frames: reel.frames,
        fps: reel.fps,
        view: reel.view,
        background: reel.background,
        code: reel.code,
        error: null
      };
      if (reel.controls === false) copy.controls = false;
      if (reel.parts) copy.parts = reel.parts;
    }
    if (reel.song && songDataUri) {
      copy.song = { id: reel.song.id, src: songDataUri };
      if (typeof reel.song.volume === "number") copy.song.volume = reel.song.volume;
    }
    var tags = scripts.map(function (js) { return "<script>" + String(js).replace(/<\/script/gi, "<\\/script") + "</script>\n"; });
    return "<!doctype html>\n<html>\n<head>\n<meta charset=\"utf-8\">\n" +
      "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n" +
      "<title>asobi</title>\n<style>\n" +
      "  html, body { margin: 0; height: 100%; overflow: hidden; }\n" +
      "  #stage { position: fixed; inset: 0; }\n" +
      "</style>\n</head>\n<body>\n<div id=\"stage\"></div>\n" +
      tags.join("") + "<script>\n" +
      "  AsobiPlayer.mount(document.getElementById(\"stage\")).update(" + scriptJson(copy) + ");\n" +
      "</script>\n</body>\n</html>\n";
  }
  var assetTexts = {}; // name -> a promise of the site's own file, as this page has it
  function fetchAsset(name) {
    if (assetTexts[name]) return assetTexts[name];
    return assetTexts[name] = fetch(cfg.parts + name).then(function (r) {
      if (!r.ok) throw new Error(name + ": " + r.status);
      return r.text();
    }).catch(function (e) { delete assetTexts[name]; throw e; });
  }
  var songDataCache = {};
  // A song's type by its file's kind, as play gives it (Song::KINDS: the
  // types check.js lets through in a data URI), else as the server says.
  function songMime(src, response) {
    var kind = /\.[A-Za-z0-9]+$/.exec(src), k = kind ? kind[0].toLowerCase() : "";
    if (Object.prototype.hasOwnProperty.call(cfg.songKinds, k)) return cfg.songKinds[k];
    var ct = response && response.headers && response.headers.get && response.headers.get("content-type");
    if (ct && /^audio\//i.test(ct)) return ct.split(";")[0].trim();
    return "audio/wav";
  }
  function fetchSongDataUri(src) {
    if (typeof src !== "string" || src.indexOf(cfg.assets) !== 0 || /\.\./.test(src.slice(cfg.assets.length))) {
      return Promise.reject(new Error("unexpected song path"));
    }
    if (songDataCache[src]) return songDataCache[src];
    return songDataCache[src] = fetch(src).then(function (r) {
      if (!r.ok) throw new Error("song: " + r.status);
      var mime = songMime(src, r);
      return r.arrayBuffer().then(function (buf) {
        var bytes = new Uint8Array(buf), bin = "";
        for (var i = 0; i < bytes.length; i += 0x8000) {
          bin += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
        }
        return "data:" + mime + ";base64," + btoa(bin);
      });
    }).catch(function (e) { delete songDataCache[src]; throw e; });
  }
  // A song chosen on this page, whole, as a data URI (read from its file
  // only when a page is saved; the type is the one play gives its kind).
  function fileDataUri(file, mime) {
    return new Promise(function (resolve, reject) {
      var reader = new FileReader();
      reader.onload = function () {
        var text = String(reader.result), comma = text.indexOf(",");
        resolve("data:" + mime + ";base64," + (comma < 0 ? "" : text.slice(comma + 1)));
      };
      reader.onerror = function () { reject(reader.error || new Error("could not read the song")); };
      reader.readAsDataURL(file);
    });
  }
  // The song chosen on this page that a Reel plays, or null.
  function userSongOf(reel) {
    var user = USER_SONG.exec(reel && reel.song && typeof reel.song.src === "string" ? reel.song.src : "");
    return user ? userSongs[user[1]] || null : null;
  }
  function triggerDownload(content, mime, filename) {
    var blob = new Blob([content], { type: mime });
    var url = URL.createObjectURL(blob);
    var a = document.createElement("a");
    a.href = url;
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(function () { URL.revokeObjectURL(url); }, 10000);
  }

  var savingSvg = false; // the engine is drawing a still as SVG for asobi.svg
  function saveSvg(reel, code) {
    if (reel.asobi !== "canvas") { // an SVG Reel: asobi.svg from its own checked frame
      triggerDownload(buildSvg(reel), "image/svg+xml;charset=utf-8", "asobi.svg");
      status(U.saved_svg, 3000);
      return;
    }
    if (savingSvg) return;
    if (!engine || code === null) { status(rubyFailed ? U.ruby_failed : U.loading_ruby, 4000); return; }
    var asked = engine;
    savingSvg = true;
    status(U.saving_svg);
    asked.svg(code, cfg.lang).then(function (json) {
      var svgReel = window.AsobiSafeReel ? AsobiSafeReel.parse(json) : null;
      if (!svgReel || svgReel.error) throw new Error("no SVG");
      triggerDownload(buildSvg(svgReel), "image/svg+xml;charset=utf-8", "asobi.svg");
      status(U.saved_svg, 3000);
    }).catch(function (err) {
      // Stuck: the worker was stopped (the runs waiting behind it are told to
      // restart, and only this answer knows), so a fresh one is started.
      if (err && err.timeout && engine === asked) { engine = null; boot(); }
      status(U.save_failed, 4000);
    }).then(function () { savingSvg = false; });
  }

  function saveHtml(reel) {
    var mine = userSongOf(reel), where = reel.song ? songSource(reel.song) : null, songPromise;
    if (mine && mine.file.size > cfg.songEmbedLimit) {
      // Like Asobi::Song#data_uri: a saved page takes a song up to the limit inside it.
      status(fill(U.song_too_big, mine.name, (mine.file.size / MIB).toFixed(1)), 8000);
      return;
    }
    if (mine) songPromise = fileDataUri(mine.file, mine.mime);
    else songPromise = where ? fetchSongDataUri(where) : Promise.resolve(null); // a song that plays nowhere here stays out
    var names = reel.asobi === "canvas" ? ["player.js", "check.js", "paint.js"].concat(reel.screen ? ["screen.js"] : []) : ["player.js"];
    Promise.all([Promise.all(names.map(fetchAsset)), songPromise]).then(function (both) {
      triggerDownload(buildHtml(reel, both[0], both[1]), "text/html;charset=utf-8", "asobi.html");
      status(U.saved_html, 3000);
    }, function () {
      status(U.save_failed, 4000);
    });
  }

  if (downloadBtn) {
    downloadBtn.addEventListener("click", function () {
      var reel = onScreen;
      if (!reel) return;
      // A motion's whole Reel is still coming: saving now would save the picture before it.
      if (pendingBuild || reel.pending) { status(U.wait_to_save, 3000); return; }
      if (isDynamic()) saveHtml(reel); else saveSvg(reel, onScreenCode);
    });
  }

  // ---- WebMCP: allow AI agents to run & inspect Ruby sketches in ruby.wasm ----
  function setupPlaygroundWebMCP() {
    if (!window.AsobiWebMCP) return;
    function waitForEngine(ms) {
      if (engine) return Promise.resolve(engine);
      return new Promise(function (resolve, reject) {
        var deadline = Date.now() + ms;
        var timer = setInterval(function () {
          if (engine) { clearInterval(timer); resolve(engine); }
          else if (Date.now() >= deadline) { clearInterval(timer); reject(new Error(U.loading_ruby)); }
        }, 120);
      });
    }
    function textResult(data, isError) {
      var res = { content: [{ type: "text", text: JSON.stringify(data, null, 2) }] };
      if (isError) res.isError = true;
      return res;
    }
    // A checked Reel's SVG frames (a Canvas reel draws its scene: none).
    function svgFrames(reel) { return reel && !reel.error && reel.asobi !== "canvas" && reel.frames ? reel.frames : null; }

    window.AsobiWebMCP.register([
      {
        name: "asobi_get_editor_code",
        description: "Get the current Ruby code in the asobi playground editor, its shareable URL, and whether ruby.wasm is ready.",
        inputSchema: { type: "object", properties: {} },
        execute: function () {
          replaceHash(sketchHash());
          return textResult({
            rubyReady: !!engine,
            code: editor.value,
            shareUrl: viewLink(),
            renderer: onScreen ? (onScreen.asobi === "canvas" ? "canvas" : "svg") : null,
            frames: svgFrames(onScreen) ? onScreen.frames.length : 0
          });
        }
      },
      {
        name: "asobi_run_code",
        description: "Set Ruby code in the asobi playground editor, run it using ruby.wasm, update the picture, and return what it is (Canvas, or SVG frames with renderer: :svg).",
        inputSchema: {
          type: "object",
          properties: { code: { type: "string", description: "Ruby sketch using asobi (typically ending with show)." } },
          required: ["code"]
        },
        execute: function (args) {
          var code = String((args && args.code) || "");
          if (!code.trim()) return textResult({ error: "code is required" }, true);
          editor.value = code;
          beginWith(code);
          retint();
          postCode();
          replaceHash(sketchHash());
          return waitForEngine(20000).then(function () {
            return runAndShow(code); // shows a motion's preview first; answers with the whole Reel
          }).then(function (reel) {
            if (!reel) return textResult({ error: "A newer run replaced this one before it finished." }, true);
            var frames = svgFrames(reel);
            return textResult({
              error: reel.error || null,
              renderer: reel.error ? null : reel.asobi === "canvas" ? "canvas" : "svg",
              moving: reel.error ? null : reel === onScreen && onScreenLook ? onScreenLook.moving : null,
              frames: frames ? frames.length : 0,
              fps: reel.fps || null,
              view: reel.view || null,
              background: reel.background || null,
              firstFrameSvg: frames && frames[0] ? String(frames[0]).slice(0, 4000) : null,
              shareUrl: viewLink()
            }, !!reel.error);
          }, function (err) {
            return textResult({ error: String((err && err.message) || err) }, true);
          });
        }
      }
    ]);
  }

  boot();
  setupPlaygroundWebMCP();
})();
