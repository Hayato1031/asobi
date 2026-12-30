/* asobi player: draws a "Reel" (see DESIGN.md section 9) into an element.
 * Vanilla JS, no dependencies. Usage:
 *   const player = AsobiPlayer.mount(element, { controls: true, keys: true, language: "auto" });
 *   player.update(reel);   // swap the picture; the clock keeps running. Answers the
 *                          // Reel on screen (the old one after an error or a held preview)
 *   player.takes(key);     // does a reacting part name this key? (it keeps it)
 *   player.hold(markup);   // show another window's frame, until hold(null)
 *   player.lead(send); player.follow(message); // a stage window (section 16)
 *   player.osc(message);   // OSC (section 17)
 *   player.hands(on);      // buttons, sliders, errors: false, never; true, stay
 *   player.lost;  // ids: photos and songs not read
 *   player.destroy();
 * Also: song(src), image(src), knobs:true, sound: false (no sound of any kind), code: false (no
 * code button or c key), screen: what f makes full screen, send: see out(). P pauses, L: the meter.
 *
 * pending: true marks a motion's quick first look (a grey dot: the rest is on
 * its way). Over a whole Reel it is held back: picture and parts go on, the dot
 * lights, the error goes; the song comes with the whole Reel.
 *
 * A Reel: { frames: ["<g>...</g>", ...], fps, view: [x, y, w, h], background, code, error,
 *           controls (false hides the buttons), parts (optional, see below) }
 *
 * Reacting parts. A frame may hold markers `<!--asobi:p1-->`. Each becomes
 * `<g data-asobi-part="p1" data-asobi-n="K">FRAME</g>`: K counts that part's
 * copies in the finished frame (document order, from 0), and FRAME is the part
 * frame that copy shows now (its own markers replaced, too).
 * reel.parts.p1 = { frames, fps, turn, key, from, what }:
 *   turn "click"  pointerdown on a copy plays that copy once, then frame 0
 *        "hover"  loops while the pointer is over the copy, frame 0 otherwise
 *        "key"    every copy plays once on keydown of `key` (any key if absent)
 *        "beat"   every copy plays once on each beat heard on `from` ("mic" / "music")
 *        "value"  frame round(v * (n - 1)); v (0..1) from `from`: "mouse_x", "mouse_y",
 *                 "mic" or "music" (`what`: "volume" (default), "low", "mid", "high", "pitch")
 * Copies stop MAX_DEPTH deep and at COPY_LIMIT elements or COPY_TEXT characters
 * a frame: markers left are drawn as they are (nothing).
 *
 * A Canvas reel ({ asobi: "canvas", ... }, section 16) passes
 * AsobiCheck.reel, then AsobiPaint draws it on a canvas (check.js and paint.js
 * on the page; without them, or when the check says no, the error box says so
 * and nothing is drawn). It is drawn again when a box, the pixel ratio, the
 * page's clock (if it moves) or a react's drive changes, or a photo comes: the view fits
 * the svg's box (meet), and the canvas may reach past it (flat.css's side view). grain:
 * false leaves the grain to the page (grain.js), not in a recording (60 fps if it moves).
 *
 * Sound ("mic"): one microphone and analysis for the page. It starts on the first
 * pointerdown or keydown in a player whose Reel asks for it (browsers want a gesture)
 * and closes RELEASE_MS after the last player stopped wanting it. "music" is the same
 * analysis on the sound asobi itself plays.
 *
 * asobi's own sound. reel.song = { id, src, volume } loops a song (a media
 * element, so it streams); a part with `sound` ("pop", "kick", "snare", "hat",
 * "clap", "bell") or `note` (a MIDI number) plays that sound, made with Web
 * Audio, each time it starts to play (click: per clicked copy; hover: when the
 * pointer comes over a copy; key and beat: once per part). One graph per page:
 *   song + effect sounds -> heard -> out -> mute -> speakers
 *                             |        `-> the recording (while recording)
 *                             `-> the "music" analysis
 *   effect sounds of a part that beats on "music" -> out (so it never hears itself)
 * Each player whose Reel makes sound waits (a hint says so) for a pointerdown on
 * it, or a keydown when its keys are on or the pointer is over it; a song playing
 * for another player goes on. update() with the same song id lets it go on, another
 * id switches, no song stops it, an error changes nothing. `m` mutes the speakers
 * (not the analysis, not the recording). No sound to make: no audio context.
 *
 * Test hook (not for sketches): AsobiPlayer._internals holds the plain
 * functions for test/web/player-check.js, plus sound() (a copy of the sound's
 * state), feed(from, values) to pretend a source is heard (null stops),
 * connect(from, audioNode) to analyse a node as that source (null disconnects),
 * synth(ctx, destination, when, { sound } | { note }) to make an effect sound,
 * and fxBus(ctx, destination), the node they are summed into.
 */
