# frozen_string_literal: true

# The SVG side of the moving pictures' pixel check (DESIGN.md section 16,
# "② の確かめの細部": 動く絵の画素と速さ). For each Canvas reel of
# tmp/canvas/moving (rake canvas_fixtures, tools/canvas/moving.rb), the
# sketch runs again as it ran there, and Ruby's own picture is written as
# SVG in the reel's view: at(t) at rest (each reacting part's first frame)
# at t = 0, every / 3 and 7.77 seconds, and again with every value reaction
# at 0.5 (Reaction#picture_at) where there is one. A form the SVG reel
# cannot draw (D13) is skipped and listed. test/web/pixels-corpus.mjs
# --moving paints the Canvas reels at the same t and compares. --times
# draws other times instead (466 / 60.0 = 7.7667 is the frame a table of 60
# frames a second shows at 7.77, to tell its sampling from the painter), and
# --only fewer reels; run it again without them for the whole check (the
# comparison runs it by itself only when the reels are newer).
#
#   ruby -Ilib test/web/pixels-moving.rb [DIR] [--only TEXT] [--times T,T...]     (DIR: tmp/canvas)
#
# Writes DIR/moving-svg/NAME~CASE.svg (and NAME~CASE.nograin.svg for a
# picture with grain) and DIR/moving-svg/manifest.json: for each reel its
# corpus id, every, cases ({ key, t, value, svg, nograin }), and why it was
# skipped or failed.
require "json"
require "fileutils"
require "tmpdir"
require "timeout"
require_relative "../../tools/golden/corpus"

ENV["ASOBI_LIVE"] = "0"
require "asobi"

Encoding.default_external = Encoding::UTF_8 # the sketches, also where LANG is not set

SEED = 20_260_101 # tools/golden/run.rb's, as tools/canvas/moving.rb runs them
TIMEOUT = 300
VALUE = 0.5
args = ARGV.dup
only = (i = args.index("--only")) ? args.slice!(i, 2).last : nil
TIMES = (i = args.index("--times")) ? args.slice!(i, 2).last.split(",").map { Float(_1) } : nil
DIR = File.expand_path(args[0] || File.join(Golden::ROOT, "tmp", "canvas"))
MOVING = File.join(DIR, "moving")
OUT = File.join(DIR, "moving-svg")

def write(name, text) = File.write(File.join(OUT, name), text, encoding: "UTF-8")

# Runs +item+ as tools/canvas/moving.rb runs it (its preview: the shown thing is the same).
def run(item, scratch)
  Asobi::Random.session_seed = SEED
  Asobi::Sketch.forget
  Dir.chdir(scratch) do
    Timeout.timeout(TIMEOUT) do
      if item[:kind] == :file
        copy = File.join(scratch, File.basename(item[:path]))
        FileUtils.cp(item[:path], copy)
        Asobi::Sketch.evaluate(copy, preview: true)
      else
        Asobi::Sketch.run(item[:code], name: "sketch.rb", preview: true)
      end
    end
  end
end

# The fragment of +thing+ at +t+ with each reacting part's frame put in
# where the SVG reel leaves its marker: the first, or for a value the frame
# at +value+. +parts+ (one Parts collection for the whole reel) keeps the
# part ids the same from one case to the next.
def fragment(thing, t, value, parts)
  Asobi::Parts.during(parts) do
    body = Asobi::SVG.fragment(Asobi.art(Asobi::Reel.motion?(thing) ? thing.at(t) : thing))
    filled = {}
    while body.include?("<!--asobi:p")
      body = body.gsub(/<!--asobi:(p\d+)-->/) do
        id = Regexp.last_match(1)
        filled[id] ||= begin
          reaction = parts.list[id.delete_prefix("p").to_i - 1]
          seconds = value && reaction.turn == "value" ? (reaction.motion.peak || reaction.motion.every) * value : 0
          Asobi::SVG.fragment(reaction.picture_at(seconds))
        end
      end
    end
    body
  end
end

