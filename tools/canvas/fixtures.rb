# frozen_string_literal: true

# Pictures for checking the Canvas renderer against SVG (DESIGN.md section
# 16, "確かめ方"): for each still picture, its Canvas reel and the SVG that
# save("x.svg") writes for it, side by side, for test/web/pixels.mjs and
# the browser painter's own tests.
#
#   ruby -Ilib tools/canvas/fixtures.rb [OUT_DIR]      (rake canvas_fixtures)
#
# Writes into OUT_DIR (default tmp/canvas):
#   corpus/NAME.canvas.json   every still item of the golden corpus
#   corpus/NAME.svg           (tools/golden/corpus.rb), run with the same
#   corpus/NAME.id.txt        seed and show options as tools/golden/run.rb
#   kinds/NAME.canvas.json    small pictures with every kind of node, look
#   kinds/NAME.svg            and effect, one or a few of each (KINDS below)
#   kinds/NAME.rb             the sketch of each (and the photos of some)
#   */NAME.nograin.svg        the SVG without its grain, for a picture with grain
#   summary.json              what was written, skipped and failed
# Motions and pictures with a reacting part are Canvas reels too, but they
# are only counted here: tools/canvas/moving.rb writes them. Prints the
# items that failed.
require "json"
require "fileutils"
require "tmpdir"
require "timeout"
require_relative "../golden/corpus"
require_relative "../../test/photo_files"

ENV["ASOBI_LIVE"] = "0"
require "asobi"

