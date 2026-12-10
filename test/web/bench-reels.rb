# frozen_string_literal: true

# Makes the reels the speed page plays (test/web/bench.mjs) and a manifest.json
# that records how long each took to build and how big it is.
#
#   ruby -Ilib test/web/bench-reels.rb [OUT_DIR] [--only a,b]
#
# Workloads: grids of 1,000 / 5,000 / 10,000 / 20,000 small circles, still and
# spinning (a 2 s loop at 30 fps), plus two real examples. A reel that would
# take more than 60 s to build or pass 200 MB is dropped from the run and the
# manifest says so ("capped").
$LOAD_PATH.unshift File.expand_path("../../lib", __dir__)
ENV["ASOBI_LIVE"] = "0"
require "asobi"
require "json"
require "fileutils"

include Asobi

ROOT = File.expand_path("../..", __dir__)
MAX_SECONDS = 60
MAX_BYTES = 200_000_000

args = ARGV.dup
only = (i = args.index("--only")) ? args.slice!(i, 2).last.split(",") : nil
out = File.expand_path(args.first || File.join(ROOT, "tmp/bench"))
FileUtils.mkdir_p(out)

def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

# n small circles on a grid, as a picture (still) or a motion (the whole grid turns).
def grid(n)
  cols = Math.sqrt(n).ceil
  gap = 3.0
  side = cols * gap + 20
  art = circle(1).repeat(n).in_grid(columns: cols, gap: gap - 2).colored(:crimson, :orange, :gold)
  [art, [side, side]]
end

WORKLOADS = {}
[1000, 5000, 10_000, 20_000].each do |n|
  label = n.to_s
  WORKLOADS["static-#{label}"] = { shapes: n, make: -> { art, paper = grid(n); Reel.of(art, paper: paper, on: "#101018") } }
  WORKLOADS["spin-#{label}"] = { shapes: n, make: -> { art, paper = grid(n); Reel.of(art.spin(every: 2), paper: paper, on: "#101018") } }
end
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

manifest = []
WORKLOADS.each do |name, w|
  next if only && !only.include?(name)
  entry = { "name" => name, "shapes" => w[:shapes] }
  started = now
  reel = w[:make].call
  entry["build_s"] = (now - started).round(2)
  json = JSON.generate(reel)
  entry["reel_bytes"] = json.bytesize
  entry["frames"] = reel["frames"].size
  entry["fps"] = reel["fps"]
  if entry["build_s"] > MAX_SECONDS || json.bytesize > MAX_BYTES
    entry["capped"] = "dropped: #{entry["build_s"]} s to build, #{json.bytesize / 1_000_000} MB (limits #{MAX_SECONDS} s, #{MAX_BYTES / 1_000_000} MB)"
  else
    File.write(File.join(out, "#{name}.json"), json)
  end
  # Count the shapes actually drawn in the first frame (examples have no fixed number).
  entry["shapes"] ||= reel["frames"][0].scan(/<(?:circle|ellipse|path|rect|polygon|polyline|line|use|text)\b/).size
  manifest << entry
  warn format("%-26s %6.1f s  %8.1f MB  %3d frames  %s", name, entry["build_s"], json.bytesize / 1e6, entry["frames"], entry["capped"] || "ok")
end
File.write(File.join(out, "manifest.json"), JSON.pretty_generate(manifest))