def document(view, on, body, grain) = Asobi::SVG.open_tag(view) + Asobi::SVG.background(view, on) + body +
                                      (grain ? Asobi::SVG.grain(view, grain) : "") + "</svg>\n"

# The teaching error the SVG reel gives for a form it cannot draw (D13), or nil.
def d13
  yield
  nil
rescue ArgumentError => e
  e.message.lines.first.strip
end

# The SVG of every case of one reel, and its manifest entry.
def cases(name, reel, shown)
  thing = shown.thing
  motion = Asobi::Reel.motion?(thing)
  every = motion ? thing.every.to_f : nil
  why = motion && d13 { Asobi::Reel.svg_draws!(thing) }
  return { "skipped" => why } if why

  view = reel["view"]
  grain = Asobi::SVG.grain_strength(shown.grain)
  parts = Asobi::Parts::Collection.new
  times = TIMES || [0.0, every&.positive? ? every / 3 : nil, 7.77].compact.uniq
  out = []
  Asobi::Memo.during do
    [nil, VALUE].each do |value|
      next if value && parts.list.none? { _1.turn == "value" } # no value reaction for Ruby to set

      times.each do |t|
        body = fragment(thing, t, value, parts)
        key = "t#{t.round(3)}#{"-v#{value}" if value}"
        write("#{name}~#{key}.svg", document(view, shown.on, body, grain))
        write("#{name}~#{key}.nograin.svg", document(view, shown.on, body, nil)) if grain
        out << { "key" => key, "t" => t, "value" => value, "svg" => "#{name}~#{key}.svg",
                 "nograin" => grain && "#{name}~#{key}.nograin.svg" }
      end
    end
  end
  why = parts.list.lazy.filter_map { |reaction| d13 { Asobi::Reel.svg_reacts!(reaction) } }.first
  if why
    Dir.glob(File.join(OUT, "#{name}~*")).each { File.delete(_1) }
    return { "skipped" => why }
  end
  { "every" => every, "grain" => grain, "cases" => out }
end

Asobi::Reel.send(:remove_const, :CANVAS_MOVES_BY_DEFAULT)
Asobi::Reel.const_set(:CANVAS_MOVES_BY_DEFAULT, true)
Asobi::Reel.default_renderer = :canvas
Asobi.language = :en
abort "#{MOVING} is missing: run rake canvas_fixtures first" unless File.directory?(MOVING)
FileUtils.rm_rf(OUT)
FileUtils.mkdir_p(OUT)

scratch = Dir.mktmpdir("pixels-moving")
Dir.glob(File.join(Golden::ROOT, "examples", "reactions", "*.wav")).each { FileUtils.cp(_1, scratch) }
manifest = []
started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
begin
  Golden.items.each do |item|
    name = Golden.slug(item)
    file = File.join(MOVING, "#{name}.canvas.json")
    next unless File.exist?(file) && (only.nil? || item[:id].include?(only))

    entry = { "name" => name, "id" => item[:id] }
    begin
      first = run(item, scratch)
      raise first["error"].lines.first.to_s.strip if Asobi::Sketch.shown.nil?

      entry.merge!(cases(name, JSON.parse(File.read(file)), Asobi::Sketch.shown))
    rescue StandardError, Timeout::Error => e
      entry["failed"] = "#{e.class}: #{e.message.lines.first.to_s.strip}"
      Dir.glob(File.join(OUT, "#{name}~*")).each { File.delete(_1) }
    end
    manifest << entry
  end
ensure
  Asobi::Sketch.forget
  FileUtils.remove_entry(scratch)
end

write("manifest.json", JSON.pretty_generate(manifest))
seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
cases = manifest.sum { _1.fetch("cases", []).size }
puts format("moving SVG: %d reels, %d cases in %s (%.0f s); %d skipped (D13), %d failed", manifest.size, cases,
            OUT, seconds, manifest.count { _1["skipped"] }, manifest.count { _1["failed"] })
manifest.each { |m| puts "  #{m["skipped"] ? "skipped" : "FAILED"}: #{m["id"]}: #{m["skipped"] || m["failed"]}" if m["skipped"] || m["failed"] }
