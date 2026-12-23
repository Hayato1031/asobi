# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# How the checks in test/web start Chrome (test/web/chrome-lib.mjs): on GitHub's machines it
# sometimes does not come up, so it is started again. Here a small script stands in for Chrome.
class ChromeLibTest < Minitest::Test
  LIB = File.expand_path("web/chrome-lib.mjs", __dir__)

  # Starts "Chrome", which is this shell script, and answers what node printed, what it said on
  # stderr, whether it went well, and what was left of the profiles. $CHROME is the real one.
  def launch(script)
    node = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    skip "node is not installed" unless node
    Dir.mktmpdir do |dir|
      real = capture3_utf8(node, "--input-type=module", "-e", "import { findChrome } from #{LIB.to_json}; console.log(findChrome() ?? '')").first.chomp
      skip "Chrome is not installed (set CHROME=/path/to/chrome)" if real.empty?
      fake = File.join(dir, "chrome")
      File.write(fake, "#!/bin/sh\ncount=#{dir}/count\necho start >> $count\n#{script.gsub("$CHROME") { "\"#{real}\"" }}\n", perm: 0o755)
      code = <<~JS
        import { launch } from #{LIB.to_json};
        const chrome = await launch({ profileIn: #{File.join(dir, "profiles").to_json} });
        console.log(await chrome.evaluate("6 * 7"));
        chrome.close();
        process.exit(0);
      JS
      out, err, status = capture3_utf8({ "CHROME" => fake }, node, "--input-type=module", "-e", code)
      yield out, err, status, File.readlines(File.join(dir, "count")).size, Dir.children(File.join(dir, "profiles"))
    end
  end

  def test_a_chrome_that_ends_at_once_is_started_again
    launch(%(if [ $(wc -l < $count) -lt 2 ]; then echo "no display today" >&2; exit 7; fi\nexec $CHROME "$@")) do |out, err, status, starts, left|
      assert status.success?, err
      assert_equal "42\n", out
      assert_equal 2, starts
      assert_includes err, "Chrome did not start, trying again: it ended with 7\nno display today"
      assert_empty left, "no profile stays"
    end
  end

  def test_a_chrome_that_never_starts_says_why
    launch(%(echo "no display at all" >&2; exit 7)) do |_, err, status, starts, left|
      refute status.success?
      assert_equal 3, starts
      assert_includes err, "Chrome did not start (3 tries): it ended with 7\nno display at all"
      assert_empty left, "no profile stays"
    end
  end
end
