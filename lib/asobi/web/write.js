// The live view's code, written over the picture and run from there (DESIGN.md, section 19):
// tinted rows under a see-through textarea.
import { SideCode } from "./side.js";
import { paletteOn } from "./code.js";

const RUN = /Mac/.test(navigator.platform) ? "⌘Enter" : "Ctrl+Enter";
const [KEYS, HELP, TAKE] = /^ja/i.test(navigator.language) ?
  [`Enter 書く   ${RUN} 反映   Esc やめる   C コード   Tab 手元   F 終わる`, "R 録画   M 消音   P 停止   F 本番", "ファイルのほうを読む"] :
  [`Enter write   ${RUN} run   Esc stop writing   C code   Tab controls   F leave`, "R record   M mute   P pause   F perform", "Read the file instead"];
// --b, a row's backing, sticks out as a shadow: padding would move the letters.
const HTML = `<style>
@property --b{syntax:"<color>";inherits:true;initial-value:#0000}
.write{display:flex;justify-content:start!important;font-kerning:none}
.write .lines{position:relative;display:grid;width:100%;grid-template-columns:fit-content(calc(round(down,100% - .5ch,1ch) + .5ch));overflow:auto;scrollbar-width:none;line-height:round(1.62em,1px);padding:3em .8ch;scroll-padding:5em;mask:linear-gradient(#0000,#000 3em calc(100% - 3em),#0000)}
.write textarea{all:unset;position:absolute;grid-area:1/1/2/2;width:100%;height:100%;overflow:hidden;color:#0000;caret-color:color-mix(in srgb,var(--accent) 60%,#0000);caret-shape:block;pointer-events:auto}
.write .line{--in:0px}
.write ::selection{background:#8ec5ff59}
.write .text{--b:rgba(11,11,15,.72);margin:0;padding:.12em 0;background:var(--b);box-shadow:.45em 0 var(--b),-.45em 0 var(--b)}
.side .write{max-width:none}
.side .write .text{--b:#0000;text-shadow:none}
:fullscreen :not(.foot *){cursor:none!important}
</style><div class="subs beside write off"><div class="lines"><div class="rows" aria-hidden="true"></div>
<textarea spellcheck="false" aria-label="Ruby"></textarea></div></div>
<div class="foot"><div class="say" role="status"></div><div class="hand" hidden><span></span><span></span><p>${HELP}</p></div></div>`;
const doc = document, full = () => doc.fullscreenElement;
const el = (tag, className, parent, textContent = "", e = doc.createElement(tag)) => (parent.append(e), Object.assign(e, { className, textContent }));
// How much of two texts or lists is the same at either end.
function same(x, y, n = Math.min(x.length, y.length), a = 0, b = 0) {
  while (a < n && x[a] === y[a]) a++;
  while (b < n - a && x.at(-1 - b) === y.at(-1 - b)) b++;
  return [a, b];
}

