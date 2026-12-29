# frozen_string_literal: true

# Draws the picture that a link to a piece of the gallery shows on social media
# and in search: site/cards/<id>.png, 1200 x 630, the piece alone with asobi's
# logo at the bottom right. The tutorials have one too, learn-<name>.png, and so
# do the Sonic Pi page and the MIDI page, sonic_pi.png and midi.png, and with them
# a picture of their live view, site/assets/sonic-pi-live.png and midi-live.png.
# Cloudflare builds the site without Chrome, so the pictures are drawn here, on a
# Mac, and committed.
#
#   rake site:cards           the pieces whose picture is missing or older than their code
#   ALL=1 rake site:cards     every piece (after a change to the drawing or to this file)
#
# site/cards/cards.json keeps the SHA-256 of the code each picture was drawn
# from; test/site_test.rb compares them with the pieces as they are now.
require "digest"
require "fileutils"
require "json"
require "stringio"
require "tmpdir"
require_relative "../site/build"

CARDS = AsobiSite::CARDS
LIST = File.join(CARDS, "cards.json")

Dir.mktmpdir("asobi-cards") do |dir|
  site = File.join(dir, "site")
  builder = AsobiSite::Builder.new(out: site, log: StringIO.new)
  builder.build
  drawn = File.file?(LIST) ? JSON.parse(File.read(LIST)) : {}
  codes = builder.content.examples.to_h { [_1["id"], AsobiSite.display_code(_1["code"])] }
  builder.content.articles.each { |article| codes["learn-#{article.slug}"] = article.top }
  pieces = codes.merge("sonic_pi" => AsobiSite.drums[:art], "midi" => AsobiSite.ribbon).map do |id, code|
    result = builder.result_for(code)
    r, g, b = result.reel["background"]
    { id:, sha: Digest::SHA256.hexdigest(code), key: result.key, every: result.every, file: "#{id}.png", size: [1200, 630],
      light: AsobiSite.light?(format("#%02x%02x%02x", r, g, b)), background: [r, g, b] }
  end
  *, sonic_pi, midi = pieces
  sonic_pi[:hits] = %w[/kick /hat] # the moment the kick and the hat play
  wanted = pieces.reject { |p| !ARGV.include?("--all") && drawn[p[:id]] == p[:sha] && File.file?(File.join(CARDS, p[:file])) }
  # the same two in the live view, with the L meter
  { sonic_pi => "sonic-pi-live", midi => "midi-live" }.each do |piece, name|
    wanted << piece.merge(file: "../assets/#{name}.png", size: [780, 600], meter: true, id: name) if wanted.include?(piece)
  end

  FileUtils.mkdir_p(CARDS)
  unless wanted.empty?
    # The flower of the logo (favicon.svg), without its black square.
    flower = AsobiSite::Decor.pictures["favicon.svg"].then { |art, options| Asobi::SVG.document(art, **options, background: nil) }
    list = File.join(dir, "cards.json")
    File.write(list, JSON.generate(site:, out: CARDS, flower:, pieces: wanted))
    system("node", File.join(__dir__, "cards.mjs"), list) or abort "the pictures could not be drawn"
  end

  ids = pieces.map { _1[:id] }
  old = Dir.glob(File.join(CARDS, "*.png")).reject { ids.include?(File.basename(_1, ".png")) }
  FileUtils.rm_f(old)
  File.write(LIST, JSON.pretty_generate(pieces.to_h { [_1[:id], _1[:sha]] }) + "\n")
  puts "#{wanted.size} drawn, #{(pieces - wanted).size} kept, #{old.size} removed (#{CARDS})"
end
