# frozen_string_literal: true

# Holds the two ways canvas.rb writes frames parts to each other: every
# moving picture of the corpus (tools/golden/corpus.rb) as items with tracks,
# read back frame by frame by whole.rb, and with whole frames
# (Asobi::Canvas::Build.whole). Every number of every frame must be the same
# (of a part that follows a value straight: of the two frames it has).
#
#   ruby -Ilib tools/canvas/same.rb [--only SUBSTRING] [--out DIR] [SKETCH.rb ...]
#
# With sketches, those instead of the corpus. --out DIR keeps both reels of
# each (DIR/NAME.whole.json, DIR/NAME.items.json) for test/web/same-check.js.
# Prints a line for each picture that has frames parts, and what differs.
require "json"
require "fileutils"
require "tmpdir"
require_relative "../golden/corpus"
require_relative "whole"

ENV["ASOBI_LIVE"] = "0"
require "asobi"

Encoding.default_external = Encoding::UTF_8 # the sketches, also where LANG is not set

SEED = 20_260_101 # tools/golden/run.rb's
TABLES = %w[tracks colors gradients looks shapes fonts shared frames scene].freeze

def option(name) = (at = ARGV.index(name)) && ARGV.slice!(at, 2).last

only = option("--only")
out = option("--out")
FileUtils.mkdir_p(out) if out
items = ARGV.map { |path| { id: path, kind: :file, path: File.expand_path(path) } }
items = Golden.items if items.empty?
items = items.select { _1[:id].include?(only) } if only

def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

# With no limit to the length of the whole frames, or they would be fewer.
def limit(value)
  old = Asobi::Canvas::MAX_CHARS
  Asobi::Canvas.send(:remove_const, :MAX_CHARS)
  Asobi::Canvas.const_set(:MAX_CHARS, value)
  yield
ensure
  Asobi::Canvas.send(:remove_const, :MAX_CHARS)
  Asobi::Canvas.const_set(:MAX_CHARS, old)
end

def run(item, scratch, whole:)
  Asobi::Random.session_seed = SEED
  Asobi::Sketch.forget
  Asobi::Canvas::Build.whole = whole
  Dir.chdir(scratch) do
    if item[:kind] == :file
      copy = File.join(scratch, File.basename(item[:path]))
      FileUtils.cp(item[:path], copy)
      Asobi::Sketch.evaluate(copy)
    else
      Asobi::Sketch.run(item[:code], name: "sketch.rb")
    end
  end
ensure
  Asobi::Canvas::Build.whole = nil
end

# The first thing that is not the same, or nil.
def difference(whole, items)
  rest = (whole.keys | items.keys) - TABLES
  name = rest.find { whole[_1] != items[_1] }
  return "#{name}: #{whole[name].inspect[0, 200]} / #{items[name].inspect[0, 200]}" if name

  book = {}
  a = WholeReel.pictures(whole, book, ends: WholeReel.straight(items))
  b = WholeReel.pictures(WholeReel.unheld(items), book)
  return "the scene" if a["scene"] != b["scene"]
  return "#{a["frames"].size} frames parts / #{b["frames"].size}" if a["frames"].size != b["frames"].size

  a["frames"].zip(b["frames"]).each_with_index do |(x, y), part|
    next if x == y
    return "part #{part}: #{x.size} frames / #{y.size}" if x.size != y.size

    frames = x.each_index.select { x[_1] != y[_1] }
    return "part #{part}: #{frames.size} of #{x.size} frames differ, the first is #{frames.first}"
  end
  nil
end

Asobi::Reel.default_renderer = :canvas
Asobi.language = :en
scratch = Dir.mktmpdir("canvas-same")
Dir.glob(File.join(Golden::ROOT, "examples", "reactions", "*.wav")).each { FileUtils.cp(_1, scratch) }
compared = still = 0
different = []
begin
  items.each do |item|
    started = now
    new = run(item, scratch, whole: false)
    seconds = now - started
    if new["error"].nil? && !new.key?("frames")
      still += 1
      next
    end

    started = now
    old = limit(1 << 40) { run(item, scratch, whole: true) }
    before = now - started
    if new["error"] || old["error"]
      same = new["error"] == old["error"]
      different << [item[:id], "errors: #{old["error"].inspect} / #{new["error"].inspect}"] unless same
      next
    end

    compared += 1
    long = Asobi::Reel.json(new)
    whole = Asobi::Reel.json(old)
    if (found = difference(old, new))
      different << [item[:id], found]
    end
    if out
      name = item[:kind] == :file && !item.key?(:also) ? File.basename(item[:path], ".rb") : Golden.slug(item)
      File.write(File.join(out, "#{name}.items.json"), long)
      File.write(File.join(out, "#{name}.whole.json"), whole)
    end
    frames = new["frames"].sum { _1["n"] }
    puts format("%-9s %-46s %5d frames %10.1f -> %8.1f KB %6.2f -> %5.2f s", found ? "DIFFERENT" : "same", item[:id][0, 46],
                frames, whole.bytesize / 1000.0, long.bytesize / 1000.0, before, seconds)
    $stdout.flush
  end
ensure
  Asobi::Sketch.forget
  FileUtils.remove_entry(scratch)
end

puts "#{compared} pictures with frames parts compared, #{still} without any, #{different.size} different"
different.each { |id, what| puts "  #{id}: #{what}" }
exit 1 unless different.empty?
