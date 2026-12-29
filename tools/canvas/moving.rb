# frozen_string_literal: true

# Canvas reels of the moving and reacting pictures (DESIGN.md section 16,
# ②): every motion and every picture with a reacting part in the golden
# corpus (tools/golden/corpus.rb), as the default renderer draws them, for
# test/canvas_check_test.rb and the browser painter's tests.
# tools/canvas/fixtures.rb writes the still ones.
#
#   ruby -Ilib tools/canvas/moving.rb [OUT_DIR]      (rake canvas_fixtures)
#
# Writes into OUT_DIR (default tmp/canvas):
#   moving/NAME.canvas.json          the whole reel
#   moving/NAME.preview.canvas.json  its preview, when it has frames parts
#   moving/NAME.id.txt               the corpus item
#   moving.json                      for each: seconds to run the sketch
#                                    and make its reel (once), the reel's
#                                    bytes, the frames in its table, the
#                                    frames parts made below 60 a second;
#                                    and what failed
# Prints the items that failed, and the heaviest.
require "json"
require "fileutils"
require "tmpdir"
require "timeout"
require_relative "../golden/corpus"

ENV["ASOBI_LIVE"] = "0"
require "asobi"

Encoding.default_external = Encoding::UTF_8 # the sketches, also where LANG is not set

SEED = 20_260_101 # tools/golden/run.rb's
TIMEOUT = 300
OUT = File.expand_path(ARGV[0] || File.join(Golden::ROOT, "tmp", "canvas"))
CLOCK_NODES = /\["(?:word|frames|react|later)",/

def write(dir, name, text) = File.write(File.join(dir, name), text, encoding: "UTF-8")

def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

# The reel of one corpus item, as tools/golden/run.rb runs it.
def run(item, scratch, preview: false)
  Asobi::Random.session_seed = SEED
  Asobi::Sketch.forget
  Dir.chdir(scratch) do
    Timeout.timeout(TIMEOUT) do
      if item[:kind] == :file
        copy = File.join(scratch, File.basename(item[:path]))
        FileUtils.cp(item[:path], copy)
        Asobi::Sketch.evaluate(copy, preview:)
      else
        Asobi::Sketch.run(item[:code], name: "sketch.rb", preview:)
      end
    end
  end
rescue Timeout::Error
  { "error" => "took longer than #{TIMEOUT} seconds" }
end

# The frames nodes of +reel+, wherever they are.
def frames_nodes(reel)
  found = []
  stack = [reel["scene"], reel["shared"], reel.fetch("frames", [])]
  until stack.empty?
    node = stack.pop
    node = node["items"] if node.is_a?(Hash) && node.key?("items")
    next unless node.is_a?(Array)

    found << node if node[0] == "frames" && node[1].is_a?(Integer)
    stack.concat(node)
  end
  found
end

# How many frames each frames part has: items say so, whole frames are as many.
def frame_counts(reel) = reel.fetch("frames", []).map { _1.is_a?(Hash) ? _1["n"] : _1.size }

# Seconds of a loop: a number of them, or beats of the reel's tempo.
def seconds(every, reel) = every.is_a?(Hash) ? every["beats"] * 60 / reel["tempo"]["bpm"].to_f : every

# The frames parts of +reel+ made with fewer frames than 60 a second
# gives them (a value's 61 frames are 61 at any every): [[every, frames]].
def below_60(reel)
  counts = frame_counts(reel)
  frames_nodes(reel).filter_map do |node|
    frames = counts[node[1]]
    every = seconds(node[2], reel)
    full = (every * 60).round.clamp(1, Asobi::Canvas::MAX_FRAMES)
    [every, frames] if frames < full && frames != 61
  end.uniq
end

Asobi::Reel.default_renderer = :canvas
Asobi.language = :en
dir = File.join(OUT, "moving")
FileUtils.rm_rf(dir)
FileUtils.mkdir_p(dir)

scratch = Dir.mktmpdir("canvas-moving")
Dir.glob(File.join(Golden::ROOT, "examples", "reactions", "*.wav")).each { FileUtils.cp(_1, scratch) }
summary = { "moving" => [], "still" => 0, "failed" => [] }
begin
  Golden.items.each do |item|
    first = run(item, scratch, preview: true)
    if first["error"]
      summary["failed"] << { "id" => item[:id], "error" => first["error"].lines.first.to_s.strip }
      next
    end
    unless first["pending"] || Asobi::Reel.json(first.values_at("scene", "shared")).match?(CLOCK_NODES)
      summary["still"] += 1
      next
    end

    name = Golden.slug(item)
    started = now
    reel = run(item, scratch)
    seconds = now - started
    if reel["error"]
      summary["failed"] << { "id" => item[:id], "error" => reel["error"].lines.first.to_s.strip }
      next
    end

    json = Asobi::Reel.json(reel)
    write(dir, "#{name}.canvas.json", json)
    write(dir, "#{name}.preview.canvas.json", Asobi::Reel.json(first)) if first["pending"]
    write(dir, "#{name}.id.txt", item[:id])
    summary["moving"] << { "id" => item[:id], "name" => name, "seconds" => seconds.round(3), "bytes" => json.bytesize,
                           "frames" => frame_counts(reel).sum, "below_60" => below_60(reel) }
  end
ensure
  Asobi::Sketch.forget
  FileUtils.remove_entry(scratch)
end

write(OUT, "moving.json", JSON.pretty_generate(summary))
moving = summary["moving"]
puts "moving: #{moving.size} Canvas reels written to #{dir} (#{summary["still"]} still pictures left to " \
     "tools/canvas/fixtures.rb), #{summary["failed"].size} failed"
summary["failed"].each { |f| puts "  failed: #{f["id"]}: #{f["error"]}" }
moving.max_by(5) { _1["seconds"] }.each do |m|
  puts format("  %-40s %6.2f s %9.1f KB %5d frames%s", m["id"], m["seconds"], m["bytes"] / 1000.0, m["frames"],
              m["below_60"].empty? ? "" : " (below 60 a second: #{m["below_60"].inspect})")
end
