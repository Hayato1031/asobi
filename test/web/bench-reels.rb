# frozen_string_literal: true

# Makes the reels the speed page plays (test/web/bench.mjs) and a manifest.json
# that records how long each took to build and how big it is.
#
#   ruby -Ilib test/web/bench-reels.rb [OUT_DIR] [--only a,b]
#
# Workloads: grids of 1,000 / 5,000 / 10,000 / 20,000 small circles, still and
# spinning (a 2 s loop at 30 fps), plus two real examples, all SVG reels as in
# stage 0; and the same still grids as Canvas reels (canvas-N), plus 10,000
# circles each with a line, both see-through (canvas-10000-lines); and moving
# Canvas reels (stage 2): the spinning grids (canvas-spin-N, one word over
# them all) and the two examples with the LED wall (canvas-example-NAME,
# frames parts). A reel that would take more than 60 s to build or pass
# 200 MB is dropped from the run and the manifest says so ("capped").
$LOAD_PATH.unshift File.expand_path("../../lib", __dir__)
ENV["ASOBI_LIVE"] = "0"
require "asobi"
require "json"
require "fileutils"

include Asobi
# Stage 0's workloads stay SVG reels, whatever the default; canvas-* say so.
Reel.default_renderer = :svg

ROOT = File.expand_path("../..", __dir__)
MAX_SECONDS = 60
MAX_BYTES = 200_000_000

args = ARGV.dup
only = (i = args.index("--only")) ? args.slice!(i, 2).last.split(",") : nil
out = File.expand_path(args.first || File.join(ROOT, "tmp/bench"))
FileUtils.mkdir_p(out)

def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

# n small circles on a grid, as a picture (still) or a motion (the whole grid
# turns). lines: each with a white line, fill and line see-through.
def grid(n, lines: false)
  cols = Math.sqrt(n).ceil
  gap = 3.0
  side = cols * gap + 20
  art = circle(1).repeat(n).in_grid(columns: cols, gap: gap - 2)
  art = lines ? art.colored("#dc143c99", "#ffa50099", "#ffd70099").stroke("#ffffffaa", width: 0.3) : art.colored(:crimson, :orange, :gold)
  [art, [side, side]]
end

WORKLOADS = {}
[1000, 5000, 10_000, 20_000].each do |n|
  label = n.to_s
  WORKLOADS["static-#{label}"] = { shapes: n, make: -> { art, paper = grid(n); Reel.of(art, paper: paper, on: "#101018") } }
  WORKLOADS["spin-#{label}"] = { shapes: n, make: -> { art, paper = grid(n); Reel.of(art.spin(every: 2), paper: paper, on: "#101018") } }
end
[1000, 5000, 10_000, 20_000].each do |n|
  WORKLOADS["canvas-#{n}"] = { shapes: n, make: -> { art, paper = grid(n); Reel.of(art, paper: paper, on: "#101018", renderer: :canvas) } }
end
WORKLOADS["canvas-10000-lines"] = {
  shapes: 10_000, make: -> { art, paper = grid(10_000, lines: true); Reel.of(art, paper: paper, on: "#101018", renderer: :canvas) }
}
%w[showcase/hanabi kaleidoscope_lace].each do |name|
  key = File.basename(name)
  WORKLOADS["example-#{key}"] = {
    shapes: nil,
    make: -> {
      reel = Sketch.evaluate(File.join(ROOT, "examples", "#{name}.rb"))
      raise reel["error"] if reel["error"]
      reel["code"] = nil
      reel
    }
  }
end
[1000, 5000, 10_000, 20_000].each do |n|
  WORKLOADS["canvas-spin-#{n}"] = {
    shapes: n, make: -> { art, paper = grid(n); Reel.of(art.spin(every: 2), paper: paper, on: "#101018", renderer: :canvas) }
  }
end
%w[showcase/hanabi kaleidoscope_lace showcase/led_wall].each do |name|
  WORKLOADS["canvas-example-#{File.basename(name)}"] = {
    shapes: nil,
    make: -> {
      # the sketch once, for the picture and its options; its reel as a Canvas reel
      preview = Sketch.evaluate(File.join(ROOT, "examples", "#{name}.rb"), preview: true)
      raise preview["error"] if preview["error"]
      shown = Sketch.shown
      Reel.of(shown.thing, **{ on: shown.on, paper: shown.paper }.compact, renderer: :canvas)
    }
  }
end

# The shapes a Canvas reel draws in its first frame, about: its draws in the
# scene, the shared parts and the first frame of each frames part (of one
# with items, those that are there from the start).
def canvas_shapes(reel)
  first = reel.fetch("frames", []).map { |part| part.is_a?(Hash) ? part["items"].select { |from,| from.zero? } : part.first }
  [reel["scene"], reel["shared"], *first].sum { Reel.json(_1).scan('["draw",').size }
end

def canvas_frames(reel) = reel["frames"]&.sum { _1.is_a?(Hash) ? _1["n"] : _1.size }

manifest = []
WORKLOADS.each do |name, w|
  next if only && !only.include?(name)
  entry = { "name" => name, "shapes" => w[:shapes] }
  started = now
  reel = w[:make].call
  entry["build_s"] = (now - started).round(2)
  json = Reel.json(reel)
  entry["reel_bytes"] = json.bytesize
  entry["canvas"] = true if reel["asobi"] == "canvas"
  entry["frames"] = entry["canvas"] ? canvas_frames(reel) : reel["frames"]&.size # Canvas: its frames table
  entry["fps"] = reel["fps"] unless entry["canvas"]
  if entry["build_s"] > MAX_SECONDS || json.bytesize > MAX_BYTES
    entry["capped"] = "dropped: #{entry["build_s"]} s to build, #{json.bytesize / 1_000_000} MB (limits #{MAX_SECONDS} s, #{MAX_BYTES / 1_000_000} MB)"
  else
    File.write(File.join(out, "#{name}.json"), json)
  end
  # Count the shapes actually drawn in the first frame (examples have no fixed number).
  entry["shapes"] ||= entry["canvas"] ? canvas_shapes(reel) : reel["frames"][0].scan(/<(?:circle|ellipse|path|rect|polygon|polyline|line|use|text)\b/).size
  manifest << entry
  warn format("%-26s %6.1f s  %8.1f MB  %10s  %s", name, entry["build_s"], json.bytesize / 1e6,
              entry["canvas"] ? "Canvas" : "#{entry["frames"]} frames", entry["capped"] || "ok")
end
File.write(File.join(out, "manifest.json"), JSON.pretty_generate(manifest))