SEED = 20_260_101 # tools/golden/run.rb's
TIMEOUT = 120
CLOCK_NODES = /\["(?:word|frames|react|later)",/ # what the page clock turns (tools/canvas/moving.rb's)
OUT = File.expand_path(ARGV[0] || File.join(Golden::ROOT, "tmp", "canvas"))

# Every kind of node, look and effect the Canvas reel has, in small sketches.
KINDS = {
  "shapes" => <<~RUBY,
    show [circle(8), ellipse(12, 7), rect(16, 10), triangle(14), star(5, 9), polygon(6, 8)].to_art.in_row(gap: 4)
  RUBY
  "path_evenodd" => <<~RUBY,
    show [ring(12, 4).colored(:teal), heart(20).colored(:crimson)].to_art.in_row(gap: 6)
  RUBY
  "lines" => <<~RUBY,
    show [line(30).outlined(:navy, width: 3), arc(14).outlined(:crimson, width: 2), path([0, 0], [10, -12], [20, 0], [30, -12]).outlined(:teal, width: 1.5)].to_art.in_column(gap: 6)
  RUBY
  "fill_and_line" => <<~RUBY,
    show [circle(10).colored(:gold).stroke(:navy, width: 3), square(18).outlined(:crimson, width: 2)].to_art.in_row(gap: 6)
  RUBY
  "inherit" => <<~RUBY,
    show [[circle(6), square(12).colored(:gold)].to_art.colored(:crimson), triangle(12),
          [circle(5), circle(3).outlined(:black, width: 0.5)].to_art.outlined(:teal, width: 2)].to_art.colored(:navy)
  RUBY
  "place" => <<~RUBY,
    show [rect(20, 8).rotate(30), square(10).scale(width: 2, height: 0.5).rotate(-20), star(5, 8).move(right: 4).rotate(45)].to_art.in_row(gap: 6)
  RUBY
  "text" => <<~RUBY,
    show [text("asobi", size: 18), text("Menlo", size: 12, font: "Menlo, monospace"), text("serif", size: 14, font: "serif"),
          text("右へ", size: 12), [text("left"), text("flush", size: 10)].to_art.in_column(align: :left)].to_art.in_column(gap: 4)
  RUBY
  "text_origins" => <<~RUBY,
    aligns = %i[top_left top top_right left center right bottom_left bottom bottom_right]
    show aligns.each_with_index.map { |a, i|
      (Asobi.art(Asobi::Text.new(string: "Ag", size: 12, align: a)) + circle(0.8).colored(:crimson)).move(right: i % 3 * 30, down: i / 3 * 24)
    }.reduce(:+)
  RUBY
  "text_lined" => <<~RUBY,
    show text("Ruby", size: 28).colored(:gold).stroke(:crimson, width: 1)
  RUBY
  "see_through_shape" => <<~RUBY,
    show [circle(10).colored(:crimson).opacity(0.5), circle(10).colored(:navy).move(right: 8).opacity(0.5), line(24).outlined(:teal, width: 4).opacity(0.4)].to_art
  RUBY
  "see_through_group" => <<~RUBY,
    show [circle(10).colored(:crimson), circle(10).colored(:navy).move(right: 8)].to_art.opacity(0.5)
  RUBY
  "see_through_fill_and_line" => <<~RUBY,
    show circle(12).colored(:gold).stroke(:navy, width: 6).opacity(0.6)
  RUBY
  "alpha_colors" => <<~RUBY,
    show [circle(10).colored("#ff000080"), circle(10).colored("rgba(0, 0, 255, 0.5)").move(right: 8), circle(10).colored("hsl(120, 70%, 40%)").move(down: 8)].to_art
  RUBY
  "gradient_shape" => <<~RUBY,
    show [circle(12).colored(from: :gold, to: :crimson), square(20).colored(from: :blue, to: :yellow, angle: 90)].to_art.in_row(gap: 6)
  RUBY
  "gradient_radial" => <<~RUBY,
    show circle(16).colored(from: :white, to: :navy, around: true)
  RUBY
  "gradient_group" => <<~RUBY,
    show circle(4).repeat(8).in_grid(4, gap: 3).colored(from: :deeppink, to: :teal)
  RUBY
  "gradient_line" => <<~RUBY,
    show [line(40), line(40).move(down: 6), line(40).move(down: 12)].to_art.outlined(:black, width: 3).colored(from: :gold, to: :purple)
  RUBY
  "glow" => <<~RUBY,
    show [circle(6).colored(:crimson).glowing(4), circle(6).colored(:navy).glowing(6, color: :gold)].to_art.in_row(gap: 14), on: :black
  RUBY
  "blur" => <<~RUBY,
    show [square(14).colored(:teal).blurred(2), text("soft", size: 14).blurred(1)].to_art.in_row(gap: 8)
  RUBY
  "shadow" => <<~RUBY,
    show [circle(10).colored(:gold).shadowed(3, right: 2, blur: 4), square(16).colored(:white).shadowed(4, color: :navy, opacity: 0.6)].to_art.in_row(gap: 10)
  RUBY
  "effects_turned" => <<~RUBY,
    show [circle(4).colored(:gold).glowing(2).scale(3), square(6).colored(:teal).blurred(1).rotate(30).scale(2),
          square(8).colored(:white).shadowed(3, right: 2, blur: 1, opacity: 0.8).rotate(120).scale(1.5)].to_art.in_row(gap: 12), on: :navy
  RUBY
  "uneven" => <<~RUBY,
    card = square(16).colored(:gold)
    show [card.shadowed(3, right: 2, blur: 5), card.glowing(5), card.glowing(5, color: :deeppink), card.blurred(2)]
      .flat_map { |c| [c.scale(width: 0.3, height: 1), c.scale(width: 1.2, height: 0.4), c.rotate(20).scale(width: 0.5, height: 1.2).rotate(35)] }.to_art.in_grid(columns: 6, gap: 10)
  RUBY
  "clip_lines" => <<~RUBY,
    paper = square(30).colored(:crimson)
    show [circle(11).outlined(:navy, width: 4), line(24).stroke(:navy, width: 5), circle(12).opacity(0.5), square(18).colored(:gold).stroke(:navy, width: 5),
          circle(12).colored(from: :black, to: "#00000000"), circle(12)].map { |window| paper.clipped_by(window) }.to_art.in_grid(columns: 3, gap: 8)
  RUBY
  "clip" => <<~RUBY,
    show circle(3).repeat(36).in_grid(6, gap: 2).colored(:crimson).clipped_by(heart(40))
  RUBY
  "effect_order" => <<~RUBY,
    show [star(5, 12).colored(:gold).glowing(5).clipped_by(circle(10)), star(5, 12).colored(:gold).clipped_by(circle(10)).glowing(5)].to_art.in_row(gap: 12), on: :black
  RUBY
  "blend" => <<~RUBY,
    show [[circle(10).colored(:red), circle(10).colored(:lime).move(right: 8).blended(:screen), circle(10).colored(:blue).move(down: 7, right: 4).blended(:screen)].to_art,
          [circle(10).colored(:cyan), circle(10).colored(:magenta).move(right: 8).blended(:multiply)].to_art].to_art.in_row(gap: 10), on: :gray
  RUBY
  "every_look" => <<~RUBY,
    show [circle(8), square(12).move(right: 10)].to_art.colored(from: :orange, to: :purple).opacity(0.7).glowing(3).shadowed(2).blended(:multiply), on: :lightyellow
  RUBY
  "kaleidoscope" => <<~RUBY,
    show star(5, 8).colored(:crimson).move(right: 10).kaleidoscope(8), on: :black
  RUBY
  "kaleidoscope_nested" => <<~RUBY,
    show star(5, 8).colored(:gold).move(right: 10).kaleidoscope(6).move(right: 12).kaleidoscope(4), on: :navy
  RUBY
  "dots_one_color" => <<~RUBY,
    show circle(1.5).repeat(400).in_grid(20, gap: 1.5).colored(:crimson)
  RUBY
  "dots_five_colors" => <<~RUBY,
    show circle(1.5).repeat(400).in_grid(20, gap: 1.5).colored(:crimson, :orange, :gold, :teal, :navy), on: :black
  RUBY
  "squares_touching" => <<~RUBY,
    show square(4).repeat(100).in_grid(10).colored(:navy, :gold)
  RUBY
  "grain" => <<~RUBY,
    show circle(20).colored(:crimson), grain: true
  RUBY
  "see_through_page" => <<~RUBY,
    show circle(12).colored(:teal), on: :none
  RUBY
  "paper" => <<~RUBY,
    show star(5, 30).colored(:gold), on: :midnightblue, paper: [300, 200]
  RUBY
  "photos_held" => <<~RUBY,
    show (1..8).map { |turn| image("held\#{turn}.jpg", 40) }.to_art.in_grid(columns: 4, gap: 6), on: :slategray
  RUBY
  "photos" => <<~RUBY,
    clear = image("clear.png", 40)
    show [clear, clear.rotate(20), clear.opacity(0.5), image("held6.jpg", width: 40, height: 12), clear.stroke(:navy, width: 3),
          clear.stroke(:navy, width: 3).opacity(0.5), clear.scale(width: 1, height: 0.5), image("held1.jpg", 4)].to_art.in_grid(columns: 4, gap: 8), on: :slategray
  RUBY
  "photos_painted" => <<~RUBY,
    clear, logo = image("clear.png", 40), image("logo.svg", 40)
    show [clear.colored(:hotpink), clear.colored(from: :gold, to: :navy), clear.colored(:gold).stroke(:navy, width: 3), logo.colored(:gold),
          logo.colored(from: :white, to: :crimson, angle: 90).rotate(30), image("held6.jpg", 40).colored(:teal)].to_art.in_grid(columns: 3, gap: 8), on: :slategray
  RUBY
  "photos_effects" => <<~RUBY,
    clear, logo = image("clear.png", 30), image("logo.svg", 30)
    show [clear.glowing(4), logo.glowing(5, color: :gold), clear.shadowed(3, right: 2, blur: 3), clear.blurred(1.5), logo.colored(:gold).shadowed(3),
          clear.glowing(4).opacity(0.6)].to_art.in_grid(columns: 3, gap: 14), on: :midnightblue
  RUBY
  "photos_windows" => <<~RUBY,
    clear, logo = image("clear.png", 40), image("logo.svg", 40)
    show [clear.clipped_by(circle(16)), circle(24).colored(:gold).clipped_by(clear), clear.clipped_by(logo.scale(0.8)), clear.blended(:screen),
          circle(3).repeat(49).in_grid(7, gap: 1).clipped_by(logo), logo.clipped_by(heart(30))].to_art.in_grid(columns: 3, gap: 8), on: :slategray
  RUBY
  "photos_kaleidoscopes" => <<~RUBY,
    held, clear = image("held3.jpg", 60), image("clear.png", 60)
    show [8, 12, 16].flat_map { |n| [held.move(right: 9, up: 4).kaleidoscope(n), clear.rotate(20).move(right: 12).kaleidoscope(n).rotate(7.3)] }
                    .to_art.in_grid(columns: 2, gap: 6), on: :black
  RUBY
  "photos_many" => <<~RUBY,
    logo = image("logo.svg", 10)
    show Array.new(60) { |i| i.even? ? logo.colored(hsl(i * 6, 80, 60)).rotate(i * 7) : image("clear.png", 4 + i % 5) }.to_art.in_grid(columns: 10, gap: 3), on: :black
  RUBY
  "empty" => <<~RUBY
    show circle(0)
  RUBY
}.freeze

# The photos of the sketches above, their squares big enough for their edges
# to be sharp: held1.jpg to held8.jpg (each way a camera is held), clear.png
# (see-through here and there) and logo.svg.
PHOTOS = Object.new.extend(PhotoFiles).then do |make|
  lying = [[PhotoFiles::RED, PhotoFiles::RED, PhotoFiles::GREEN, PhotoFiles::GREEN], [PhotoFiles::BLUE, PhotoFiles::BLUE, PhotoFiles::WHITE, PhotoFiles::WHITE]]
  clear = [[PhotoFiles::RED, PhotoFiles::CLEAR], [[0, 0, 255, 128], PhotoFiles::WHITE]]
  (1..8).to_h { |turn| ["held#{turn}.jpg", make.jpg(lying, each: 20, turn:)] }
        .merge("clear.png" => make.png(clear, each: 200),
               "logo.svg" => make.svg_file('<circle cx="5" cy="5" r="5" fill="#cc342d"/><path d="M8 0H20L14 10Z" fill="#ffffff80"/>'))
end

def write(dir, name, text) = File.write(File.join(dir, name), text, encoding: "UTF-8")

def svg_options(shown) = { on: shown.on, paper: shown.paper, grain: shown.grain }.compact.reject { |k, v| k == :on && v == :white }

# [what happened, the reel] for one sketch, run as tools/golden/run.rb runs it.
def run(item, scratch)
  Asobi::Random.session_seed = SEED
  Asobi::Sketch.forget
  reel = Dir.chdir(scratch) do
    Timeout.timeout(TIMEOUT) do
      if item[:kind] == :file
        copy = File.join(scratch, File.basename(item[:path]))
        FileUtils.cp(item[:path], copy)
        Asobi::Sketch.evaluate(copy, preview: true)
      else
        Asobi::Sketch.run(item[:code], name: "sketch.rb", preview: true)
      end
    end
  rescue Timeout::Error
    { "error" => "took longer than #{TIMEOUT} seconds" }
  end
  return [:failed, reel] if reel["error"]
  return [:motion, reel] if reel["pending"] || Asobi::Reel.motion?(Asobi::Sketch.shown.thing)
  return [:reacts, reel] if reel["asobi"] != "canvas" || Asobi::Reel.json(reel.values_at("scene", "shared")).match?(CLOCK_NODES)

  [:canvas, reel]
end

# With its photos in it, as a saved page has them: no page but asobi's serves them.
def save(dir, name, reel)
  shown = Asobi::Sketch.shown
  options = svg_options(shown)
  reel = reel.merge("images" => reel["images"].map { _1.merge("src" => Asobi::ImageFile.find(_1["id"]).data_uri) }) if reel["images"]
  write(dir, "#{name}.canvas.json", Asobi::Reel.json(reel))
  write(dir, "#{name}.svg", Asobi.art(shown.thing).to_svg(**options))
  write(dir, "#{name}.nograin.svg", Asobi.art(shown.thing).to_svg(**options.except(:grain))) if reel["grain"]&.positive?
end

Asobi.language = :en
Asobi::Reel.default_renderer = :canvas
corpus_dir = File.join(OUT, "corpus")
kinds_dir = File.join(OUT, "kinds")
[corpus_dir, kinds_dir].each do |dir|
  FileUtils.rm_rf(dir)
  FileUtils.mkdir_p(dir)
end

scratch = Dir.mktmpdir("canvas-fixtures")
Dir.glob(File.join(Golden::ROOT, "examples", "reactions", "*.wav")).each { FileUtils.cp(_1, scratch) }
[scratch, kinds_dir].each { |dir| PHOTOS.each { |name, bytes| File.binwrite(File.join(dir, name), bytes) } }
summary = { "corpus" => Hash.new(0), "failed" => [], "kinds" => [] }
begin
  Golden.items.each do |item|
    name = Golden.slug(item)
    what, reel = run(item, scratch)
    summary["corpus"][what.to_s] += 1
    case what
    when :canvas
      save(corpus_dir, name, reel)
      write(corpus_dir, "#{name}.id.txt", item[:id])
    when :failed
      # A sketch that fails as an SVG reel too is not the Canvas renderer's doing.
      Asobi::Reel.default_renderer = :svg
      svg_too = run(item, scratch).first == :failed
      Asobi::Reel.default_renderer = :canvas
      summary["failed"] << { "id" => item[:id], "error" => reel["error"].lines.first.to_s.strip, "svg_fails_too" => svg_too }
    end
  end

  KINDS.each do |name, code|
    what, reel = run({ kind: :code, code: }, scratch)
    raise "kinds/#{name}: #{what}#{reel["error"] && ": #{reel["error"]}"}" unless what == :canvas

    save(kinds_dir, name, reel)
    write(kinds_dir, "#{name}.rb", "require \"asobi\"\n\n#{code}")
    summary["kinds"] << name
  end
ensure
  Asobi::Sketch.forget
  FileUtils.remove_entry(scratch)
end

write(OUT, "summary.json", JSON.pretty_generate(summary))
counts = summary["corpus"]
puts "corpus: #{counts["canvas"]} Canvas reels written to #{corpus_dir}, #{counts["motion"]} motions and " \
     "#{counts["reacts"]} reacting pictures left to tools/canvas/moving.rb, #{counts["failed"]} failed"
summary["failed"].each { |f| puts "  failed#{" (fails as SVG too)" if f["svg_fails_too"]}: #{f["id"]}: #{f["error"]}" }
puts "kinds: #{summary["kinds"].size} written to #{kinds_dir}"
