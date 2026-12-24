# frozen_string_literal: true

require "fileutils"
require "json"
require "tmpdir"
require_relative "../site/build"

# The picture of a community piece, for tests that build a site with one.
module HonestPiece
  # What the maker would write for +code+, made here in this process (only
  # ever for the tests' own, honest code).
  def honest(id, code)
    seed = Asobi::Random.session_seed
    language = Asobi::Messages.instance_variable_get(:@language)
    answer = Dir.mktmpdir do |scratch|
      FileUtils.cp(AsobiSite::SONG, scratch)
      Dir.chdir(scratch) { AsobiSite::Piece.run(AsobiSite.display_code(code), name: "#{id}.rb") }
    end
    refute answer["error"], "#{id}: #{answer["error"]}"
    reel = answer["reel"]
    reel = reel.merge("song" => reel["song"].merge("src" => AsobiSite::SONG_SRC)) if reel["song"]
    JSON.parse(JSON.generate({ "format" => 1, "id" => id, "code_sha256" => AsobiSite::CommunityPictures.digest(code), "every" => answer["every"],
                               "first" => answer["first"], "reel" => reel }, max_nesting: false), max_nesting: false)
  ensure
    Asobi::Random.session_seed = seed
    Asobi::Messages.instance_variable_set(:@language, language)
  end
end
