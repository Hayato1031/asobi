# frozen_string_literal: true

# Build time and size of every sketch in examples/, to compare against later.
#
#   ruby -Ilib tools/golden/baseline.rb [--runs 3]
#   rake baseline
#
# Writes docs/v0.4.0/baseline.md (a table to read) and tmp/golden/baseline.json.
#
# Build time is wall clock (Process.clock_gettime, monotonic) of one
# Asobi::Sketch.evaluate call: running the sketch and drawing every frame of
# its reel (the same work as docs/readme/tools/reel.rb, without writing the
# JSON). One Ruby process does all sketches in turn after a warm-up, each one
# 3 times; the median is reported. The random seed is fixed, so every run
# draws the same picture.
require "json"
require "fileutils"
require "tmpdir"
require "optparse"
require "etc"
require "time"
require_relative "corpus"

ENV["ASOBI_LIVE"] = "0"
require "asobi"
# The table of stage 0 is of SVG reels (frames and their sizes): it stays so,
# whatever the default renderer (stage 2 compares the new reels with it).
Asobi::Reel.default_renderer = :svg

RUNS = (ARGV.include?("--runs") ? ARGV[ARGV.index("--runs") + 1].to_i : 3)
SEED = 20_260_101
ROOT = Golden::ROOT

def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

def median(list) = list.sort[list.size / 2]

def machine
  model = `sysctl -n machdep.cpu.brand_string 2>/dev/null`.strip
  model = File.read("/proc/cpuinfo")[/model name\s*:\s*(.+)/, 1].to_s if model.empty? && File.exist?("/proc/cpuinfo")
  "#{model.empty? ? "unknown CPU" : model}, #{Etc.nprocessors} cores, #{RbConfig::CONFIG["host_os"]}"
end

Asobi.language = :en
scratch = Dir.mktmpdir("golden-baseline")
Dir.glob(File.join(ROOT, "examples", "reactions", "*.wav")).each { FileUtils.cp(_1, scratch) }

measure = lambda do |path|
  copy = File.join(scratch, File.basename(path))
  FileUtils.cp(path, copy)
  times = []
  reel = nil
  RUNS.times do
    Asobi::Random.session_seed = SEED
    t = now
    reel = Dir.chdir(scratch) { Asobi::Sketch.evaluate(copy) }
    times << now - t
  end
  abort "#{path}: #{reel["error"]}" if reel["error"]
  frames = reel["frames"]
  sizes = frames.map(&:bytesize)
  parts = reel["parts"] || {}
  every = frames.size > 1 ? frames.size / reel["fps"].to_f : nil
  notes = []
  notes << "capped at #{Asobi::Reel::MAX_FRAMES} frames" if frames.size >= Asobi::Reel::MAX_FRAMES
  notes << "long loop (#{every.round(1)} s)" if every && every > 10
  notes << "reacts (#{parts.size} parts, #{parts.values.sum { _1["frames"].size }} part frames)" unless parts.empty?
  notes << "plays a song" if reel["song"]
  { "sketch" => path.delete_prefix("#{ROOT}/examples/"), "group" => File.dirname(path.delete_prefix("#{ROOT}/examples/")),
    "build_seconds" => median(times).round(4), "build_runs" => times.map { _1.round(4) },
    "frames" => frames.size, "fps" => reel["fps"], "loop_seconds" => every&.round(3),
    "reel_bytes" => JSON.generate(reel).bytesize, "frame_bytes_mean" => (sizes.sum / sizes.size.to_f).round,
    "frame_bytes_max" => sizes.max, "notes" => notes }
end

paths = Golden::FILE_GLOBS.values.flat_map { Dir.glob(File.join(ROOT, _1)).sort }
Asobi::Sketch.evaluate(paths.find { _1.end_with?("examples/flower.rb") }) # warm-up, not counted
rows = paths.map { measure.(_1) }
FileUtils.remove_entry(scratch)

meta = { "date" => Time.now.strftime("%Y-%m-%d %H:%M"), "ruby" => RUBY_DESCRIPTION, "asobi" => Asobi::VERSION,
         "git" => `git -C #{ROOT} rev-parse --short HEAD`.strip, "machine" => machine, "runs_per_sketch" => RUNS }
FileUtils.mkdir_p(File.join(ROOT, "tmp", "golden"))
File.write(File.join(ROOT, "tmp", "golden", "baseline.json"), JSON.pretty_generate("meta" => meta, "sketches" => rows))

kb = ->(n) { format("%.1f", n / 1000.0) }
table = lambda do |list|
  head = "| スケッチ | ビルド(秒) | コマ数 | fps | ループ(秒) | リール(KB) | 1コマ平均(KB) | 1コマ最大(KB) | メモ |\n" \
         "|---|---:|---:|---:|---:|---:|---:|---:|---|\n"
  head + list.map do |r|
    "| #{r["sketch"]} | #{format("%.2f", r["build_seconds"])} | #{r["frames"]} | #{r["fps"]} | #{r["loop_seconds"] || "-"} | " \
      "#{kb.(r["reel_bytes"])} | #{kb.(r["frame_bytes_mean"])} | #{kb.(r["frame_bytes_max"])} | #{r["notes"].join("; ")} |"
  end.join("\n") + "\n"
end
top = lambda do |key, n = 5|
  rows.sort_by { -_1[key] }.first(n).map { "#{_1["sketch"]} (#{key == "build_seconds" ? "#{format("%.2f", _1[key])} s" : "#{kb.(_1[key])} KB"})" }.join(", ")
end

md = +"# 0.4.0 ものさし: 今のスケッチのビルド時間とサイズ\n\n"
md << "- 日付: #{meta["date"]}\n- マシン: #{meta["machine"]}\n- Ruby: #{meta["ruby"]}\n- asobi: #{meta["asobi"]} (git #{meta["git"]})\n"
md << "- 測り方: 1つの Ruby プロセスで、ウォームアップのあと、各スケッチで `Asobi::Sketch.evaluate`（スケッチを動かして全コマを描く）を#{RUNS}回、" \
      "壁時計(単調時計)で測った中央値。乱数の種は固定。リールのバイト数は `JSON.generate(reel)`。\n"
md << "- 機械が読める版: tmp/golden/baseline.json\n\n"
md << "## 重いもの\n\n- ビルドが長い: #{top.("build_seconds")}\n- リールが大きい: #{top.("reel_bytes")}\n" \
      "- 1コマが大きい(最大): #{top.("frame_bytes_max")}\n\n"
rows.group_by { _1["group"] }.each do |group, list|
  md << "## #{group == "." ? "examples/" : "examples/#{group}/"} (#{list.size}本)\n\n#{table.(list)}\n"
end
FileUtils.mkdir_p(File.join(ROOT, "docs", "v0.4.0"))
File.write(File.join(ROOT, "docs", "v0.4.0", "baseline.md"), md)
puts md.lines.first(12).join
puts "wrote docs/v0.4.0/baseline.md and tmp/golden/baseline.json (#{rows.size} sketches)"