// toggle(): the page's C. Answers a SideCode with code(on) and key(event).
export function write(flat, toggle) {
  flat.root.insertAdjacentHTML("beforeend", HTML);
  const [root, rows, ta, foot, says, hand, tempo, keys] = flat.root.querySelectorAll(".write,.rows,textarea,.foot,.say,.hand,.hand span");
  const view = new SideCode(root), writing = () => doc.activeElement === ta;
  const look = () => (view.shown ? view.palette : paletteOn([0, 0, 0]));
  let lines = [], ran, on, back, error, told, timer, lock, seen, last, kept = {};
  let base = "", theirs, past = [], rest; // the file as known here, as found changed, before runs not seen yet; no run until

  // The key to POST /code (live.rb, own_url), the window's own, goes from the address at once.
  try { kept = localStorage; } catch { /* none */ }
  if (/^#\w{32}$/.test(location.hash)) {
    kept.asobiKey = location.hash.slice(1);
    history.replaceState(null, "", "/");
  }
  const key = kept.asobiKey || "";
  onhashchange = () => location.reload();

  const render = view.render = () => {
    const all = lines, w = Math.max(...all.map((l) => view.width(l))) + 1.5;
    root.style.setProperty("--accent", look().accent);
    root.style.fontSize = view.shown ? `clamp(2.45vmin,min(${50 / all.length}vh,${36 / w}vw),3.1vmin)` : ""; // as side.js
    rows.textContent = ""; lines = [];
    draw(all);
  };

  // Only the lines that changed get new rows.
  function draw(now) {
    const [a, b] = same(lines, now), { colors, ink } = look();
    for (let i = lines.length - b; i-- > a;) rows.children[a].remove();
    for (let i = a; i < now.length - b; i++) {
      const row = el("div", "line", rows), text = el("span", "text", row);
      for (const [t, kind] of view.tint(now[i])) el("span", "", text, t).style.color = colors[kind] || ink;
      row.append(" \n"); // (a hair's room)
      rows.insertBefore(row, rows.children[i]);
    }
    lines = now;
  }
  const typed = ta.oninput = () => draw(ta.value.split("\n"));

  // +text+ instead, as if typed: Undo takes it back.
  function put(text, fresh) {
    const was = ta.value, [a, z] = same(was, text), b = was.length - z, had = doc.activeElement;
    const [s, e] = [ta.selectionStart, ta.selectionEnd].map((p) => (p < b ? p : p + text.length - was.length));
    if (!fresh && key) ta.focus({ preventScroll: true });
    ta.setSelectionRange(a, b);
    if (writing()) doc.execCommand("insertText", false, text.slice(a, text.length - z));
    if (ta.value !== text) { ta.value = text; typed(); }
    ta.setSelectionRange(s, e);
    had === ta || (ta.blur(), had.focus());
  }

  // live.rb writes the file and runs it, or says why not.
  async function run(before) {
    await before;
    if (Date.now() < rest) return;
    const code = ta.value, was = theirs ?? base;
    let news = {};
    if (theirs != null) { put(theirs); put(code); } // (for Undo)
    try {
      const r = await fetch("/code", { method: "POST", body: new Blob([JSON.stringify({ key, was, code })], { type: "application/json" }) });
      if (r.ok) { past.push(was); base = code; }
      else { news = await r.json(); rest = Date.now() + 1500; }
    } catch { /* the page says it */ }
    theirs = news.code;
    tell(news.error, theirs == null && 9000);
  }

  function tell(text, ms) {
    clearTimeout(timer);
    if (ms) timer = setTimeout(tell, ms);
    told = text;
    sync();
  }
  function sync() {
    const l = ((on || full()) && error || "").split("\n").filter((s) => s.trim());
    const text = told || l.slice(0, 1).concat(l.find((s) => /\^ \w/.test(s)) || l.slice(1, 2)).join("\n"); // (^: a syntax error's)
    flat.player?.hands(full() ? false : undefined);
    Object.assign(says, { hidden: !text, textContent: text, className: told ? "say" : on ? "say bad" : "say mark" });
    if (theirs != null) el("button", "", says, TAKE).onclick = () => {
      [base, theirs] = [theirs];
      tell();
      ta.focus();
      put(base);
    };
    root.style.bottom = foot.offsetHeight + "px";
  }

  function controls() { // the player's sliders move there
    hand.hidden = !hand.hidden;
    (hand.hidden ? doc.querySelector(".asobi-corner") : tempo).append(doc.querySelector(".asobi-knobs"));
    if (hand.hidden) doc.activeElement.blur(); else { beat(); pick(1); }
    sync();
  }
  function pick(by) {
    const all = [...hand.querySelectorAll("input")];
    all.at((all.indexOf(doc.activeElement) + by) % all.length)?.focus();
  }
  function beat() { // the tempo and its lamp, the picture's keys
    const s = flat.player.state?.(), now = s && [s.bpm, s.from, s.keys] + "";
    if (hand.hidden) return;
    requestAnimationFrame(beat);
    if (now !== seen) {
      seen = now;
      keys.textContent = "";
      if (s.bpm) { el("b", "", keys, Math.round(s.bpm)); el("i", "", keys, " ● "); keys.append((s.from || "") + "   "); }
      for (const [k, on] of s.keys) el("kbd", on ? "on" : "", keys, k);
    }
    if (s?.bpm) keys.children[1].style.opacity = 1 - s.beat % 1;
  }

  const awake = () => {
    lock?.then((l) => l?.release());
    lock = full() && navigator.wakeLock?.request("screen").catch(() => {});
  };
  doc.onvisibilitychange = awake;
  onbeforeunload = (e) => { if (ta.value !== base) e.preventDefault(); }; // (what is written here only)
  doc.onfullscreenchange = () => {
    navigator.keyboard?.lock?.(["Escape"]).catch(() => {});
    tell(full() && KEYS, 4000);
    awake();
  };
  ta.onfocus = () => {
    if (key && flat.reel?.controls !== false) return;
    key ? tell("controls: false", 4000) : run();
    ta.blur();
  };

  return Object.assign(view, {
    lines,
    code(show) { on = show; root.classList.toggle("off", root.inert = !on); render(); sync(); },
    setError(e) { error = e; sync(); },

    // A reel's code: the file. What is being written here stays.
    setCode(raw, fresh) {
      const code = raw.replace(/\r\n?/g, "\n"), mine = ta.value !== base;
      if (code !== base && past.includes(code)) return;
      past = [];
      theirs &&= code;
      if (!mine || code === ta.value) base = code;
      if (!mine) put(code, fresh);
      if (code !== ta.value) return;
      const [a, b] = same(ran || lines, lines);
      ran = lines;
      for (const r of [...rows.children].slice(a, lines.length - b)) {
        writing() || r.scrollIntoView({ block: "nearest" });
        r.firstChild.animate({ "--b": look().accent + "5c", offset: 0 }, matchMedia("(prefers-reduced-motion)").matches ? 0 : 1200);
      }
    },

    // Is this key for here?
    key(e) {
      const k = e.key.toLowerCase(), mod = e.metaKey || e.ctrlKey, shift = e.shiftKey, w = writing();
      if (e.keyCode === 229) return w; // the Enter of a Japanese word
      if (e.ctrlKey && shift && k === "h") {
        if (on) back = w;
        toggle();
        if (on && back) ta.focus();
      } else if (mod && !shift && !e.altKey && (k === "enter" || k === "s")) { if (!e.repeat) last = run(last); }
      else if (w) {
        if (k === "escape") ta.blur();
        else if (k === "tab" && !mod) { // the lines in, or back
          const v = ta.value, s = ta.selectionStart, a = v.slice(0, s).lastIndexOf("\n") + 1, z = (v + "\n").indexOf("\n", Math.max(s, ta.selectionEnd - 1));
          put(v.slice(0, a) + v.slice(a, z).replace(shift ? /^(\t| {1,2})/gm : /^/gm, shift ? "" : "  ") + v.slice(z));
        } else return true;
      } else if (mod || e.altKey || flat.player?.takes(e.key)) return false;
      else if (k === "enter" && !e.target.matches("button:focus-visible")) { if (!on) toggle(); ta.focus(); }
      else if (k === "tab" && !shift) { if (!e.repeat) controls(); }
      else if (!hand.hidden && /^arrow[ud]/.test(k)) pick(k === "arrowup" ? -1 : 1);
      else return false;
      e.preventDefault();
      return true;
    },
  });
}