(function (global) {
  "use strict";

  var SVG_NS = "http://www.w3.org/2000/svg";
  var HIDE_AFTER_MS = 2500;
  var MAX_SIDE = 1080;    // longest side of a recording, in pixels
  var RELEASE_MS = 30000; // the microphone closes this long after no player wants it
  var MAX_DEPTH = 32;     // parts inside parts, at most this deep
  // What the copies of parts may add to one frame (the playground's checker,
  // safe-reel.js, refuses a Reel that could add more).
  var COPY_LIMIT = 200000;
  var COPY_TEXT = 20000000;
  var T0;                 // the page's clock (from the first mount)

  var TEXT = {
    en: { record: "record", stop: "stop", code: "code", noRecorder: "Recording is not available in this browser.",
          waiting: "Working out the motion...", waitToRecord: "The motion is still being worked out. Try again in a moment.",
          listen: "click to listen", noMic: "No microphone: the picture will not hear the sound.",
          sound: "click for sound", muted: "muted", unmuted: "sound on", lost: ["A photo cannot be read.", "The song cannot be played."],
          noPaint: "This page cannot draw this picture: it needs asobi's check.js and paint.js.",
          refused: "This picture did not pass asobi's check, so it was not drawn.",
          paused: "paused", deaf: "This picture doesn't listen to sound", osc: "OSC comes in through the live view: asobi FILE.rb", out: "OSC goes out from the live view: asobi FILE.rb",
          midi: ["click to connect MIDI", "MIDI needs https and Chrome, Edge or Firefox", "MIDI is blocked: allow it in the site settings", "no MIDI device: plug one in"] },
    ja: { record: "録画", stop: "停止", code: "コード", noRecorder: "このブラウザでは録画できません。",
          waiting: "動きを用意しています…", waitToRecord: "動きを用意しているところです。少し待ってからもう一度どうぞ。",
          listen: "クリックで音を聞きます", noMic: "マイクが使えないため、絵は音を聞けません。",
          sound: "クリックで音が出ます", muted: "消音", unmuted: "消音を解除", lost: ["読めない写真があります。", "曲を再生できません。"],
          noPaint: "このページではこの絵を描けません。asobi の check.js と paint.js が要ります。",
          refused: "この絵は asobi の確かめを通らなかったので、描きませんでした。",
          paused: "一時停止", deaf: "この絵は音を聞いていません", osc: "OSC はライブ表示(asobi ファイル.rb)で受けます", out: "OSC はライブ表示(asobi ファイル.rb)から送ります",
          midi: ["クリックで MIDI につなぎます", "MIDI は https の Chrome・Edge・Firefox で", "MIDI が止められています:サイトの設定で許可を", "MIDI の機材がありません:つないでください"] }
  };

  var CSS = [
    ".asobi-root{position:relative;width:100%;height:100%;overflow:hidden;background:white;",
    "  font-family:system-ui,-apple-system,sans-serif}",
    ".asobi-root>svg.asobi-svg,.asobi-root>canvas{position:absolute;left:0;top:0;width:100%;height:100%;display:block}",
    ".asobi-controls{position:absolute;top:10px;right:10px;display:flex;gap:6px;align-items:center;",
    "  opacity:0;pointer-events:none;transition:opacity .4s}",
    ".asobi-controls.asobi-on{opacity:1;pointer-events:auto}",
    ".asobi-btn{font:12px/1 system-ui,-apple-system,sans-serif;color:#fff;background:rgba(20,20,24,.55);",
    "  border:1px solid rgba(255,255,255,.35);border-radius:999px;padding:6px 11px;cursor:pointer}",
    ".asobi-btn:hover{background:rgba(20,20,24,.8)}",
    ".asobi-note{font:12px/1.3 system-ui,sans-serif;color:#fff;background:rgba(20,20,24,.75);",
    "  border-radius:6px;padding:5px 9px}",
    ".asobi-recdot{position:absolute;top:12px;left:12px;width:12px;height:12px;border-radius:50%;",
    "  background:#e5262b;box-shadow:0 0 0 2px rgba(255,255,255,.8);display:none;",
    "  animation:asobi-blink 1.2s ease-in-out infinite}",
    ".asobi-recdot.asobi-on{display:block}",
    "@keyframes asobi-blink{50%{opacity:.35}}",
    // The "still working out the motion" sign: a small grey dot where the
    // recording dot sits. It fades in only if the wait is not over at once.
    ".asobi-wait{position:absolute;top:13px;left:13px;width:8px;height:8px;border-radius:50%;",
    "  background:rgba(130,130,140,.9);box-shadow:0 0 0 2px rgba(255,255,255,.7);display:none;opacity:0;",
    "  animation:asobi-breathe 1.6s ease-in-out .4s infinite}",
    ".asobi-wait.asobi-on{display:block}",
    ".asobi-recdot.asobi-on~.asobi-wait{left:34px}",
    "@keyframes asobi-breathe{0%,100%{opacity:.3}50%{opacity:.85}}",
    // The quiet "click to listen" hint (and the one-time "no microphone" note).
    ".asobi-listen{position:absolute;left:50%;bottom:14px;transform:translateX(-50%);display:none;",
    "  font:12px/1.3 system-ui,-apple-system,sans-serif;color:rgba(255,255,255,.9);background:rgba(20,20,24,.4);",
    "  border-radius:999px;padding:5px 12px;pointer-events:none;white-space:nowrap}",
    ".asobi-listen.asobi-on{display:block}",
    ".asobi-code{position:absolute;left:0;top:0;right:0;bottom:0;margin:0;padding:48px 20px 20px;overflow:auto;",
    "  box-sizing:border-box;display:none;background:none;color:#f4f4f6;",
    "  font:14px/1.5 ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;white-space:pre;tab-size:2}",
    ".asobi-code.asobi-on{display:block}",
    ".asobi-line{display:block;width:max-content;min-height:1.5em;padding:0 8px;",
    "  background:rgba(14,14,20,.72);text-shadow:0 1px 2px rgba(0,0,0,.6)}",
    ".asobi-line.asobi-blank{background:none}",
    ".asobi-error{position:absolute;left:0;right:0;bottom:0;max-height:38%;overflow:auto;box-sizing:border-box;",
    "  margin:0;padding:12px 18px;display:none;background:rgba(150,20,30,.93);color:#fff;",
    "  font:14px/1.5 ui-monospace,SFMono-Regular,Menlo,Consolas,monospace;white-space:pre-wrap;word-break:break-word}",
    ".asobi-error.asobi-on{display:block}",
    // P's badge; bottom right, L's meter (4th bar: the beat lamp) over the sliders.
    ".asobi-paused{position:absolute;top:8px;left:10px}.asobi-recdot.asobi-on~.asobi-paused{left:32px}",
    ".asobi-meter{display:none}.asobi-corner{position:absolute;right:10px;bottom:10px;pointer-events:none}",
    ".asobi-corner,.asobi-knobs{display:grid;justify-items:end;gap:5px}.asobi-corner .asobi-note,.asobi-meter.asobi-on{display:flex;align-items:center;gap:5px}",
    ".asobi-knobs{opacity:0;transition:opacity .4s}.asobi-knobs.asobi-on{opacity:1;pointer-events:auto}",
    ".asobi-meter.asobi-on{flex-flow:column wrap-reverse;align-items:flex-start;max-height:80vh}.asobi-meter i{width:4px;height:14px;background:#fff;transform-origin:bottom}.asobi-meter i+i+i+i{background:#fc3}"
  ].join("\n");

  function injectStyle() {
    if (document.getElementById("asobi-style")) return;
    var s = document.createElement("style");
    s.id = "asobi-style";
    s.textContent = CSS;
    (document.head || document.documentElement).appendChild(s);
  }

  function el(tag, cls, parent) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (parent) parent.appendChild(e);
    return e;
  }

  function validReel(r) {
    return r && Array.isArray(r.frames) && r.frames.length > 0;
  }

  // withSound: the video also carries asobi's sound (H.264 + AAC first, then webm).
  function pickMime(withSound) {
    if (typeof MediaRecorder === "undefined" || !MediaRecorder.isTypeSupported) return null;
    var list = withSound ?
      ["video/mp4;codecs=avc1,mp4a.40.2", "video/webm;codecs=vp9,opus", "video/webm;codecs=vp8,opus", "video/webm", "video/mp4"] :
      ["video/mp4;codecs=avc1", "video/mp4", "video/webm;codecs=vp9", "video/webm;codecs=vp8", "video/webm"];
    for (var i = 0; i < list.length; i++) if (MediaRecorder.isTypeSupported(list[i])) return list[i];
    return null;
  }

  function clamp01(v) { return v > 0 ? (v < 1 ? v : 1) : 0; } // NaN -> 0

  // How far to move toward a target in dt seconds, for a time constant tau.
  function ease(dt, tau) { return 1 - Math.exp(-dt / tau); }

  // Values (section 16, 値): a press's or beat's, t s after it; a key's switch
  // [on, at, s] at c: how far from off (0) to on (1), end to end in 0.5 s.
  var own = Function.call.bind(Object.prototype.hasOwnProperty), EARS = ["mic", "music"], WHAT = ["volume", "low", "mid", "high", "pitch"];
  function fall(t) { return t > -1e-9 && t < 0.5 ? Math.pow(1 - 2 * Math.max(t, 0), 2) : 0; }
  function swing(w, c) { return w ? clamp01(w[2] + (w[0] ? c - w[1] : w[1] - c) * 2) : 0; }

  // ==== the outside beat (section 19), a line: [beat, when (ms), beats a ms, how far off: made good in a beat]

  function lineAt(L, t) { t = (t - L[1]) * L[2]; return L[0] + t + L[3] * Math.min(t, 1); }

  // L from now on, after a hit at t, per a beat; n: which beat it is, or NaN. H: the last hits, [t, beat, n].
  function lineHit(L, H, t, n, per, now) {
    var z = H[H.length - 1] || [], e = (t - z[0]) * L[2], k = Math.round(e), d = z[2] - n + 1, m = n - z[1], x = 0, y = 0, p = 0, q = 0;
    if (!(e <= 2.5 || t - z[0] <= 3100) || n < z[2] - 15 && e > 1.5 || per > 1 && e > 0.5) H.length = 0, k = n === n ? n : Math.round(lineAt(L, t) * per) / per; // first, after a rest, or tick from 0
    else { // so many on: as n says (0 after 3: 1; bars of H.m), else 1, or lost ones
      k = per > 1 ? n === n ? m : 1 / per : n > z[2] ? n - z[2] : d > 1 && (k !== 1 || d === H.m || !(H.m = d)) && H.m ? m - H.m * Math.round((m - e + 0.3) / H.m) : k > 1 && Math.abs(e - k) < 0.2 && H.some((h, i) => i && h[1] - H[i - 1][1] < 1.5) ? k : 1;
      if (per > 1 ? n === n : k <= 0 || (H[1] || k * 150 > t - z[0]) && k > 1.5 * e + 0.4 && k > 1.5) H.forEach((h) => { h[1] += k - e; }), k = e; // moved, not faster
      k += z[1];
    }
    H.push([t, k, n]);
    if (H[per > 1 ? per : 4]) H.shift();
    H.forEach((h) => { x += h[0] / H.length; y += h[1] / H.length; });
    H.forEach((h) => { p += (h[0] - x) * (h[1] - y); q += (h[0] - x) ** 2; }); // least squares
    p = Math.min(Math.max(p / q || L[2], 1 / 3000), 1 / 150); // 20 to 400 BPM
    q = lineAt(L, now); y += (now - x) * p - q;
    return y * y > 1 / per ? [q + y, now, p, 0] : [q, now, p, y];
  }

  // ==== MIDI (section 19), the page's. now: a name => [0 to 1, when]; keys: note@channel@port => [how hard, port]; song: the clock's next tick; why: T.midi's

  var midi = { users: [], now: new Map(), keys: new Map(), names: [], roll: 0 };
  function midiNow(a) { return (midi.now.get(a) || [0])[0]; }
  function midiHard(a) { return Math.max(0, ...[...midi.keys].map(([k, x]) => k.startsWith(a + "@") && x[0])); } // a key: as on the hardest

  async function midiStart(go) { // go: clicked; else where allowed before
    var m = midi, a;
    if (!navigator.requestMIDIAccess) return m.why = 1;
    m.why = null;
    try {
      if (!go) {
        a = await navigator.permissions.query({ name: "midi" });
        a.onchange = () => m.on || midiStart();
        if (a.state !== "granted") return m.why = 0;
      }
      if (m.on) return;
      m.on = 1;
      a = m.held = await navigator.requestMIDIAccess(); // (or collected)
      (a.onstatechange = () => { // plugged in, or out: its keys go up
        m.names = [];
        a.inputs.forEach((p) => { if (p.state === "connected") m.names.push(p.name), p.onmidimessage = (e) => midiHear(p, e); });
        m.keys.forEach((x) => { if (x[1].state > "connected") x[0] = 0; });
        m.now.forEach((x, a) => { if (a[0] === "n" && x[1]) x[0] = midiHard(a); });
        m.why = m.names.length ? null : 3;
      })();
    } catch (e) { m.why = m.on ? 2 : 0; m.on = 0; }
  }
  // A note, a CC, one clock's tick, start, stop, place; else dropped.
  function midiHear(p, e) {
    var m = midi, d = e.data || [], [s, n, v] = d, k = s >> 4, now = performance.now(), t = Math.min(e.timeStamp || now, now), names = [], a, c, hit;
    if (d.length !== (s < 243 ? 3 : 1) || (n | v) > 127) return;
    if ([242, 248, 250, 251, 252].includes(s)) {
      if (m.from !== p) { if (t - m.tick < 1000) return; m.from = p; m.song = NaN; }
      if (s === 248) { m.tick = t; m.users.forEach((u) => u.midi(t)); m.song += m.roll; }
      else if (s === 242) m.song = (n + v * 128) * 6;
      else if (m.roll = +(s < 252), s === 250) m.song = 0;
      m.jump = s !== 248 && s !== 252;
    }
    if (k !== 11 && k >> 1 !== 4) return;
    a = m.last = (k > 9 ? "cc:" : "note:") + n; c = "@" + (s % 16 + 1); v = k > 8 ? v / 127 : 0;
    hit = k > 9 ? v > 0.5 && midiNow(a + c) < 0.5 : v > 0; // a button: up past the middle
    if (k < 10) m.keys.set(a + c + "@" + p.id, [v, p]);
    for (c of [c, ""]) {
      m.now.set(a + c, [k > 9 ? v : midiHard(a + c), t]);
      names.push(a + c);
      if (k < 10) names.push("note:*" + c), m.now.set("note:*" + c, [v, t]), hit && m.now.set("pitch" + c, [n / 127, t]);
    }
    m.users.forEach((u) => u.midi(t, hit ? names : []));
  }

  // ==== parts: markers, copies, frames

  var MARKER = /<!--asobi:([A-Za-z0-9_-]+)-->/g;

  // "a<!--asobi:p1-->b" -> ["a", "p1", "b"]: text at even places, part ids at odd.
  function parseFrame(s) {
    var out = [], last = 0, m;
    s = String(s);
    MARKER.lastIndex = 0;
    while ((m = MARKER.exec(s))) {
      out.push(s.slice(last, m.index), m[1]);
      last = m.index + m[0].length;
    }
    out.push(s.slice(last));
    return out;
  }

  // What a Reel's parts (list: a Canvas reel's reacts) need, worked out once per
  // Reel. Frames are parsed when first shown. Returns null when it has no usable parts.
  function prepare(reel, list) {
    var parts = list || reel.parts;
    if (!parts || typeof parts !== "object") return null;
    var has = { click: false, hover: false, key: false, beat: false, mouse: false, mic: false, music: false, sound: false };
    var prep = { reel: reel, parts: list || {}, cache: { "": [] }, ids: [], has: has };
    for (var id in parts) {
      var d = parts[id], t, f;
      if (!list && (!d || !Array.isArray(d.frames) || d.frames.length === 0)) continue;
      prep.parts[id] = d; prep.cache[id] = []; prep.ids.push(id);
      t = d.turn; f = d.from || t === "beat" && "mic"; // "mic" is the default
      if (partSound(d)) has.sound = true;
      if (/^(click|hover|key|beat)$/.test(t)) has[d.once ? "once" : t] = has[t] = true;
      if (t === "value" && (f === "mouse_x" || f === "mouse_y")) has.mouse = true;
      if ((t === "beat" || t === "value") && (f === "mic" || f === "music")) has[f] = true;
      if (d.key) has.key = true; // a value's too
      if (d.beat) has.beat = has[d.beat] = true;
    }
    return prep.ids.length ? prep : null;
  }

  // The sound a part plays when it starts: { sound: "pop" } or { note: 60 }; null for
  // none (also for value parts, and for a name that is not one of the six: silent).
  function partSound(d) {
    if (!d || d.turn === "value") return null;
    if (typeof d.sound === "string" && SOUNDS.hasOwnProperty(d.sound)) return { sound: d.sound };
    if (typeof d.note === "number" && d.note >= 0 && d.note <= 127) return { note: d.note };
    return null;
  }

  // The song a Reel plays: { id, src, volume } or null.
  function songOf(r) {
    var s = r && r.song;
    if (!s || typeof s.src !== "string" || s.src === "") return null;
    var v = Number(s.volume);
    return { id: String(s.id || s.src), src: s.src, volume: s.volume === undefined || s.volume === null || !isFinite(v) ? 1 : clamp01(v) };
  }

  // A frame, parsed. A part's frame also knows what one copy adds: cost (its
  // <g>, its elements and its markers) and text (its length).
  function parsed(prep, id, i) {
    var c = prep.cache[id];
    if (c[i]) return c[i];
    var text = String(id === "" ? prep.reel.frames[i] : prep.parts[id].frames[i]);
    var list = parseFrame(text);
    if (id !== "") { list.cost = 1 + elementsIn(text) + (list.length - 1) / 2; list.text = text.length; }
    return (c[i] = list);
  }

  // How many elements a piece of SVG text opens ("<" and a letter).
  function elementsIn(s) {
    var n = 0, i = -1, c;
    while ((i = s.indexOf("<", i + 1)) !== -1) {
      c = s.charCodeAt(i + 1) | 32;
      if (c >= 97 && c <= 122) n++;
    }
    return n;
  }

  // Build the frame to show. pick(id, k, part) says which frame copy k of a
  // part shows now. Returns { pieces, copies }: pieces joined is the SVG text;
  // copies[i] = { id, k, idx, parent, from, to } in document order, where
  // pieces[from] is the copy's opening <g> and pieces[to - 1] its </g>.
  // Copies stop where the next would pass COPY_LIMIT or COPY_TEXT in all.
  function compose(prep, topIdx, pick) {
    var pieces = [], copies = [], counts = {}, room = { cost: COPY_LIMIT, text: COPY_TEXT };
    function walk(list, parent, depth) {
      for (var i = 0; i < list.length; i++) {
        if (i % 2 === 0) { if (list[i]) pieces.push(list[i]); continue; }
        var id = list[i], d = prep.parts[id];
        if (!d || depth >= MAX_DEPTH || room.cost < 0) { pieces.push("<!--asobi:" + id + "-->"); continue; } // left as it was
        var k = counts[id] || 0;
        var n = d.frames.length, f = pick(id, k, d) | 0;
        if (f < 0 || f >= n) f = 0;
        var inner = parsed(prep, id, f);
        if (inner.cost > room.cost || inner.text > room.text) { room.cost = -1; pieces.push("<!--asobi:" + id + "-->"); continue; }
        room.cost -= inner.cost; room.text -= inner.text;
        counts[id] = k + 1;
        var c = { id: id, k: k, idx: f, parent: parent, from: pieces.length, to: 0 };
        copies.push(c);
        pieces.push('<g data-asobi-part="' + id + '" data-asobi-n="' + k + '">');
        walk(inner, copies.length - 1, depth + 1);
        pieces.push("</g>");
        c.to = pieces.length;
      }
    }
    walk(parsed(prep, "", topIdx), -1, 0);
    return { pieces: pieces, copies: copies };
  }

  // Same copies in the same places (only their frames may differ)?
  function sameShape(a, b) {
    if (!a || a.copies.length !== b.copies.length) return false;
    for (var i = 0; i < a.copies.length; i++) {
      if (a.copies[i].id !== b.copies[i].id || a.copies[i].parent !== b.copies[i].parent) return false;
    }
    return true;
  }

  // A value 0..1 -> one of n frames.
  function valueIndex(v, n) { return Math.round(clamp01(v) * (n - 1)); }

  // A frame of a motion started at `start` (ms), played once at fps; -1 when over.
  // A clock a moment behind a click (the sound took a while): frame 0, never over.
  function onceIndex(start, now, fps, n) {
    var f = Math.floor(((now - start) / 1000) * (Number(fps) > 0 ? Number(fps) : 1));
    return f < 0 ? 0 : f < n ? f : -1;
  }

  // ==== sound analysis
  // Each value is 0..1. Levels are measured in dB and mapped linearly from a
  // floor to the recent peak, so a quiet room and a loud club both use the
  // whole range. All times are in seconds.

  var SILENT_DB = -100;   // anything lower is silence
  var RANGE_DB = 24;      // 0..1 spans this many dB below the recent peak
  var PEAK_FALL = 2;      // dB per second the remembered peak sinks (automatic sensitivity)
  var MIN_SPAN_DB = 6;    // the peak stays at least this far above the floor
  var GATE_DB = 6;        // volume: sound must be this far above the room's noise
  var NOISE_SMOOTH = 0.1; // the noise follower looks at the level smoothed this much
  var NOISE_RISE = 3;     // seconds (time constant) the noise estimate takes to climb
  var NOISE_MAX = -50;    // dBFS: louder than this is never "noise" (it is music)
  var BAND_SPAN = 30;     // a band this far below the overall peak counts as empty
  var ATTACK = 0.01;      // time constants of the shown value: fast up,
  var RELEASE = 0.15;     //   slower down
  var PITCH_LOW = 80, PITCH_HIGH = 4000; // Hz at pitch 0 and 1 (log scale)
  var PITCH_SMOOTH = 0.08;
  var PITCH_HOLD = 2;     // seconds pitch holds its value when it is too quiet to tell,
  var PITCH_FADE = 0.5;   //   then eases back to 0
  var PITCH_MIN = 0.05;   // volume (target) needed to tell the pitch
  // A beat is a sudden rise of the low sounds: the "onset", how many dB the
  // low frequencies (20-250 Hz) rose since the last measurement, on average
  // per frequency bin (kicks give about 25, hats and wobbles under 7).
  var BEAT_MIN = 10;         // the onset must be at least this,
  var BEAT_K = 4;            // and at least BEAT_K times the recent average onset,
  var BEAT_AVG = 1;          // averaged over about this long (seconds),
  var BEAT_REST = 0.2;       // and not sooner than this after the last beat,
                             // while the volume is above the room's noise

  // One level (volume or a band). step(db, dt, peakFloor) updates
  // me.target (the level now, 0..1) and me.value (eased, what is shown).
  function makeLevel(gated) {
    var me = { peak: SILENT_DB, noise: SILENT_DB, slow: SILENT_DB, target: 0, value: 0 };
    me.step = function (db, dt, peakFloor) {
      if (!(db > SILENT_DB)) db = SILENT_DB; // also -Infinity and NaN
      var floor = SILENT_DB;
      if (gated) { // follow the room's noise: drops at once, climbs in a few seconds, never above NOISE_MAX
        if (me.slow === SILENT_DB) me.slow = me.noise = Math.min(db, NOISE_MAX); // the first sound heard
        me.slow += (db - me.slow) * ease(dt, NOISE_SMOOTH);
        me.noise = me.slow < me.noise ? me.slow : Math.min(me.noise + (me.slow - me.noise) * ease(dt, NOISE_RISE), NOISE_MAX);
        floor = Math.max(SILENT_DB, me.noise + GATE_DB);
      }
      me.peak = db > me.peak ? db : me.peak - PEAK_FALL * dt;
      var least = Math.max(floor, peakFloor > SILENT_DB ? peakFloor : SILENT_DB) + MIN_SPAN_DB;
      if (me.peak < least) me.peak = least;
      var low = Math.max(floor, me.peak - RANGE_DB);
      me.target = db <= low ? 0 : Math.min(1, (db - low) / (me.peak - low));
      me.value += (me.target - me.value) * ease(dt, me.target > me.value ? ATTACK : RELEASE);
      if (me.target === 0 && me.value < 0.004) me.value = 0; // silence is exactly 0
      return me.value;
    };
    return me;
  }

  // Pitch from the "centre" of the sound in Hz (0 when too quiet to tell).
  function makePitch() {
    var me = { value: 0, quiet: 0 };
    me.step = function (hz, dt) {
      if (hz > 0) {
        var t = clamp01(Math.log(hz / PITCH_LOW) / Math.log(PITCH_HIGH / PITCH_LOW));
        me.value += (t - me.value) * ease(dt, PITCH_SMOOTH);
        me.quiet = 0;
      } else if ((me.quiet += dt) > PITCH_HOLD) {
        me.value -= me.value * ease(dt, PITCH_FADE);
        if (me.value < 0.004) me.value = 0;
      }
      return me.value;
    };
    return me;
  }

  // Beats from the low onset (see BEAT_MIN) over time: true on a beat.
  function makeBeat() {
    var avg = 0, last = -1e9, prev = null;
    return function (onset, now) {
      var dt = prev === null ? 0.016 : Math.min(0.1, Math.max(0.001, now - prev));
      prev = now;
      var need = Math.max(BEAT_MIN, BEAT_K * avg);
      avg += (onset - avg) * ease(dt, BEAT_AVG);
      if (onset >= need && now - last >= BEAT_REST) { last = now; return true; }
      return false;
    };
  }

  // Band k (e[k] to e[k + 1] Hz) in dB: the volume plus its share of the bins (spec, dB, hz apart).
  function bandDb(spec, hz, e, volume, out) {
    var n = e.length - 1, all = 0, i, j = 0, k, lo, p, w;
    for (k = 0; k < n; k++) out[k] = 0;
    for (i = 1; spec && i < spec.length && j < n; i++) {
      lo = (i - 0.5) * hz; p = Math.pow(10, spec[i] / 10) / hz;
      while (j < n && e[j + 1] <= lo) j++;
      for (k = j; k < n && e[k] < lo + hz; k++) { all += w = p * (Math.min(lo + hz, e[k + 1]) - Math.max(lo, e[k])); out[k] += w; }
    }
    for (k = 0; k < n; k++) out[k] = out[k] > 0 ? volume + 10 * Math.log10(out[k] / all) : SILENT_DB;
  }

  // The whole analysis of one source, fed with measurements:
  // { volume: dB, low: dB, mid: dB, high: dB, centre: Hz, onset: dB, spec, hz }
  // (bandDb's), now and dt in seconds. band(n, j): band j of n, 40 Hz to 16 kHz.
  function makeListener() {
    var vol = makeLevel(true), pitch = makePitch(), beat = makeBeat();
    var bands = { low: makeLevel(false), mid: makeLevel(false), high: makeLevel(false) };
    var me = { volume: 0, low: 0, mid: 0, high: 0, pitch: 0, beats: 0, sets: [] };
    me.band = function (n, j) {
      var s = me.sets[n], k;
      if (!s) for (s = me.sets[n] = { e: [], db: [], lv: [] }, k = 0; k <= n; k++) { s.e[k] = 40 * Math.pow(400, k / n); s.lv[k] = makeLevel(false); }
      return s.lv[j].value;
    };
    me.step = function (m, now, dt) {
      me.volume = vol.step(m.volume, dt);
      var open = vol.target > 0, n, s, j; // below the room's noise, every band is silent too
      for (var name in bands) me[name] = bands[name].step(open ? m[name] : SILENT_DB, dt, vol.peak - BAND_SPAN);
      for (n = 1; n < me.sets.length; n++) if ((s = me.sets[n])) { // empty: 30 + 10 log(n / 3) dB under the peak
        bandDb(m.spec, m.hz, s.e, m.volume, s.db);
        for (j = 0; j < n; j++) s.lv[j].step(open ? s.db[j] : SILENT_DB, dt, vol.peak - BAND_SPAN - 10 * Math.log10(n / 3));
      }
      me.pitch = pitch.step(vol.target > PITCH_MIN ? m.centre : 0, dt);
      if (beat(open ? m.onset : 0, now)) me.beats++;
    };
    return me;
  }

  // Measure an AnalyserNode once per frame and feed a listener.
  var FFT_SIZE = 2048; // about 43 ms at 48 kHz: short enough for beats
  function makeAnalysis(ctx, input) {
    var an = ctx.createAnalyser();
    an.fftSize = FFT_SIZE;
    an.smoothingTimeConstant = 0; // the listener does its own smoothing
    input.connect(an);
    var freq = new Float32Array(an.frequencyBinCount), wave = new Float32Array(an.fftSize);
    var hz = ctx.sampleRate / an.fftSize, top = Math.min(freq.length, Math.floor(12000 / hz) + 1);
    var lows = Math.max(2, Math.ceil(250 / hz)), before = new Float32Array(lows).fill(SILENT_DB);
    var me = makeListener(), m = { volume: 0, low: 0, mid: 0, high: 0, centre: 0, onset: 0 }, big = null;
    me.read = function (now, dt) {
      if (me.sets.length) { // bands: an analysis of 4096 too
        if (!big) { big = ctx.createAnalyser(); big.fftSize = 4096; big.smoothingTimeConstant = 0; input.connect(big); m.hz = ctx.sampleRate / 4096; }
        big.getFloatFrequencyData(m.spec = m.spec || new Float32Array(2048));
      }
      an.getFloatTimeDomainData(wave);
      var sq = 0, i;
      for (i = 0; i < wave.length; i++) sq += wave[i] * wave[i];
      m.volume = 10 * Math.log10(sq / wave.length); // dBFS of the RMS
      an.getFloatFrequencyData(freq);
      var most = -Infinity;
      for (i = 1; i < top; i++) if (freq[i] > most) most = freq[i];
      var all = 0, low = 0, mid = 0, high = 0, w = 0, wl = 0, rise = 0, floor = Math.max(SILENT_DB, most - 60);
      for (i = 1; i < lows; i++) { // onset: how much the low bins rose since last time
        var d = freq[i] > floor ? freq[i] : floor;
        if (d > before[i]) rise += d - before[i];
        before[i] = d;
      }
      m.onset = rise / (lows - 1);
      for (i = 1; i < top; i++) {
        var f = i * hz, p = Math.pow(10, freq[i] / 10);
        all += p;
        if (f < 250) low += p; else if (f < 2000) mid += p; else high += p;
        if (f >= 40 && freq[i] > floor) { var a = Math.sqrt(p); w += a; wl += a * Math.log(f); } // pitch: by loudness of each part, leakage ignored
      }
      // Each band on the same dB scale as the volume: volume + its share of the power.
      m.low = all > 0 ? m.volume + 10 * Math.log10(low / all) : SILENT_DB;
      m.mid = all > 0 ? m.volume + 10 * Math.log10(mid / all) : SILENT_DB;
      m.high = all > 0 ? m.volume + 10 * Math.log10(high / all) : SILENT_DB;
      m.centre = w > 0 ? Math.exp(wl / w) : 0;
      me.step(m, now / 1000, dt);
    };
    me.disconnect = function () { try { input.disconnect(an); if (big) input.disconnect(big); } catch (e) { /* already gone */ } };
    return me;
  }

  // ---- the page's sound: one microphone and one graph for every player
  var sound = {
    state: "off",      // the microphone: "off" | "starting" | "on" | "refused"
    ctx: null, stream: null, input: null,
    graph: null,       // asobi's own sound: { ctx, heard, out, mute, fx, fxOut } (see the header)
    songs: {},         // song id -> { id, src, volume, users, el, node, gain, blocked, failed }
    voices: [],        // effect sounds still sounding, oldest first
    played: [],        // test hook: the last effect sounds started
    muted: false, muteEvent: null,
    sources: { mic: null, music: null }, // analyses; "music" listens to graph.heard
    fed: { mic: null, music: null },     // test hook: pretend values
    fedBeats: { mic: 0, music: 0 },
    wanting: [],       // players whose Reel asks for the microphone
    making: [],        // players whose Reel makes sound (a song, or parts with a sound)
    releaseTimer: 0, lastRead: -1
  };

  function listSet(list, item, on) {
    var i = list.indexOf(item);
    return on ? i < 0 && list.push(item) : i >= 0 && list.splice(i, 1);
  }

  function soundWant(token, mic, own) {
    if (!listSet(sound.wanting, token, mic) & !listSet(sound.making, token, own)) return; // the timer goes on
    clearTimeout(sound.releaseTimer);
    if (sound.wanting.length) return;
    if (sound.state === "on" || sound.state === "starting" || (sound.ctx && !sound.making.length)) {
      sound.releaseTimer = setTimeout(soundRelease, RELEASE_MS);
    }
  }

  // The page's audio context, made or woken. Must run inside a click or key press.
  function contextNow() {
    var AC = global.AudioContext || global.webkitAudioContext;
    if (!AC) return null;
    try {
      if (!sound.ctx) sound.ctx = new AC();
      if (sound.ctx.state === "suspended") {
        var p = sound.ctx.resume();
        if (p && p.catch) p.catch(function () { /* stays suspended: the next click tries again */ });
      }
    } catch (e) { return null; }
    return sound.ctx;
  }

  // Must run inside a click or key press: browsers allow audio only then.
  // mic: open the microphone; own: start asobi's own sound.
  function soundStart(mic, own) {
    if (own) outStart();
    if (mic) micStart();
  }

  function micStart() {
    if (sound.state !== "off") return;
    var md = global.navigator && navigator.mediaDevices;
    if (!md || !md.getUserMedia) { sound.state = "refused"; return; }
    sound.state = "starting";
    if (!contextNow()) { sound.state = "refused"; return; }
    md.getUserMedia({ audio: { echoCancellation: false, noiseSuppression: false, autoGainControl: false } }).then(
      function (stream) {
        if (sound.state !== "starting" || !sound.ctx) { stream.getTracks().forEach(function (t) { t.stop(); }); return; }
        sound.stream = stream;
        sound.input = sound.ctx.createMediaStreamSource(stream);
        connectSource("mic", sound.input);
        sound.state = "on";
      },
      // Refused: the microphone stays off; asobi's own sound goes on.
      function () { if (sound.state === "starting") { sound.state = "refused"; if (!sound.graph && !sound.making.length) closeContext(); } });
  }

  // Listen to a Web Audio node as a source ("mic" or "music"); null disconnects.
  function connectSource(from, node) {
    if (sound.sources[from]) sound.sources[from].disconnect();
    sound.sources[from] = node ? makeAnalysis(node.context, node) : null;
  }

  function closeContext() {
    for (var id in sound.songs) songStop(sound.songs[id]);
    if (sound.graph) { connectSource("music", null); sound.graph = null; }
    sound.voices = [];
    if (sound.ctx) { try { sound.ctx.close(); } catch (e) { /* closed */ } }
    sound.ctx = null;
  }

  // RELEASE_MS after the last player stopped wanting it: the microphone closes,
  // and the audio context too when no player makes sound.
  function soundRelease() {
    if (sound.wanting.length) return;
    connectSource("mic", null);
    if (sound.stream) sound.stream.getTracks().forEach(function (t) { t.stop(); });
    sound.stream = null; sound.input = null;
    if (sound.state !== "refused") sound.state = "off";
    if (!sound.making.length) closeContext();
  }

  // ---- asobi's own sound
  var MAX_VOICES = 16;   // effect sounds at once; the oldest stops for a new one
  var FX_LEVEL = 0.8;    // loudness of the effect sounds next to a song at volume 1

  // Start the graph and every song a player wants. Inside a click or key press.
  function outStart() {
    var ctx = contextNow();
    if (!ctx) return;
    if (!sound.graph) {
      var g = { ctx: ctx };
      g.heard = ctx.createGain();
      g.out = ctx.createGain();
      g.mute = ctx.createGain();
      g.mute.gain.value = sound.muted ? 0 : 1;
      g.heard.connect(g.out);
      g.out.connect(g.mute);
      g.mute.connect(ctx.destination);
      g.fx = fxBus(ctx, g.heard);   // effect sounds the analysis hears
      g.fxOut = fxBus(ctx, g.out);  // effect sounds of a part that beats on "music"
      sound.graph = g;
      connectSource("music", g.heard);
    }
    for (var id in sound.songs) if (heardBy(sound.songs[id])) songPlay(sound.songs[id]);
  }

  // A song starts only for a player that was clicked (or got a key): a page
  // holds many players, and a click in one must not start another's song.
  // Once playing, it goes on while any player wants it (and is not paused).
  function heardBy(e) {
    for (var i = 0; i < e.users.length; i++) if (e.users[i].started && !e.users[i].paused) return true;
    return false;
  }

  // Effect sounds are summed here: a gentle compressor, then a soft ceiling
  // under full scale, so that many at once never clip.
  function fxBus(ctx, to) {
    var level = ctx.createGain(), comp = ctx.createDynamicsCompressor(), ceil = ctx.createWaveShaper();
    level.gain.value = FX_LEVEL;
    comp.threshold.value = -8; comp.knee.value = 4; comp.ratio.value = 12;
    comp.attack.value = 0.002; comp.release.value = 0.15;
    ceil.curve = softCeiling();
    level.connect(comp); comp.connect(ceil); ceil.connect(to);
    return level;
  }

  var ceilingCurve = null;
  function softCeiling() { // straight up to 0.5, then bends toward 0.95
    if (ceilingCurve) return ceilingCurve;
    var n = 2049, c = new Float32Array(n);
    for (var i = 0; i < n; i++) {
      var x = (i / (n - 1)) * 2 - 1, a = Math.abs(x);
      var y = a <= 0.5 ? a : 0.5 + 0.45 * Math.tanh((a - 0.5) / 0.45);
      c[i] = x < 0 ? -y : y;
    }
    return (ceilingCurve = c);
  }

  function soundRunning() {
    if (!sound.graph || !sound.ctx || sound.ctx.state !== "running") return false;
    for (var id in sound.songs) if (sound.songs[id].blocked) return false;
    return true;
  }

  // ---- the song: a media element, so even an hour-long mix streams
  // A player wants one song (or none, s = null). Players that want the same id
  // share it; a song no player wants stops.
  function songWant(token, s) {
    var id = s ? s.id : null, e;
    for (var k in sound.songs) {
      e = sound.songs[k];
      if (k === id || e.users.indexOf(token) < 0) continue;
      listSet(e.users, token, false);
      if (!e.users.length) songStop(e);
    }
    if (!s) return;
    e = sound.songs[id] || (sound.songs[id] = { id: id, src: s.src, volume: s.volume, users: [],
                                                el: null, node: null, gain: null, blocked: false, failed: false });
    listSet(e.users, token, true);
    if (e.volume !== s.volume) {
      e.volume = s.volume;
      if (e.gain) e.gain.gain.setTargetAtTime(s.volume, e.gain.context.currentTime, 0.03);
    }
    if (e.failed) token.came(0, e); // it failed before this player came
    if (sound.graph && heardBy(e)) songPlay(e);
  }

  function songPlay(e) {
    var g = sound.graph;
    if (!e.el) {
      var a = e.el = document.createElement("audio");
      a.loop = true; a.preload = "auto"; a.src = e.src;
      a.addEventListener("error", function () { e.failed = true; console.warn("asobi cannot play song " + e.id); e.users.forEach(function (u) { u.came(0, e); }); });
      e.node = g.ctx.createMediaElementSource(a);
      e.gain = g.ctx.createGain();
      e.gain.gain.value = e.volume;
      e.node.connect(e.gain);
      e.gain.connect(g.heard);
    }
    if (!e.el.paused || e.failed) return;
    var p = e.el.play();
    if (p && p.then) {
      p.then(function () { e.blocked = false; },
             function (err) { if (err && err.name === "NotAllowedError") e.blocked = true; }); // (or stopped)
    }
  }

  function songStop(e) {
    delete sound.songs[e.id];
    if (!e.el) return;
    e.el.pause();
    e.el.removeAttribute("src");
    try { e.el.load(); } catch (err) { /* nothing to load */ }
    try { e.node.disconnect(); e.gain.disconnect(); } catch (err) { /* gone with the context */ }
  }

  // ---- effect sounds, made with Web Audio
  // Each maker builds one sound starting at t into v.out; v.at(t) sets when it is over.
  var noise = { ctx: null, buffer: null };
  function noiseBuffer(ctx) {
    if (noise.ctx !== ctx) {
      var b = ctx.createBuffer(1, ctx.sampleRate, ctx.sampleRate), d = b.getChannelData(0), seed = 7;
      for (var i = 0; i < d.length; i++) { seed = (seed * 16807) % 2147483647; d[i] = seed / 1073741823.5 - 1; }
      noise.ctx = ctx; noise.buffer = b;
    }
    return noise.buffer;
  }

  var SOUNDS = {
    pop: function (v, t) { // a soft blip that drops in pitch
      var o = v.osc("sine", 900, t);
      o.frequency.exponentialRampToValueAtTime(260, t + 0.12);
      o.connect(v.env(0.8, 0.003, 0.15, t));
    },
    kick: function (v, t) {
      var o = v.osc("sine", 160, t);
      o.frequency.exponentialRampToValueAtTime(45, t + 0.14);
      o.connect(v.env(1, 0.002, 0.42, t));
      var c = v.osc("triangle", 900, t); // the beater's click
      c.frequency.exponentialRampToValueAtTime(200, t + 0.02);
      c.connect(v.env(0.25, 0.001, 0.02, t));
    },
    snare: function (v, t) {
      var n = v.noise(t), hp = v.filter("highpass", 1200, 0.7);
      n.connect(hp); hp.connect(v.env(0.55, 0.001, 0.2, t));
      var o = v.osc("triangle", 190, t);
      o.frequency.exponentialRampToValueAtTime(150, t + 0.08);
      o.connect(v.env(0.5, 0.001, 0.1, t));
    },
    hat: function (v, t) {
      var n = v.noise(t), hp = v.filter("highpass", 7500, 0.7);
      n.connect(hp); hp.connect(v.env(0.7, 0.001, 0.055, t));
    },
    clap: function (v, t) { // three quick slaps, then the room
      var n = v.noise(t), bp = v.filter("bandpass", 1300, 1.1);
      n.connect(bp);
      for (var i = 0; i < 3; i++) bp.connect(v.env(0.8, 0.001, 0.011, t + i * 0.011));
      bp.connect(v.env(0.7, 0.002, 0.2, t + 0.033));
    },
    bell: function (v, t) { // a ring of about a second
      var parts = [[1, 0.5, 1.3], [2.01, 0.22, 0.9], [2.76, 0.16, 0.6], [5.4, 0.07, 0.3]];
      for (var i = 0; i < parts.length; i++) {
        v.osc("sine", 880 * parts[i][0], t).connect(v.env(parts[i][1], 0.002, parts[i][2], t));
      }
    }
  };

  // A note: a soft pluck of about half a second at the note's pitch.
  function pluck(v, t, note) {
    var f = 440 * Math.pow(2, (note - 69) / 12);
    var lp = v.filter("lowpass", Math.min(f * 8, 16000), 0.8);
    lp.frequency.exponentialRampToValueAtTime(Math.min(f * 1.5, 16000), t + 0.3);
    v.osc("triangle", f, t).connect(lp);
    var h = v.osc("sine", f * 2, t), hg = v.ctx.createGain();
    hg.gain.value = 0.25;
    h.connect(hg); hg.connect(lp);
    lp.connect(v.env(0.7, 0.004, 0.5, t));
  }

  // One effect sound into dest, starting at `when`. Returns the voice
  // { out, sources, end } or null for no sound (an unknown name).
  function synth(ctx, dest, when, what) {
    var make = what && typeof what.sound === "string" && SOUNDS.hasOwnProperty(what.sound) ? SOUNDS[what.sound] : null;
    var isNote = !make && what && typeof what.note === "number" && what.note >= 0 && what.note <= 127;
    if (!make && !isNote) return null;
    var out = ctx.createGain();
    var v = { ctx: ctx, out: out, sources: [], end: when };
    v.osc = function (type, f, t) {
      var o = ctx.createOscillator();
      o.type = type; o.frequency.setValueAtTime(f, t);
      v.sources.push(o);
      return o;
    };
    v.noise = function () {
      var s = ctx.createBufferSource();
      s.buffer = noiseBuffer(ctx); s.loop = true;
      v.sources.push(s);
      return s;
    };
    v.filter = function (type, f, q) {
      var b = ctx.createBiquadFilter();
      b.type = type; b.frequency.setValueAtTime(f, when); b.Q.value = q;
      return b;
    };
    // A gain that rises to peak in `attack` s from t, then fades in `decay`.
    v.env = function (peak, attack, decay, t) {
      var g = ctx.createGain();
      g.gain.setValueAtTime(0, when);
      g.gain.setValueAtTime(0, t);
      g.gain.linearRampToValueAtTime(peak, t + attack);
      g.gain.exponentialRampToValueAtTime(0.0005, t + attack + decay);
      g.gain.linearRampToValueAtTime(0, t + attack + decay + 0.01);
      g.connect(out);
      if (t + attack + decay + 0.01 > v.end) v.end = t + attack + decay + 0.01;
      return g;
    };
    if (make) make(v, when); else pluck(v, when, what.note);
    out.connect(dest);
    for (var i = 0; i < v.sources.length; i++) { v.sources[i].start(when); v.sources[i].stop(v.end + 0.02); }
    v.sources[0].onended = function () { try { out.disconnect(); } catch (e) { /* gone */ } };
    return v;
  }

  // Play a part's sound now on the page's graph. bypass: straight to [out],
  // not heard by the "music" analysis.
  function fxPlay(what, bypass, part) {
    var g = sound.graph;
    if (!g || !what) return;
    var now = g.ctx.currentTime, list = sound.voices;
    while (list.length && list[0].end < now) list.shift();
    while (list.length >= MAX_VOICES) { // too many: the oldest fades out at once
      var old = list.shift();
      try {
        old.out.gain.cancelScheduledValues(now);
        old.out.gain.setValueAtTime(old.out.gain.value, now);
        old.out.gain.linearRampToValueAtTime(0, now + 0.01);
        for (var i = 0; i < old.sources.length; i++) old.sources[i].stop(now + 0.015);
      } catch (e) { /* already over */ }
    }
    var v = synth(g.ctx, bypass ? g.fxOut : g.fx, now + 0.005, what);
    if (!v) return;
    list.push(v);
    var note = { part: part, at: performance.now() };
    if (what.sound) note.sound = what.sound; else note.note = what.note;
    sound.played.push(note);
    if (sound.played.length > 64) sound.played.shift();
  }

  function setMuted(on) {
    sound.muted = on;
    var g = sound.graph;
    if (g) g.mute.gain.setTargetAtTime(on ? 0 : 1, g.ctx.currentTime, 0.015);
  }

  // Measure every source once per animation frame, however many players ask.
  function soundRead(now) {
    if (now === sound.lastRead) return;
    var dt = sound.lastRead < 0 ? 0.016 : Math.min(0.1, Math.max(0.001, (now - sound.lastRead) / 1000));
    sound.lastRead = now;
    for (var from in sound.sources) if (sound.sources[from] && !sound.fed[from]) sound.sources[from].read(now, dt);
  }

  function soundValue(from, what, n, j, src) { // n: band j of n; src: a lead's or as heard (null: none)
    if (src === undefined) src = sound.fed[from] || sound.sources[from];
    var v = !src ? 0 : !n ? src[what || "volume"] : src.band ? src.band(n, j) : src.bands && src.bands.length === n && src.bands[j];
    return typeof v === "number" ? v : 0;
  }

  function soundBeats(from) {
    return (sound.sources[from] ? sound.sources[from].beats : 0) + sound.fedBeats[from];
  }

  // ==== the player

  function mount(element, options) {
    options = options || {};
    var useControls = options.controls !== false, useKnobs = useControls || options.knobs === true;
    var useKeys = options.keys !== false, shows;
    var useSound = options.sound !== false;
    var useCode = options.code !== false;
    var useGrain = options.grain !== false;
    var lang = options.language || "auto";
    if (lang === "auto") lang = /^ja/i.test((global.navigator && navigator.language) || "") ? "ja" : "en";
    var T = TEXT[lang] || TEXT.en;

    injectStyle();

    // ---- DOM
    var root = el("div", "asobi-root");
    element.appendChild(root);

    var svg = document.createElementNS(SVG_NS, "svg");
    svg.setAttribute("class", "asobi-svg");
    svg.setAttribute("preserveAspectRatio", "xMidYMid meet");
    svg.setAttribute("stroke-linejoin", "round");
    svg.setAttribute("stroke-linecap", "round");
    var bgRect = document.createElementNS(SVG_NS, "rect"); // background, also used when recording
    var content = document.createElementNS(SVG_NS, "g");
    svg.appendChild(bgRect);
    svg.appendChild(content);
    root.appendChild(svg);
    var paper = el("canvas", "asobi-canvas", root), pen = null; // a Canvas reel's picture
    paper.style.display = "none";

    var codeBox = el("pre", "asobi-code", root);
    var errorBox = el("pre", "asobi-error", root);
    var recDot = el("div", "asobi-recdot", root);
    var waitDot = el("div", "asobi-wait", root); // outside the <svg>, so never in a recording
    waitDot.title = T.waiting;
    var listenHint = el("div", "asobi-listen", root); // outside the <svg> too
    var controls = el("div", "asobi-controls", root);
    var note = el("span", "asobi-note", controls);
    note.hidden = true;
    var recBtn = el("button", "asobi-btn", controls);
    var codeBtn = el("button", "asobi-btn", controls);
    recBtn.type = codeBtn.type = "button";
    controls.onclick = (e) => e.detail && e.target.blur(); // Space is for the picture
    recBtn.textContent = "● " + T.record;
    codeBtn.textContent = "</> " + T.code;
    if (!useCode) codeBtn.style.display = "none";
    if (!useControls) controls.style.display = "none";
    var badge = el("div", "asobi-paused asobi-note", root), corner = el("div", "asobi-corner", root);
    var meter = el("div", "asobi-meter", corner), knobs = el("div", "asobi-knobs", corner);
    badge.textContent = T.paused; badge.hidden = true;

    // ---- state
    var reel = null;            // last good reel
    var prep = null;            // its parts, worked out (null: no parts)
    var pic = null, checked = null, fx; // a Canvas reel: AsobiPaint's picture and the checked copy (null: SVG)
    var drawn = "", dirty = false, ratio = 0; // the canvas: what was drawn (its size and place)
    var drive = new Float64Array(0), halt = drive, turn = { drive: [], halt: [] }, opt = { grain: useGrain, drive: drive, halt: halt, beat: turn }; // how it is drawn
    if (T0 === undefined) T0 = performance.now();
    var pending = false;        // is that reel a quick first look (the motion is on its way)?
    var waiting = false;        // was a first look held back (the whole Reel is on its way)?
    var held = null;            // a frame mirrored from another window (hold), or null
    var reelId = 0;             // bumps on every good reel
    // The clock (s): from zero (ms), never reset by update(), frozen while paused (fresh: all
    // drawn once more as it is). Times below are on it. An SVG Reel counts from born.
    var zero = T0, frozen = null, born = (performance.now() - T0) / 1000, fresh;
    var shown = { id: -1, idx: -1 };
    var shownParts = null; // what compose() gave for the frame on screen
    var copyEls = null; // the copies' <g> elements on screen, in document order
    var raf = 0, destroyed = false, frameAt = performance.now(); // the latest frame's time (ms)
    var hideTimer = 0, noteTimer = 0, lost = [];
    var token = { started: false, came: came, midi: heardMidi }; // this player, for the page's sound (started: clicked, or got a key)
    // Part state, kept across update() by part id (and copy number).
    var playFrom = {}; // "p1" or "p1|3" -> when a one-time play started
    var hoverFrom = {}, left = {}; // "p1|3" -> when the pointer came over that copy, and when it left it
    var halts = {}; // a toggle react switched off: 3 -> [when, on again?]
    var switches = new Map(), presses = new Map(), knobVals = new Map(), moved = new Set(), knobNames, oscs = new Map(), oscOn, oscTo, S = []; // a key's switch, press; sliders
    var beats = {}, beatAt = { mic: -1e9, music: -1e9 }, lamps = {}, ears = null, earsAt = 0, heardNow = {}, meterOn, meterKey;
    var tempo = {}, spb, from, line = null, hits = [], still = 0, marks = {}, olds = {}; // the beat: its signal; at P; at times on the clock
    var me = Math.random().toString(36).slice(2), send, sendUntil = 0, sent, leader = null, leaderHidden, heard;
    var pointer = { x: 0, y: 0, inside: false, seen: false, vx: 0, vy: 0 }, was = pointer;
    var hint = { shown: "", toldNoMic: false, noMicUntil: 0, flash: "", flashUntil: 0 };
    var wants = { mic: false, own: false }; // what the Reel needs: the microphone, asobi's own sound

    function ck(now) { return frozen === null ? (now - zero) / 1000 : frozen; }
    function beatOf(c) { return line ? frozen === null ? lineAt(line, zero + c * 1000) : still : c / spb; }
    // Seconds by the beat from s to c: where it was at s is kept.
    function turned(s, c) {
      if (!line) return c - s;
      var b = beatOf(c), m = marks[s] || olds[s];
      marks[s] = m = m <= b ? m : b - (c - s) * 1000 * line[2];
      return (b - m) * spb;
    }
    // A hit of the outside beat; a stage goes by its lead's line.
    function strike(t, n, per) {
      var now = performance.now(), L = lineHit(line || [still = beatOf(ck(now)), now, 1 / spb / 1000, 0], hits, t, n, per, now);
      if (leader === null || leaderHidden) line = L;
    }
    // MIDI at t: names hit (or none), or the clock's tick.
    function heardMidi(t, names) {
      if (!names) return tempo.midi && strike(t, midi.jump || !hits[0] ? midi.song / 24 : NaN, 24);
      fresh = true;
      if (prep && frozen === null && (leader === null || leaderHidden)) press(prep.ids.filter((i) => names.includes(prep.parts[i].midi)), ck(t));
    }
    function vals() { return pic && checked.values || {}; }
    function frameIndex(c) {
      var fps = Number(reel.fps) > 0 ? Number(reel.fps) : 1;
      return Math.floor(Math.max(0, c - born) * fps) % reel.frames.length;
    }

    // The code goes on the picture line by line, each line with its own
    // tight backing (like subtitles), so the picture stays visible.
    function setCode(text) {
      while (codeBox.firstChild) codeBox.removeChild(codeBox.firstChild);
      if (typeof text !== "string" || text === "") return;
      text.replace(/\n$/, "").split("\n").forEach(function (line) {
        var row = el("span", "asobi-line" + (line.trim() === "" ? " asobi-blank" : ""), codeBox);
        row.textContent = line;
      });
    }

    function viewOf(r) {
      var v = r.view;
      return Array.isArray(v) && v.length === 4 && v[2] > 0 && v[3] > 0 ? v : [0, 0, 100, 100];
    }

    function applyReel() {
      var v = viewOf(reel), bg = pic ? "rgba(" + checked.background + ")" : reel.background || "white";
      svg.setAttribute("viewBox", v.join(" "));
      root.style.background = bg;
      bgRect.setAttribute("x", v[0]); bgRect.setAttribute("y", v[1]);
      bgRect.setAttribute("width", v[2]); bgRect.setAttribute("height", v[3]);
      bgRect.setAttribute("fill", bg);
      setCode(reel.code);
      // A Canvas reel: the svg stays, empty and unseen, as the box the view fits.
      svg.style.visibility = pic ? "hidden" : "";
      paper.style.display = pic ? "" : "none";
      if (pic) content.innerHTML = "";
      else paper.width = paper.height = 0; // its pixels go
      redraw();
    }

    // Sizes the canvas at CSS size x the pixel ratio (2 at most): true when it
    // changed. Where it reaches past the svg's box, it fits the view widened
    // to the canvas (the background stays on the paper).
    function measure() {
      dirty = false;
      ratio = Math.min(global.devicePixelRatio || 1, 2);
      var b = paper.getBoundingClientRect(), a = svg.getBoundingClientRect(), v = checked.view;
      var w = Math.round(b.width * ratio), h = Math.round(b.height * ratio), s = Math.min(a.width / v[2], a.height / v[3]);
      var key = [w, h, b.left - a.left, b.top - a.top, b.width - a.width, b.height - a.height].join();
      if (key === drawn) return false;
      drawn = key;
      if (paper.width !== w || paper.height !== h) { paper.width = w; paper.height = h; }
      if (s > 0 && s < Infinity && key !== [w, h, 0, 0, 0, 0].join()) {
        v = [v[0] + (b.left - a.left - (a.width - v[2] * s) / 2) / s, v[1] + (b.top - a.top - (a.height - v[3] * s) / 2) / s,
             b.width / s, b.height / s];
      }
      return !!(opt.view = w && h && v);
    }

    // Each react's drive and halt at c: true when one changed. Paused, only sliders' (but
    // all once when fresh).
    function drives(now, c, all) {
      sense(now, c);
      if (all) olds = marks, marks = {};
      for (var R = pic.reacts, i = 0, d, v, s, h, u, k, changed = false; i < R.length; i++) {
        d = R[i]; h = k = Infinity;
        if (!all && !d.slider) continue;
        if (d.turn === "value") v = u = partValue(d, c);
        else if (h = settle(i, c), (s = (loops(d) ? hoverFrom : playFrom)[i]) === undefined) v = u = 0;
        else {
          v = Math.max(0, c - s); u = Math.max(0, turned(s, c));
          if (h < k) k = u - turned(halts[i][0], c);
          if (v > d.length && !(u <= d.beats) && !loops(d) && !d.toggle) { if (!drive[i]) delete playFrom[i]; v = u = 0; } // over: at rest, then gone
        }
        turn.drive[i] = u; turn.halt[i] = k;
        if (drive[i] !== v || halt[i] !== h) { drive[i] = v; halt[i] = h; changed = true; }
      }
      return changed;
    }
    function loops(d) { return d.turn === "hover" && !d.once; }
    // A toggle react switched off ends every word's round, then rests (on again: goes on). Its halt.
    function settle(i, c) {
      var x = halts[i], s = playFrom[i], o = c - s; // over for o s
      if (!x) return Infinity;
      (pic.reacts[i].everys || []).forEach((r) => { // (below 0: in beats)
        var b = r < 0, v = b ? turned(s, c) : c - s, h = b ? v - turned(x[0], c) : x[0] - s;
        r = Math.abs(r);
        o = Math.min(o, (v - Math.ceil(h / r - 1e-9) * r) / (b && line ? line[2] * 1000 * spb : 1));
      });
      if (o < 0) return x[0] - s;
      delete halts[i];
      if (x[1]) playFrom[i] = c - o; else delete playFrom[i];
      return Infinity;
    }
    // Switches a toggle react on or off (undefined: the other way); true when on.
    function flip(i, on, c) {
      settle(i, c);
      var x = halts[i], p = playFrom[i] !== undefined;
      if (on === undefined) on = !(p && (!x || x[1]));
      if (!p) { if (on) playFrom[i] = c; } else if (x) x[1] = on; else if (!on) halts[i] = [c, false];
      return on;
    }

    // The reacts at x, y on the page, as last drawn.
    function hitAt(x, y) {
      var r = paper.getBoundingClientRect();
      return pic.hit((x - r.left) * pic.W / r.width, (y - r.top) * pic.H / r.height);
    }
    function resized() { dirty = true; }
    function redraw() { drawn = ""; dirty = true; }
    var boxes = typeof ResizeObserver === "function" ? new ResizeObserver(resized) : null;
    if (boxes) { boxes.observe(svg); boxes.observe(paper); }
    else if (global.addEventListener) global.addEventListener("resize", resized);

    // ---- which frame each part copy shows
    function partValue(d, c) {
      var v = rawValue(d, c), k = d.curve, n = k && k.length - 1, i;
      return k ? k[i = Math.min(Math.floor(v *= n), n - 1)] + (k[i + 1] - k[i]) * (v - i) : v;
    }
    function rawValue(d, c) {
      var f = d.from, k = d.key || d.hit && d.midi, o = oscs.get(d.osc) || [];
      if (d.slider) return knobVals.get(d.slider);
      if (d.osc) return d.hit ? fall(c - o[1]) : clamp01("hi" in d ? (o[0] - d.lo) / (d.hi - d.lo) : o[0]);
      if (k) return d.toggle ? (1 - Math.cos(Math.PI * swing(switches.get(k), c))) / 2 : fall(c - presses.get(k));
      if (d.midi) return midiNow(d.midi);
      if (d.beat) return fall(c - beatAt[d.beat]);
      if (f === "mouse_x") return pointer.vx;
      if (f === "mouse_y") return pointer.vy;
      if (f === "mic" || f === "music") return soundValue(f, d.what, d.band >= 0 && checked.values.bands, d.band, ears ? ears[f] : frozen === null ? undefined : heardNow[f]);
      return 0;
    }

    function pick(id, k, d, c) {
      var n = d.frames.length, f, key;
      if (d.turn === "value") return valueIndex(partValue(d, c), n);
      if (d.turn === "hover") {
        key = id + "|" + k;
        if (hoverFrom[key] === undefined) return 0;
        f = Math.floor((c - hoverFrom[key]) * (Number(d.fps) > 0 ? Number(d.fps) : 1));
        return f > 0 ? f % n : 0;
      }
      key = d.turn === "click" ? id + "|" + k : id; // key and beat: every copy together
      if (playFrom[key] === undefined) return 0;
      f = onceIndex(0, (c - playFrom[key]) * 1000, d.fps, n);
      if (f < 0) { delete playFrom[key]; return 0; } // over: rest at frame 0
      return f;
    }

    // The copies ("p1|3") the element e is inside, innermost first.
    function copiesAt(e) {
      var out = [];
      while (e && e !== content && e.getAttribute) {
        var id = e.getAttribute("data-asobi-part");
        if (id !== null) out.push(id + "|" + e.getAttribute("data-asobi-n"));
        e = e.parentNode;
      }
      return e === content ? out : [];
    }

    // The pointer's values: 0 and 1 are the edges of the view as drawn (not of bars at its sides).
    function aim(p) {
      var r = svg.getBoundingClientRect(), v = viewOf(reel), s = Math.min(r.width / v[2], r.height / v[3]), w = v[2] * s, h = v[3] * s;
      if (!(s > 0)) return;
      pointer.vx = clamp01((p.x - r.left - (r.width - w) / 2) / w);
      pointer.vy = clamp01((p.y - r.top - (r.height - h) / 2) / h);
    }

    // Before drawing: pointer values, hover, beats. Reads the layout of the
    // frame already on screen, so it never forces an extra layout.
    // Paused or following a lead, nothing starts or moves here (the meter's lamps light).
    function sense(now, c) {
      var has = prep.has, id, once, hit = {}, go = frozen === null && leader === null;
      if (has.mic || has.music) soundRead(now);
      EARS.forEach(function (f) {
        var b = soundBeats(f);
        if (b > beats[f]) { lamps[f] = now; if (go) hit[f] = 1, beatAt[f] = c; }
        beats[f] = b;
      });
      for (var i = 0; has.beat && i < prep.ids.length; i++) {
        var d = prep.parts[id = prep.ids[i]];
        if (d.turn === "beat" && hit[d.from || "mic"]) { playFrom[id] = c; sounding(id, once || (once = pic && {})); }
      }
      if (!go) return;
      if (has.mouse && pointer.seen) aim(pointer);
      if (has.hover && !pic) hover(copiesAt(pointer.inside && document.elementFromPoint(pointer.x, pointer.y)), c);
    }

    // The pointer is over these copies or reacts now: what it came over starts. Not one that plays (once)
    // and was left just now (between its lines), or is back at a pointer that stands.
    function hover(list, c, moved) {
      var k, old = hoverFrom;
      hoverFrom = {};
      list.forEach(function (k) {
        var id = ("" + k).split("|")[0], d = prep.parts[id];
        if (!d || d.turn !== "hover") return;
        hoverFrom[k] = k in old ? old[k] : c;
        if (k in old || playFrom[k] >= 0 && (!moved || moved !== true && Math.abs(c - left[k]) < .06)) return;
        if (d.once) playFrom[k] = c;
        sounding(id);
      });
      for (k in old) if (!(k in hoverFrom)) left[k] = c;
    }

    // A part starts to play: its sound, if it has one. A part that beats on
    // "music" plays past the analysis, so it never hears its own sound. once:
    // what this key or beat played (a Canvas react's copies).
    function sounding(id, once) {
      var d = prep.parts[id], what = partSound(d), k = [d.sound, d.note];
      once = once || {};
      once[d.send] = once[d.send] || !out(d.send);
      if (!token.started || !useSound) return; // a player makes sound only after a click or key in it
      if (what && !once[k]) fxPlay(what, d.turn === "beat" && d.from === "music", id);
      once[k] = 1;
    }

    // What goes out over OSC (section 18), each frame and as a react starts (hit: its send):
    // options.send(hit, [[number, value ...], ...], the clock, does it stand?, the beat's [clock, speed]).
    function out(hit) {
      var t = performance.now(), c = ck(t);
      if (options.send && S[0]) options.send(hit, S.map(function (s, j) { return s.map(function (d, i) { return i ? partValue(d, c) : j; }); }), c, frozen !== null, line && [beatOf(c) * spb, Math.max(1e-6, line[2] * 1000 * spb * (1 + ((t - line[1]) * line[2] < 1 && line[3])))]);
    }

    // Draw a Reel with parts: the whole frame when the top frame or the copies
    // changed, otherwise only the copies whose frame changed.
    function drawParts(idx, now, c) {
      sense(now, c);
      var next = compose(prep, idx, function (id, k, d) { return pick(id, k, d, c); });
      var prev = shownParts;
      shownParts = next;
      if (shown.id !== reelId || shown.idx !== idx || !sameShape(prev, next)) {
        content.innerHTML = next.pieces.join("");
        copyEls = null;
        return;
      }
      var replaced = [], stale = false;
      for (var i = 0; i < next.copies.length; i++) {
        var c = next.copies[i];
        replaced[i] = c.parent >= 0 && replaced[c.parent]; // already redrawn with its outer copy
        if (replaced[i] || c.idx === prev.copies[i].idx) continue;
        if (!copyEls) copyEls = content.querySelectorAll("[data-asobi-part]");
        copyEls[i].innerHTML = next.pieces.slice(c.from + 1, c.to - 1).join("");
        replaced[i] = true;
        if (i + 1 < next.copies.length && next.copies[i + 1].parent === i) stale = true; // it had copies inside
      }
      if (stale) copyEls = null;
    }

    // ---- the quiet hint: "click to listen" / "click for sound"
    function showHint(now) {
      var want = "", why = useSound && wants.midi && midi.why;
      if (why > 0 && !hint.midi) hint.midi = hint.flash = T.midi[why], hint.flashUntil = now + 6000;
      if (!why && hint.flash === hint.midi) hint.flashUntil = 0; // plugged in
      if (hint.flashUntil > now) want = hint.flash; // "muted" for a moment
      else if (wants.mic && sound.state === "off") want = T.listen;
      else if (wants.mic && sound.state === "refused" && !hint.toldNoMic) {
        hint.toldNoMic = true; // say it once, then never again
        hint.noMicUntil = now + 6000;
        want = T.noMic;
      } else if (hint.noMicUntil > now) want = T.noMic; // still showing the note
      else if (why === 0) want = T.midi[0];
      else if (wants.own && !(token.started && soundRunning())) want = T.sound;
      if (want === hint.shown) return;
      hint.shown = want;
      listenHint.textContent = want;
      listenHint.classList.toggle("asobi-on", want !== "");
    }

    // P on ctx when due, or through screen.js's effects (F: this canvas's helper, returned).
    function art(F, ctx, w, h, P, o, due) {
      if (checked.screen && global.AsobiScreen) (F = F || AsobiScreen.player(partValue, beatAt, lang, say)).paint(ctx, w, h, P, o, checked, due, frozen === null);
      else if (due) P.draw(ctx, w, h, o);
      return F;
    }

    // ---- render loop: touch the DOM only when what is shown changed
    function tick(now) {
      if (destroyed) return;
      frameAt = now;
      if (leader !== null && now - heard > 5000) drop(now); // the lead went quiet
      if (earsAt && now - earsAt > 500) ears = earsAt = 0; // its sound too
      var c = ck(now), all = frozen === null || fresh; // paused: the picture as it is
      fresh = false;
      if (pic) {
        if (shown.id !== reelId) { applyReel(); shown.id = reelId; }
        var again = prep && drives(now, c, all), p = pointer, n, k;
        out();
        if (dirty || ratio !== Math.min(global.devicePixelRatio || 1, 2)) again = measure() || again;
        opt.t = c; turn.t = line ? beatOf(c) * spb : c;
        if (opt.view) fx = art(fx, pen || (pen = paper.getContext("2d")), paper.width, paper.height, pic, opt, again || pic.moving && all);
        if (rec && rec.film) rec.film(now);
        if (now < sendUntil) tell(); // as drawn
        if (prep && prep.has.hover && frozen === null && leader === null) { // after drawing: from the next frame on, as in 0.3
          // Where some play once, all its way since the last frame: every pixel, 32 places at most.
          n = prep.has.once && was.inside && (!p.inside || was.inside === p.inside) ? Math.min(32, Math.ceil(Math.hypot(p.x - was.x, p.y - was.y))) : !was.inside;
          for (k = n || 1; k; k--) {
            was.x += (p.x - was.x) / k; was.y += (p.y - was.y) / k;
            if (n > 1 && prep.has.mouse) aim(was);
            hover(p.inside || k > 1 ? hitAt(was.x, was.y) : [], c, n);
          }
        }
      } else if (reel && held === null && all) {
        var idx = frameIndex(c);
        if (prep) {
          if (shown.id !== reelId) applyReel();
          drawParts(idx, now, c);
          shown.id = reelId; shown.idx = idx;
        } else if (shown.id !== reelId || shown.idx !== idx) {
          if (shown.id !== reelId) applyReel();
          content.innerHTML = reel.frames[idx];
          shown.id = reelId; shown.idx = idx;
        }
      }
      was = Object.assign({}, pointer);
      if (meterOn) showMeter(now);
      showHint(now); // touches the DOM only when the hint changes
      raf = requestAnimationFrame(tick);
    }
    raf = requestAnimationFrame(tick);

    // ---- update
    // The dot shows while a first look is on screen or held back.
    function setPending(on) {
      pending = on;
      waitDot.classList.toggle("asobi-on", pending || waiting);
    }

    // Keep the state of parts the new Reel has: a react by what it moves (DESIGN.md, section 18).
    function keepState(map, old) {
      var out = {}, now = prep ? prep.parts : [], to = {}, n = 3, a, b, i;
      function name(d) { return [d.turn, d.key, d.from, d.osc, d.midi, d.toggle, d.once] + "\n" + d.is; }
      function go(i, j) { if (a[i] && b[j] && a[i].split("\n", n) + "" === b[j].split("\n", n) + "") return to[i] = j, a[i] = b[j] = 0, 1; }
      if (pic && old && Object.keys(map)[0]) {
        a = old.map(name); b = now.map(name);
        for (i = 0; go(i, i); ) i++;
        for (i = a.length; go(--i, i + b.length - a.length); );
        for (; n; n--) a.forEach(function (s, i) { go(i, n === 2 ? b.indexOf(s) : i); });
      }
      for (i in map) if (pic ? i in to : now[i.split("|")[0]]) out[pic ? to[i] : i] = map[i];
      return out;
    }

    function showError(text, code) {
      errorBox.textContent = text;
      errorBox.classList.add("asobi-on");
      if (typeof code === "string") setCode(code);
      waiting = false;
      setPending(false); // no motion is coming after an error
      return reel; // keep the last good picture
    }

    // A Canvas reel checked and ready to draw ({ reel, pic }; no pic when unseen), or what to say instead.
    function canvasOf(next, unseen) {
      var C = global.AsobiCheck, P = global.AsobiPaint, copy;
      if (!C || !P) return T.noPaint;
      try { copy = C.reel(next); return { reel: copy, pic: unseen ? null : P.prepare(copy, options.image, came) }; }
      catch (e) { if (global.console) console.warn(e); return T.refused; }
    }

    // A photo came; one on screen or song q cannot be read: said once, not on a stage.
    function came(e, q) {
      if (e.type === "load") redraw();
      else if ((!e || pic && pic.photos.includes(q = e.target)) && !lost.includes(q.id) && lost.push(q.id) && controlsOn() && leader === null) say(T.lost[e ? 0 : 1]);
    }

    // Answers the Reel on screen afterwards (see the header).
    function update(next) {
      if (destroyed || !next) return reel;
      if (typeof next.error === "string" && next.error !== "") return showError(next.error, next.code);
      var first = next.pending === true && reel && !pending; // a first look over a whole Reel: held back (see the header)
      var made = next.asobi === "canvas" ? canvasOf(next, first) : null;
      if (typeof made === "string") return showError(made);
      errorBox.classList.remove("asobi-on");
      if (!made && !validReel(next)) return reel;
      if (first) {
        waiting = true;
        setPending(false);
        if (typeof next.code === "string") setCode(next.code);
        return reel;
      }
      reel = next; reelId++; held = null; waiting = false; setPending(next.pending === true);
      var old = pic && prep && prep.parts, c = ck(performance.now()), n, v;
      pic = made && made.pic; checked = made && made.reel;
      S = pic && checked.sends || [];
      tempo = pic && checked.tempo || {}; spb = 60 / tempo.bpm;
      if (from !== (n = tempo.osc || tempo.midi && "MIDI clock" || tempo.key)) from = n, line = null, hits = [];
      oscs = new Map((vals().osc || []).map(function (a) { return [a, oscs.get(a) || []]; })); // an address it no longer uses: its number goes
      prep = prepare(next, pic && pic.reacts.concat(Object.values(checked.screen || {}), S.flat()).filter(isNaN)); // + screen heads, sends'
      if (pic && drive.length !== (n = pic.reacts.length)) { opt.drive = drive = new Float64Array(n); opt.halt = halt = new Float64Array(n); }
      shownParts = null; copyEls = null; fresh = true;
      playFrom = keepState(playFrom, old); hoverFrom = keepState(hoverFrom, old); halts = keepState(halts, old);
      // A key's switch on starts its new reacts. Sliders moved keep their places by name, and 64 gone ones.
      if (pic) pic.reacts.forEach(function (d, i) { var w = d.turn !== "value" && d.toggle && switches.get(d.key || d.midi); if (w && w[0] && playFrom[i] === undefined) playFrom[i] = c; });
      n = vals().sliders || [];
      n.forEach(function (k, i) { v = moved.has(k) ? knobVals.get(k) : (vals().starts || [])[i] || 0; knobVals.delete(k); knobVals.set(k, v); });
      knobVals.forEach(function (a, k) { if (knobVals.size > n.length + 64) knobVals.delete(k), moved.delete(k); });
      if (useKnobs && (v = n.concat(vals().starts).join("\n")) !== knobNames) {
        knobNames = v; knobs.textContent = "";
        n.forEach(function (k) {
          var row = el("label", "asobi-note", knobs), r;
          row.textContent = k;
          r = el("input", "", row);
          r.type = "range"; r.max = 1; r.step = "any"; r.value = knobVals.get(k);
          r.setAttribute("aria-label", k);
          r.oninput = function () { knobVals.set(k, clamp01(+r.value)); moved.add(k); wake(); };
        });
      }
      var song = useSound ? songOf(next) : null;
      if (song && options.song) song.src = options.song(song.src) || (song = null);
      wants.mic = useSound && !!(prep && prep.has.mic);
      wants.own = useSound && !!(song || (prep && prep.has.sound));
      listSet(midi.users, token, wants.midi = !!(vals().midi || tempo.midi));
      if (wants.midi && midi.why === undefined) midiStart();
      soundWant(token, wants.mic, wants.own);
      songWant(token, song); // the same id goes on; another id switches; none stops it
      // Pointer reactions take touch drags for themselves (no page scrolling).
      root.style.touchAction = prep && (prep.has.hover || prep.has.mouse) ? "none" : "";
      if (!controlsOn()) controls.classList.remove("asobi-on");
      return reel;
    }

    // Another window's frame instead of this player's own (see the header).
    function hold(markup) {
      var next = typeof markup === "string" ? markup : null;
      if (destroyed || !reel || pic || (next === null && held === null)) return; // a Canvas reel has no frames to mirror
      held = next;
      shown.idx = -1; shownParts = null; copyEls = null; fresh = true; // its own frame is drawn afresh when let go
      if (held === null) return;
      if (shown.id !== reelId) { applyReel(); shown.id = reelId; }
      content.innerHTML = held;
    }

    // ---- controls visibility
    function controlsOn() { return useControls && !(reel && reel.controls === false); }

    // The buttons, and the sliders (also when the Reel hides the buttons).
    function wake() {
      var may = shows !== false, on = may && controlsOn(), k = may && useKnobs && !!knobs.firstChild;
      controls.classList.toggle("asobi-on", on);
      knobs.classList.toggle("asobi-on", k);
      clearTimeout(hideTimer);
      if (!on && !k) return;
      hideTimer = setTimeout(function () {
        if (shows || !note.hidden || controls.matches(":hover") || knobs.matches(":hover") || knobs.querySelector(":active")) wake();
        else { controls.classList.remove("asobi-on"); knobs.classList.remove("asobi-on"); }
      }, HIDE_AFTER_MS);
    }
    function hands(on) {
      if (on === shows) return;
      shows = on; errorBox.style.display = on === false ? "none" : "";
      wake();
    }
    root.addEventListener("mousemove", wake);
    root.addEventListener("touchstart", wake, { passive: true });

    // ---- pointer: position, clicks on parts, starting the sound
    function onPointerMove(e) {
      pointer.x = e.clientX; pointer.y = e.clientY;
      pointer.inside = "" + e.pointerId; pointer.seen = true;
    }
    function begin() {
      token.started = true;
      if (wants.mic || wants.own) soundStart(wants.mic, wants.own);
      if (wants.midi && midi.why === 0) midiStart(1);
    }
    function onPointerDown(e) {
      was.inside = false; // it came in here (a second finger)
      onPointerMove(e);
      begin();
      if (!prep || !prep.has.click || frozen !== null || leader !== null || onKnob(e.target)) return;
      if (prep.has.mouse) aim(pointer);
      // `click` is unreliable while the picture is replaced many times a second.
      var list = pic ? hitAt(e.clientX, e.clientY) : copiesAt(e.target), c = ck(performance.now());
      for (var i = 0; i < list.length; i++) {
        var k = list[i], id = ("" + k).split("|")[0], d = prep.parts[id];
        if (!d || d.turn !== "click") continue;
        if (d.toggle) { if (!flip(id, undefined, c)) continue; } // a pad: on, off
        else playFrom[k] = c; // a new click restarts it
        sounding(id);
      }
    }
    function onKnob(t) { return t && (t.parentNode === knobs || t.parentNode && t.parentNode.parentNode === knobs); }
    function onPointerLeave() { pointer.inside = false; }
    function onPointerUp(e) { if (e.pointerType === "touch") pointer.inside = false; } // a finger lifted hovers nothing
    root.addEventListener("pointermove", onPointerMove);
    root.addEventListener("pointerdown", onPointerDown);
    root.addEventListener("pointerleave", onPointerLeave);
    root.addEventListener("pointerup", onPointerUp);
    root.addEventListener("pointercancel", onPointerUp);

    // ---- code overlay
    function toggleCode() { codeBox.classList.toggle("asobi-on"); }
    codeBtn.addEventListener("click", toggleCode);

    // ---- full screen
    function toggleFullscreen() {
      var d = document;
      if (d.fullscreenElement || d.webkitFullscreenElement) {
        var exit = d.exitFullscreen || d.webkitExitFullscreen;
        if (exit) exit.call(d);
        return;
      }
      var whole = options.screen || root;
      var go = whole.requestFullscreen || whole.webkitRequestFullscreen;
      if (!go) return;
      var p = go.call(whole);
      if (p && p.catch) p.catch(function () { /* refused: stay as is */ });
    }

    // ---- recording
    var rec = null; // { recorder, timer, chunks, mime }

    function say(msg) {
      note.textContent = msg; note.hidden = false;
      wake();
      clearTimeout(noteTimer);
      noteTimer = setTimeout(function () { note.hidden = true; }, 4000);
    }

    // Serialise the current SVG (background included) at pixel size w x h.
    function svgSource(w, h) {
      var clone = svg.cloneNode(true);
      clone.setAttribute("xmlns", SVG_NS);
      clone.setAttribute("width", w);
      clone.setAttribute("height", h);
      clone.removeAttribute("class");
      return new XMLSerializer().serializeToString(clone);
    }

    function startRecording() {
      // A Reel that makes sound records it too: [out], before the mute (never the microphone).
      var g = wants.own ? sound.graph : null;
      var mime = pickMime(!!g);
      if (!mime || !reel) { say(T.noRecorder); return; }
      if (pending) { say(T.waitToRecord); return; } // a one-frame first look is not worth a video
      var v = viewOf(reel), scale = MAX_SIDE / Math.max(v[2], v[3]);
      var w = Math.max(2, Math.round(v[2] * scale / 2) * 2), h = Math.max(2, Math.round(v[3] * scale / 2) * 2);
      var canvas = document.createElement("canvas");
      canvas.width = w; canvas.height = h;
      var ctx = canvas.getContext("2d"), s, f, mine, of;
      ctx.globalCompositeOperation = "copy"; // see-through stays
      var fps = Number(reel.fps) >= 10 ? Math.min(Number(reel.fps), 60) : 30;
      if (prep || pic) fps = pic ? 60 : 30; // reacting parts change whenever they like, a still by the next save
      var stream = canvas.captureStream(fps), heard = null;
      if (g) {
        heard = g.ctx.createMediaStreamDestination();
        g.out.connect(heard);
        heard.stream.getAudioTracks().forEach(function (t) { stream.addTrack(t); });
      }
      var recorder;
      try { recorder = new MediaRecorder(stream, { mimeType: mime }); }
      catch (e) { if (heard) g.out.disconnect(heard); say(T.noRecorder); return; }
      var state = { recorder: recorder, chunks: [], mime: mime, timer: 0, busy: false, from: g && g.out, heard: heard };
      recorder.ondataavailable = function (e) { if (e.data && e.data.size) state.chunks.push(e.data); };
      recorder.onstop = function () {
        var ext = /mp4/.test(mime) ? "mp4" : "webm";
        var blob = new Blob(state.chunks, { type: mime.split(";")[0] });
        var a = document.createElement("a");
        a.href = URL.createObjectURL(blob);
        a.download = "asobi." + ext;
        document.body.appendChild(a); a.click(); a.remove();
        setTimeout(function () { URL.revokeObjectURL(a.href); }, 10000);
      };
      // The frame on screen now. Skips a tick while the last image loads.
      // A Canvas reel: from tick, its own picture, when the frame number at 60 fps
      // changed (from 4 ms before the first tick: steady at 60 and 120 Hz). A still: itself again.
      function draw(now) {
        if (pic) {
          if (now && !s) s = now - 4;
          if (f === (now = Math.floor((now - s) * 0.06))) return;
          f = now;
          if (of !== checked) mine = global.AsobiPaint.prepare(of = checked, options.image);
          else if (!pic.moving && !prep && !checked.screen && !pic.photos[0]) return ctx.drawImage(canvas, 0, 0);
          return (state.F = art(state.F, ctx, w, h, mine, Object.assign({}, opt, { grain: true, view: null }), 1));
        }
        if (state.busy) return;
        state.busy = true;
        var img = new Image();
        img.onload = function () { if (!pic) ctx.drawImage(img, 0, 0, w, h); state.busy = false; };
        img.onerror = function () { state.busy = false; };
        img.src = "data:image/svg+xml;charset=utf-8," + encodeURIComponent(svgSource(w, h));
      }
      draw();
      state.film = draw;
      state.timer = setInterval(function () { if (!pic) draw(); }, 1000 / fps);
      recorder.start();
      rec = state;
      recDot.classList.add("asobi-on");
      recBtn.textContent = "■ " + T.stop;
    }

    function stopRecording() {
      if (!rec) return;
      clearInterval(rec.timer);
      if (rec.recorder.state !== "inactive") rec.recorder.stop();
      if (rec.heard) { try { rec.from.disconnect(rec.heard); } catch (e) { /* the context is gone */ } }
      if (rec.F) rec.F.free();
      rec = null;
      recDot.classList.remove("asobi-on");
      recBtn.textContent = "● " + T.record;
    }

    function toggleRecording() { rec ? stopRecording() : startRecording(); }
    recBtn.addEventListener("click", toggleRecording);

    // ---- keys
    // Reaction keys always work; c, r and f only when the player's keys are on.
    // A part that asks for one of those letters by name takes it over.
    function sameKey(want, got) {
      want = String(want).toLowerCase();
      if (want === "space") want = " ";
      return want === String(got).toLowerCase();
    }

    // The parts a key plays or moves (one that names no key: any key does).
    function keyed(key) {
      return (prep ? prep.ids : []).filter(function (id) {
        var d = prep.parts[id], k = d.key;
        return (d.turn === "key" || d.turn === "value" && k) && (!k || sameKey(k, key));
      });
    }

    // A press starts the key's reacts (a value's: its fall), or flips its one switch, which
    // every react toggling with the key follows. All are set before any sounds or sends: what
    // is sent may read them. Paused, keys start nothing; a key held down plays once.
    function reactToKey(e) {
      if (!e.repeat && tempo.key && sameKey(tempo.key, e.key)) strike(e.timeStamp || performance.now(), NaN, 1);
      if (!e.repeat && frozen === null && leader === null) press(keyed(e.key), ck(performance.now()));
      return takes(e.key);
    }
    function press(ids, c) {
      var once = pic && {}, done = new Map();
      ids.filter(function (id) {
        var d = prep.parts[id], k = d.key || d.midi, value = d.turn === "value", w;
        if (d.toggle) {
          if (!done.has(k)) { done.set(k, w = switches.get(k)); switches.set(k, [!(w && w[0]), c, swing(w, c)]); }
          return !value && flip(id, switches.get(k)[0], c); // sounds when it goes on
        }
        if (value) presses.set(k, c); else playFrom[id] = c;
        return !value;
      }).forEach(function (id) { sounding(id, once); });
    }

    // Mute is for the whole page (one sound graph): one key press toggles it
    // once, however many players hear the key; each says so.
    function toggleMute(e) {
      if (sound.muteEvent !== e) { sound.muteEvent = e; setMuted(!sound.muted); }
      hint.flash = sound.muted ? T.muted : T.unmuted;
      hint.flashUntil = performance.now() + 1500;
    }

    function onKey(e) {
      if (e.metaKey || e.ctrlKey || e.altKey) return;
      var t = e.target && e.target.tagName, k = String(e.key).toLowerCase();
      // On a slider, the arrows, Home, End and Page keys move it; the rest are the player's.
      if (onKnob(e.target) ? /^(Arrow|Home|End|Page)/.test(e.key) : t === "INPUT" || t === "TEXTAREA" || t === "SELECT" || (e.target && e.target.isContentEditable)) return;
      // A key is this player's when its keys are on (the only player on the
      // page) or the pointer is over it; only then does it start the sound (L never: the meter).
      if ((useKeys || pointer.inside) && (k !== "l" || takes(e.key))) {
        begin();
      }
      if (reactToKey(e) || !useKeys || e.repeat) return;
      if (k === "c") { if (useCode) toggleCode(); }
      else if (k === "r") toggleRecording();
      else if (k === "f") toggleFullscreen();
      else if (k === "m") toggleMute(e);
      else if (k === "p") pause(frameAt); // a frame's time can be before the key's: on from the frame on screen
      else if (k === "l") { meterOn = !meterOn; meterKey = null; meter.classList.toggle("asobi-on", meterOn); }
    }
    document.addEventListener("keydown", onKey);

    // A key a reacting part names is the part's: shortcuts leave it alone.
    function takes(key) {
      return state().keys.some((k) => sameKey(k[0], key));
    }

    // P: the whole picture stops as it is (only the sliders work) and its song; again, on from there.
    function pause(now) {
      if (frozen === null) still = beatOf(ck(now)), frozen = ck(now), hear(); else { zero = now - frozen * 1000; frozen = null; }
      token.paused = frozen !== null; fresh = true;
      for (var k in sound.songs) { var e = sound.songs[k]; sound.graph && heardBy(e) ? songPlay(e) : e.el && e.el.pause(); }
      badge.hidden = !(token.paused && useControls);
    }

    // L: a row a sound the picture hears: low, mid, high and a lamp a beat lights; then the tempo, OSC's,
    // MIDI's (and what came last: the number of the knob you turn).
    function showMeter(now) {
      var r = EARS.filter(function (f) { return prep && prep.has[f]; }), k, o = [];
      oscs.forEach(function (x, a) { o.push((now - x[2] < 150 ? "● " : "○ ") + a + (0 in x ? " " + Math.round(x[0] * 100) / 100 : "")); });
      if (o[0]) o.unshift(oscOn ? "OSC " + oscOn : T.osc);
      if (S[0]) o = o.concat(oscTo ? "OSC → " + oscTo : T.out, Object.keys(Object.fromEntries(S)));
      if (wants.midi) o.push(T.midi[midi.why] || "MIDI: " + midi.names.join(", ").slice(0, 80), ...[...new Set((vals().midi || []).concat(midi.last || []))].map((a) =>
        (now - (midi.now.get(a) || [])[1] < 150 ? "● " : "○ ") + a.replace(":", " ") + " " + midiNow(a).toFixed(2)));
      if (spb) k = state(), o.unshift((k.beat % 1 < .2 ? "● " : "○ ") + Math.round(k.bpm) + " BPM" + (from ? " ← " + from : ""));
      if ((k = "" + [r, o]) !== meterKey) {
        meterKey = k; meter.textContent = "";
        (r.length || o[0] ? r : [T.deaf]).forEach(function (f) { var row = el("div", "asobi-note", meter), i = r.length && 4; row.textContent = f; while (i--) el("i", "", row); });
        o.forEach(function (a) { el("div", "asobi-note", meter).textContent = a; });
      }
      r.forEach(function (f, j) {
        [soundValue(f, "low"), soundValue(f, "mid"), soundValue(f, "high"), +(now - lamps[f] < 150)].forEach(function (a, i) { meter.children[j].children[i].style.transform = "scaleY(" + a + ")"; });
      });
    }

    // The tempo and the beat, what they are heard from, and the keys: on or off (null: no switch).
    function state() {
      var K = new Map(tempo.key && [[tempo.key, null]]);
      Object.values(prep ? prep.parts : {}).forEach(({ key: k, toggle: t }) => k && K.set(k, t ? !!(switches.get(k) || [])[0] : K.get(k) ?? null));
      return { bpm: line ? line[2] * 6e4 : tempo.bpm, beat: beatOf(ck(performance.now())), from, keys: [...K] };
    }

    // OSC (section 17): a declared address's number; new and not paused, its time and plays.
    function osc(m) {
      var now = performance.now(), o = oscs.get((m = Object(m)).a), once = {};
      if (fin(m.on)) oscOn = m.on;
      if (m.to) oscTo = m.to;
      if (!o) return;
      if (fin(m.v) && o[0] !== m.v) o[0] = m.v, fresh = true;
      if (m.was) return;
      o[2] = now;
      if (tempo.osc === m.a) strike(now - clamp01((Date.now() / 1000 - m.t) * 10) * 100, Math.abs(m.v) < 1e9 ? m.v : NaN, 1);
      if (frozen === null) o[1] = ck(now), pic.reacts.forEach(function (d, i) {
        if ((leader === null || leaderHidden) && d.turn === "osc" && d.osc === m.a) playFrom[i] = o[1], sounding(i, once);
      });
    }

    // A stage said hello (section 16, 窓どうしのメッセージ): the clock, values and
    // reacts now, then for 5 s what changed (once a frame) and the sound heard.
    function lead(f) { send = f; sent = {}; sendUntil = performance.now() + 5000; tell(); }
    function tell() {
      var p = [], h = [], i, x, L = line;
      post({ type: "clock", origin: performance.timeOrigin + zero, paused: frozen, hidden: !!document.hidden, beat: L && [L[0], L[1] - zero, L[2], L[3], still] });
      post({ type: "values", sliders: Object.fromEntries(knobVals), mouse: prep && prep.has.mouse ? [pointer.vx, pointer.vy] : null, midi: (vals().midi || []).map((a) => [a, midiNow(a)]) });
      if (pic) {
        for (i in playFrom) x = halts[i], p.push([+i, playFrom[i], x ? x[0] : null, !!x && x[1]]);
        for (i in hoverFrom) if (loops(pic.reacts[i])) h.push([+i, hoverFrom[i]]);
        post({ type: "react", n: pic.reacts.length, plays: p, hovers: h, switches: Object.fromEntries(switches), presses: Object.fromEntries(presses), marks: marks });
      }
      if (prep && (prep.has.mic || prep.has.music) && !document.hidden) { // paused: as heard then; hidden: none
        if (frozen === null) hear();
        emit({ type: "sound", mic: heardNow.mic, music: heardNow.music });
      }
    }
    // The sound now, as a stage gets it (taken at P: a paused picture draws with it).
    function hear() {
      var n = vals().bands;
      EARS.forEach(function (f) {
        var a = heardNow[f] = prep && prep.has[f] ? { beat: beatAt[f], bands: [] } : null, j = n;
        if (a) WHAT.forEach(function (k) { a[k] = soundValue(f, k); });
        while (a && j-- > 0) a.bands[j] = soundValue(f, 0, n, j);
      });
    }
    function post(m) { var k = JSON.stringify(m); if (sent[m.type] !== k) { sent[m.type] = k; emit(m); } }
    function emit(m) { m.id = me; try { send(m); } catch (e) { sendUntil = 0; } } // a closed channel: quiet
    function bye() { if (send) emit({ type: "bye" }); }
    function onShow() { if (performance.now() < sendUntil) tell(); }
    document.addEventListener("visibilitychange", onShow);
    if (global.addEventListener) global.addEventListener("pagehide", bye);

    // As a stage: a lead's message, checked whole before it is used (false: dropped). Only
    // numbers (values clamped), and only the names and keys this picture declares.
    function follow(m) { try { return take(m, performance.now()); } catch (e) { return false; } }
    function need(ok) { if (!ok) throw 0; }
    function fin(x) { return typeof x === "number" && x - x === 0; }
    function tm(x) { need(fin(x)); return x; }
    function one(x) { return clamp01(tm(x)); }
    function take(m, now) {
      var t = m.type, v = vals(), R = pic ? pic.reacts : [], A = m.mouse, P = {}, H = {}, F = {}, S = new Map(), Q = new Map(), x = {}, b = {}, B = {}, f;
      function at(i, hover) { var d = R[i]; need(i === +i && d && d.turn !== "value" && loops(d) === hover); return d; }
      need(typeof m.id === "string" && m.id.length <= 32);
      if (t === "clock") {
        tm(m.origin); need(typeof m.hidden === "boolean");
        x = m.paused === null ? null : tm(m.paused);
        if (b = m.beat) { b = b.map(tm); need(b.length === 5 && b[2] > 0); }
        if (m.id !== leader) { // the first visible lead; another only while this one hides
          if (m.hidden || leader !== null && !leaderHidden) return false;
          leader = m.id; hoverFrom = {};
        }
        leaderHidden = m.hidden; zero = m.origin - performance.timeOrigin; frozen = x;
        if (line = from && b || null) { // the hits heard here count as there
          b[1] += zero; still = b[4];
          f = hits[0] && Math.round(lineAt(line, hits[0][0]) - hits[0][1]);
          hits.forEach((h) => { h[1] += f; });
        }
      } else if (m.id !== leader) return false;
      else if (t === "bye") drop(document.hidden ? now : frameAt); // as P (hidden: no frames)
      else if (t === "values") {
        (v.sliders || []).forEach(function (k) { if (own(m.sliders, k)) S.set(k, one(m.sliders[k])); });
        if (A !== null) { need(A.length === 2); A = [one(A[0]), one(A[1])]; pointer.vx = A[0]; pointer.vy = A[1]; }
        (m.midi || []).map(([a, x]) => [a, [one(x)]]).forEach(([a, x]) => { if ((v.midi || []).includes(a) && !(midi.now.get(a) || [])[1]) midi.now.set(a, x); }); // (heard here: newer)
        S.forEach(function (a, k) { knobVals.set(k, a); moved.add(k); });
      } else if (t === "sound") {
        EARS.forEach(function (f) {
          var s = m[f], o = x[f] = s && { bands: [] }, j = v.bands;
          if (s === null) return;
          b[f] = tm(s.beat);
          WHAT.forEach(function (k) { o[k] = one(s[k]); });
          if (s.bands && s.bands.length === (j || 0)) while (j--) o.bands[j] = one(s.bands[j]);
        });
        ears = x; earsAt = now;
        for (f in b) beatAt[f] = b[f];
      } else if (t === "react") {
        need(m.n === R.length && m.plays.length <= R.length && m.hovers.length <= R.length);
        m.plays.forEach(function (a) { var d = at(a[0], false); P[a[0]] = tm(a[1]); if (a[2] !== null) { need(d.toggle); H[a[0]] = [tm(a[2]), a[3] === true]; } });
        m.hovers.forEach(function (a) { at(a[0], true); F[a[0]] = tm(a[1]); });
        for (f in m.marks) B[f] = tm(m.marks[f]);
        (v.toggles || []).forEach(function (k) { var a = own(m.switches, k) && m.switches[k]; if (a) S.set(k, [a[0] === true, tm(a[1]), one(a[2])]); });
        (pic && prep ? prep.parts : R).forEach(function (d) { var k = d.key || d.midi; if (d.turn === "value" && k && !d.toggle && own(m.presses, k)) Q.set(k, tm(m.presses[k])); });
        playFrom = P; halts = H; hoverFrom = F; switches = S; presses = Q; marks = B;
      } else return false;
      heard = now; fresh = true;
      return true;
    }
    // A stage leaves its lead: the clock goes on from the last origin (paused: from there), the
    // sound stops (tick), hovers end; sliders, switches and started reacts stay.
    function drop(now) { leader = null; hoverFrom = {}; if (frozen !== null) { zero = now - frozen * 1000; frozen = null; } }

    return {
      update: update,
      takes: takes,
      hold: hold,
      lead: lead,
      follow: follow,
      osc: osc, lost: lost, hands: hands, state: state,
      destroy: function () {
        if (destroyed) return;
        stopRecording();
        bye();
        destroyed = true;
        cancelAnimationFrame(raf);
        if (fx) fx.free();
        if (boxes) boxes.disconnect(); else if (global.removeEventListener) global.removeEventListener("resize", resized);
        clearTimeout(hideTimer); clearTimeout(noteTimer);
        document.removeEventListener("keydown", onKey);
        document.removeEventListener("visibilitychange", onShow);
        if (global.removeEventListener) global.removeEventListener("pagehide", bye);
        root.removeEventListener("mousemove", wake);
        root.removeEventListener("touchstart", wake);
        root.removeEventListener("pointermove", onPointerMove);
        root.removeEventListener("pointerdown", onPointerDown);
        root.removeEventListener("pointerleave", onPointerLeave);
        root.removeEventListener("pointerup", onPointerUp);
        root.removeEventListener("pointercancel", onPointerUp);
        listSet(midi.users, token);
        songWant(token, null);          // a song only this player wanted stops
        soundWant(token, false, false); // the microphone and the audio context close later if no one else wants them
        root.remove();
      }
    };
  }

  // ---- test hook (see the header)
  function soundSnapshot() {
    var out = { state: sound.state, players: sound.wanting.length, making: sound.making.length,
                running: soundRunning(), muted: sound.muted, context: sound.ctx ? sound.ctx.state : null,
                voices: sound.voices.filter(function (v) { return sound.ctx && v.end >= sound.ctx.currentTime; }).length,
                song: null, played: sound.played.slice() };
    for (var id in sound.songs) {
      var e = sound.songs[id];
      out.song = { id: e.id, src: e.src, playing: !!(e.el && !e.el.paused && sound.ctx && sound.ctx.state === "running"),
                   time: e.el ? e.el.currentTime : 0, volume: e.volume };
      if (e.failed) out.song.failed = true;
    }
    ["mic", "music"].forEach(function (from) {
      out[from] = { volume: soundValue(from, "volume"), low: soundValue(from, "low"), mid: soundValue(from, "mid"),
                    high: soundValue(from, "high"), pitch: soundValue(from, "pitch"), beats: soundBeats(from) };
    });
    return out;
  }

  function feed(from, values) {
    if (!(from in sound.fed)) return;
    if (values && values.beat) sound.fedBeats[from]++;
    sound.fed[from] = values || null;
  }

  global.AsobiPlayer = {
    mount: mount,
    _internals: { parseFrame: parseFrame, prepare: prepare, compose: compose, sameShape: sameShape,
                  valueIndex: valueIndex, onceIndex: onceIndex, makeLevel: makeLevel, makePitch: makePitch,
                  makeBeat: makeBeat, makeListener: makeListener, sound: soundSnapshot, feed: feed,
                  connect: connectSource, partSound: partSound, songOf: songOf, synth: synth, lineHit: lineHit,
                  fxBus: fxBus, bandDb: bandDb, analysis: makeAnalysis, midi: midi }
  };
})(typeof window !== "undefined" ? window : this);
