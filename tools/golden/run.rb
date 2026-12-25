# frozen_string_literal: true

# Runs every item of the corpus with whatever asobi the load path finds and
# writes what it makes into a folder. tools/golden/golden.rb starts this once
# with lib/ from the v0.3.0 tag and once with the current lib/.
#
#   ruby -I<lib> tools/golden/run.rb OUT_DIR [--only SUBSTRING]
#
# Per item it writes:
#   NAME.reel.json     the reel Sketch.evaluate / Sketch.run answers (every frame as SVG)
#   NAME.still.svg     what save("x.svg") writes for the picture (when it shows a picture)
#   NAME.plain.svg     the same with save's default options, when show had other options
#   NAME.at-T.svg      a motion's picture at T seconds, for a few fixed T
#   NAME.at_end.svg    a motion's at_end
# A failure is written as text, so it is compared too.
require "json"
require "fileutils"
require "tmpdir"
require "timeout"
require_relative "corpus"

ENV["ASOBI_LIVE"] = "0"
require "asobi"

# Fixed, so a sketch that scatters or makes noise without seed: draws the same
# picture in every process. Without it each run picks a new session seed.
SEED = 20_260_101
TIMES = [0, 0.37, 1.5, 7.3].freeze
TIMEOUT = 120

out_dir = ARGV[0] or abort "usage: ruby run.rb OUT_DIR [--only SUBSTRING]"
only = ARGV[1] == "--only" ? ARGV[2] : nil
FileUtils.rm_rf(out_dir)
FileUtils.mkdir_p(out_dir)

Asobi.language = :en
Asobi::Random.session_seed = SEED unless ENV["GOLDEN_NO_SEED"]
# The reels are compared as SVG reels, whatever the default renderer of the
# lib being run (0.3.0's lib has no such setting: it only makes SVG reels).
Asobi::Reel.default_renderer = :svg if Asobi::Reel.respond_to?(:default_renderer=)

def write(dir, name, text) = File.write(File.join(dir, name), text, encoding: "UTF-8")

def svg_of(art, **options) = Asobi.art(art).to_svg(**options)

def attempt
  yield
rescue StandardError, ScriptError => e
  "ERROR #{e.class}: #{e.message.lines.first.to_s.strip}\n"
end

def still_files(shown)
  files = {}
  thing = shown.thing
  if Asobi::Reel.motion?(thing)
    Golden::Times.each do |t|
      files["at-#{t}.svg"] = attempt { svg_of(thing.at(t), **svg_options(shown)) }
    end
    files["at_end.svg"] = attempt { svg_of(thing.at_end, **svg_options(shown)) } if thing.respond_to?(:at_end)
  else
    Dir.mktmpdir("golden-save") do |dir|
      path = File.join(dir, "x.svg")
      files["still.svg"] = attempt { Asobi.art(thing).save(path, **svg_options(shown)) && File.read(path, encoding: "UTF-8") }
      files["plain.svg"] = attempt { Asobi.art(thing).save(path) && File.read(path, encoding: "UTF-8") } if svg_options(shown).any?
    end
  end
  files
end

def svg_options(shown) = { on: shown.on, paper: shown.paper, grain: shown.grain }.compact.reject { |k, v| k == :on && v == :white }

module Golden
  Times = TIMES
end

scratch = Dir.mktmpdir("golden-run")
Dir.glob(File.join(Golden::ROOT, "examples", "reactions", "*.wav")).each { FileUtils.cp(_1, scratch) }
FileUtils.cp([Golden::SONG, Golden::PHOTO], scratch)
File.write(File.join(scratch, "logo.svg"), Golden::LOGO)

items = Golden.items
items = items.select { _1[:id].include?(only) } if only
items.each do |item|
  name = Golden.slug(item)
  Asobi::Random.session_seed = SEED unless ENV["GOLDEN_NO_SEED"] # GOLDEN_NO_SEED=1: see what is random
  Asobi::Sketch.forget
  reel = Dir.chdir(scratch) do
    Timeout.timeout(TIMEOUT) do
      if item[:kind] == :file
        copy = File.join(scratch, File.basename(item[:path]))
        FileUtils.cp(item[:path], copy)
        Asobi::Sketch.evaluate(copy)
      else
        Asobi::Sketch.run(item[:code], name: "sketch.rb")
      end
    end
  rescue Timeout::Error
    { "error" => "took longer than #{TIMEOUT} seconds" }
  end
  write(out_dir, "#{name}.reel.json", JSON.generate(reel))
  write(out_dir, "#{name}.id.txt", item[:id])
  next if reel["error"]

  shown = Asobi::Sketch.shown
  still_files(shown).each { |suffix, text| write(out_dir, "#{name}.#{suffix}", text) } if shown
end
Asobi::Sketch.forget
FileUtils.remove_entry(scratch)
puts "ran #{items.size} items with asobi #{Asobi::VERSION} from #{$LOADED_FEATURES.grep(%r{asobi\.rb\z}).first}"
