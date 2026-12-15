# frozen_string_literal: true

require_relative "test_helper"
require "open3"
require "rbconfig"

# The site build makes the same pictures on every run: its seedless random
# words do not depend on the process's own random session seed.
class SiteRepeatTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)

  # In a fresh process whose session seed starts at +start+, runs the
  # scattered sketch at the point where the build runs its sketches (the build
  # with its page writing swapped for the sketch); answers a digest of the reel.
  def digest_with_seed(start)
    script = <<~RUBY
      require "digest"
      require #{File.join(ROOT, "site", "build").inspect}
      Asobi::Random.session_seed = #{start}
      AsobiSite::Builder.send(:define_method, :build_site) do
        reel = Asobi::Sketch.run("show circle(3).repeat(30).scattered", name: "t.rb")
        print Digest::SHA256.hexdigest(Asobi::Reel.json(reel))
      end
      AsobiSite::Builder.allocate.build
    RUBY
    out, err, status = Open3.capture3({ "ASOBI_LIVE" => "0" }, RbConfig.ruby, "-I", File.join(ROOT, "lib"), "-e", script)
    assert status.success?, err
    out
  end

  def test_pictures_do_not_depend_on_the_process_seed
    a = digest_with_seed(1)
    refute_empty a
    assert_equal a, digest_with_seed(2)
  end
end
