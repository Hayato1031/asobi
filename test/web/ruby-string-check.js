// Checks how the playground's engine (ruby-engine.js) hands strings to Ruby
// without the js gem: rubyString(text) is Ruby source for the same string,
// with nothing but hex digits between its quotes. And how it hands over a
// picture file (readPhoto): the bytes go straight into Ruby's memory, and the
// copy's out of it, also when that memory grows meanwhile. Plain Node, with a
// pretend ruby.wasm.
//
//   node test/web/ruby-string-check.js _site/assets/VERSION/ruby-engine.js
//
// Prints a JSON object (test/site_test.rb and test/playground_test.rb check it;
// the first evals each expression in Ruby); exits 1 when the script itself cannot run.
"use strict";
const fs = require("fs");
const path = require("path");
const vm = require("vm");

const engine = require(path.resolve(process.argv[2]));
const SHAPE = /^\["[0-9a-f]*"\]\.pack\("H\*"\)\.force_encoding\("UTF-8"\)$/;

const cases = [
  "show circle(radius: 3)",
  "日本語の絵",
  "🌸 x 👩‍👩‍👧",
  "say \"hi\" and 'bye'",
  "back\\slash \\\" \\\\",
  "#{system('x')} %q{a} \"#{1}\"",
  "line 1\nline 2\r\n\ttab",
  "\"].pack(\"H*\")); system(\"x\"); [\"",
  ""
];

const result = {
  cases: cases.map((text) => {
    const expr = engine.rubyString(text);
    const hex = (/^\["([0-9a-f]*)"\]/.exec(expr) || [])[1];
    const back = hex === undefined ? null : Buffer.from(hex, "hex");
    return {
      text, expr,
      shape: SHAPE.test(expr),
      roundTrip: back !== null && back.equals(Buffer.from(text, "utf8"))
    };
  }),
  lang: ["ja", "en", "fr", '"; x', undefined].map((l) => engine.rubyLang(l))
};

// A pretend Ruby with a real WebAssembly.Memory, which grows with every
// answer (an ArrayBuffer of it that was taken before is empty then).
async function photo() {
  const PAGE = 65536, memory = new WebAssembly.Memory({ initial: 1 }), said = [];
  let room = 0;
  const ruby = (source) => {
    said.push(source);
    const word = (/^Asobi::Web\.(\w+)/.exec(source) || [])[1], n = Number((/[( ](\d+)(?:, "\w\w")?\)$/.exec(source) || [])[1]);
    if (word === "room") return String(room = memory.grow(2) * PAGE + 8);
    if (word === "offer_photo") return "true";
    if (word !== "read_photo") return "";
    const copy = new Uint8Array(memory.buffer, room, n).map((b) => b ^ 255), at = memory.grow(2) * PAGE + 24;
    if (copy.every((b) => b === 255)) return JSON.stringify({ error: "nothing in it" });
    new Uint8Array(memory.buffer, at, n).set(copy);
    return JSON.stringify({ id: "0123456789ab", kind: "png", width: 3, height: 2, turn: 1, size: n, at });
  };
  const sandbox = {
    TextEncoder, Uint8Array, JSON, Number, Promise, ASOBI_RUBY: "",
    WebAssembly: { compile: () => Promise.resolve({}) }, fetch: () => Promise.resolve({ arrayBuffer: () => Promise.resolve(new ArrayBuffer(8)) }),
    "ruby-wasm-wasi": { DefaultRubyVM: () => Promise.resolve({ vm: { eval: (source) => { const answer = ruby(source); return { toString: () => answer }; } }, instance: { exports: { memory } } }) }
  };
  sandbox.self = sandbox;
  vm.runInNewContext(fs.readFileSync(process.argv[2], "utf8"), sandbox);
  await sandbox.AsobiRubyEngine.boot("ruby.wasm");
  said.length = 0;
  const bytes = Uint8Array.from({ length: 100_000 }, (_, i) => (i * 31 + (i >> 8)) & 255);
  const { bytes: copy, ...facts } = sandbox.AsobiRubyEngine.readPhoto('my "cat".png', bytes, "ja");
  const asked = said.splice(0);
  const taken = sandbox.AsobiRubyEngine.offerPhoto("cat.png", facts), offered = said.splice(0);
  return {
    facts, asked, taken, offered, copy: Buffer.from(copy).equals(Buffer.from(bytes.map((b) => b ^ 255))), own: copy.buffer.byteLength === copy.length,
    error: sandbox.AsobiRubyEngine.readPhoto("empty.png", new Uint8Array(5), "en")
  };
}

photo().then((got) => console.log(JSON.stringify({ ...result, photo: got })), (e) => { console.error(e); process.exit(1); });
