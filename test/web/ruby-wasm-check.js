// Checks how the playground's engine (ruby-engine.js) takes ruby.wasm in: the
// bytes of RUBY_WASM["patch"] (site/build.rb) are changed on the way to the
// compiler, wherever the pieces of the download begin and end, and nothing
// else is. Plain Node, with a pretend file of 1,000 bytes that has the same
// place in it, a pretend download, and a pretend compiler that keeps what it
// gets.
//
//   node test/web/ruby-wasm-check.js _site/assets/VERSION/ruby-engine.js '{"at":…,"was":"…","now":"…"}'
//
// Prints a JSON object (test/playground_test.rb checks it); exits 1 when the
// script itself cannot run.
"use strict";
const fs = require("fs");
const vm = require("vm");

const source = fs.readFileSync(process.argv[2], "utf8"), real = JSON.parse(process.argv[3]);
const bytes = (hex) => hex.split(" ").map((b) => parseInt(b, 16));
const AT = 400, patch = { ...real, at: AT }, was = bytes(patch.was), END = AT + was.length;

// The same shape stands a second time in the real file, 144 bytes before.
const FILE = Uint8Array.from({ length: 1000 }, (_, i) => (i * 167 + (i >> 3)) & 255);
FILE.set(was, AT - 144);
FILE.set(was, AT);
function changed(file) {
  const out = file.slice();
  if (file.length >= END) out.set(bytes(patch.now), AT);
  return out;
}

// The file in the pieces between these places.
function pieces(file, cuts) {
  return [0, ...cuts].map((from, i) => file.slice(from, i < cuts.length ? cuts[i] : file.length));
}
const EACH = (file) => Array.from({ length: file.length - 1 }, (_, i) => i + 1); // one byte at a time

// Boots the engine with the file in these pieces: what was compiled ("same",
// "changed" or "other"), how, what progress was told, what the console said.
async function take({ file = FILE, cuts = [], with: how = {}, patched = true, counted = true }) {
  const said = [], told = [], got = {};
  const answer = () => {
    const left = pieces(file, cuts);
    const body = new ReadableStream({ pull(c) { left.length ? c.enqueue(left.shift()) : c.close(); } });
    return new Response(body, { status: how.status || 200, headers: { "Content-Type": "application/wasm" } });
  };
  const sandbox = {
    TextEncoder, Uint8Array, Promise, Response, TransformStream, ASOBI_RUBY: "",
    console: { warn: (...words) => said.push(words.join(" ")) },
    fetch: async () => answer(),
    WebAssembly: {
      compileStreaming: async (response) => {
        const r = await response;
        if (how.refuses) throw new TypeError("not like this");
        if (!r.ok) throw new TypeError("HTTP status code is not ok");
        return { way: "stream", type: r.headers.get("Content-Type"), bytes: new Uint8Array(await r.arrayBuffer()) };
      },
      compile: async (buffer) => ({ way: "one piece", bytes: new Uint8Array(buffer) })
    },
    "ruby-wasm-wasi": { DefaultRubyVM: async (module) => { Object.assign(got, module); return { vm: { eval: () => ({}) }, instance: { exports: {} } }; } }
  };
  (how.without || []).forEach((name) => { delete sandbox[name]; delete sandbox.WebAssembly[name]; });
  sandbox.self = sandbox;
  vm.runInNewContext(source, sandbox);
  await sandbox.AsobiRubyEngine.boot("ruby.wasm", patched ? patch : undefined, counted ? (n) => told.push(n) : undefined);
  const is = (other) => Buffer.from(got.bytes).equals(Buffer.from(other));
  return { is: is(file) ? "same" : is(changed(file)) ? "changed" : "other", way: got.way, type: got.type, told, said };
}

(async () => {
  const result = {}, brief = ({ is, way, said }) => [is, way, said.length];

  // 1. Changed, wherever the pieces begin and end; and progress is told of
  //    every piece as it comes.
  const ways = [[], EACH(FILE), [AT], [END], [AT, END], [AT + 2], [AT + 3], [AT + 4], [AT + 2, AT + 4], [AT - 1, END + 1]];
  for (let a = AT - 3; a <= END + 3; a++) for (let b = a; b <= END + 3; b++) ways.push([a, b]); // (a = b: an empty piece)
  let seed = 1;
  const some = () => (seed = (seed * 48271) % 2147483647) / 2147483647;
  for (let i = 0; i < 200; i++) ways.push([...new Set(Array.from({ length: 1 + Math.floor(some() * 40) }, () => 1 + Math.floor(some() * 998)))].sort((a, b) => a - b));
  const wrong = [];
  for (const cuts of ways) {
    const got = await take({ cuts }), counts = [...cuts, FILE.length];
    if (got.is !== "changed" || got.way !== "stream" || got.type !== "application/wasm" || got.said.length || String(got.told) !== String(counts)) wrong.push({ cuts, ...got });
  }
  result.pieces = { tried: ways.length, wrong: wrong.slice(0, 5) };

  // 2. Another file at the place, or one that ends too soon: not touched, and one word about it.
  result.unknown = { tried: 0, wrong: [] };
  const odd = was.map((b, i) => { const file = FILE.slice(); file[AT + i] = b ^ 1; return file; });
  odd.push(FILE.slice(0, 100), FILE.slice(0, AT), FILE.slice(0, AT + 7), FILE.slice(0, END - 1));
  for (const file of odd) for (const cuts of [[], EACH(file), [50, AT + 5].filter((n) => n < file.length)]) for (const how of [{}, { without: ["compileStreaming"] }]) {
    const got = await take({ file, cuts, with: how });
    result.unknown.tried++;
    result.unknown.says = got.said[0];
    if (got.is !== "same" || got.said.length !== 1) result.unknown.wrong.push({ size: file.length, cuts: cuts.length, ...got, told: undefined });
  }

  // 3. A browser that cannot do it on the way does it in one piece.
  const ONES = EACH(FILE);
  result.ways = {
    "no compileStreaming": brief(await take({ cuts: ONES, with: { without: ["compileStreaming"] } })),
    "compileStreaming fails": brief(await take({ cuts: ONES, with: { refuses: true } })),
    "no TransformStream": brief(await take({ cuts: ONES, with: { without: ["TransformStream"] } })),
    "nobody counts": brief(await take({ cuts: ONES, counted: false })),
    "the file ends with the place": brief(await take({ file: FILE.slice(0, END), cuts: [AT + 1] }))
  };

  // 4. Without a patch the file is as it was, and still counted.
  const plain = await take({ cuts: [300, 700], patched: false });
  result.plain = [...brief(plain), plain.told, brief(await take({ patched: false, counted: false, with: { without: ["TransformStream"] } }))];

  console.log(JSON.stringify(result));
})().catch((e) => { console.error(e); process.exit(1); });
