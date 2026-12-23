# frozen_string_literal: true

# rake check: before a push, everything that GitHub checks (.github/workflows/test.yml), at once:
#
#   - every test in UTF-8, and every test again under LANG=C (US-ASCII), as one of GitHub's runs
#   - the golden check, against 0.3.0
#
# in several processes, SLOTS at a time. The test files are dealt out by chance, because GitHub runs
# them all in one process, where one can trip over what another left behind. SEED=123 deals them,
# and orders their tests, as an earlier run did.
#
# It also says what this computer cannot show: a file that is not committed yet, or a minitest older
# than the one GitHub installs. Another Ruby, and a slow machine without a GPU, only GitHub has.

require "etc"
require "fileutils"
require "rbconfig"

module Check
  ROOT = File.expand_path("..", __dir__)
  LOGS = File.join(ROOT, "tmp", "check")
  LOCALES = %w[en_US.UTF-8 C].freeze
  GROUPS = 8 # processes a locale, for the test files that need none of their own
  SLOTS = [Etc.nprocessors - 3, 2].max
  LIVE = "test/live_test.rb"
  SITE = "test/site_test.rb"

  Part = Struct.new(:name, :env, :command, :log, :seconds, :ok)

  module_function

  def run(seed)
    FileUtils.rm_rf(LOGS)
    FileUtils.mkdir_p(LOGS)
    $stdout.sync = true
    puts "rake check: #{SLOTS} at a time, SEED=#{seed}"
    started = now
    parts = [golden, *LOCALES.flat_map { |locale| tests(locale, seed) }]
    run_all(parts)
    failed = parts.reject(&:ok)
    failed.each { |part| tell(part) }
    notes.each { |note| puts "note: #{note}" }
    puts failed.empty? ? "all #{parts.size} parts passed (#{(now - started).round} s)" : "#{failed.size} of #{parts.size} parts failed (#{(now - started).round} s)"
    failed.empty?
  end

  def golden = Part.new("golden", {}, [RbConfig.ruby, "tools/golden/golden.rb"], File.join(LOGS, "golden.log"))

  # Every test once: the live view's in two processes (the ones that share its long visit in Chrome,
  # and the others), the site's in one, and the other files dealt into GROUPS.
  def tests(locale, seed)
    others = Dir.glob("test/**/*_test.rb", base: ROOT).sort - [LIVE, SITE]
    dealt = others.shuffle(random: Random.new(seed)).each_with_index.group_by { |_, i| i % GROUPS }.values.map { |pairs| pairs.map(&:first) }
    visit = "/\\A(?:#{sharing("live_check").join("|")})\\z/"
    [["live, one visit", [LIVE], "-n", visit], ["live", [LIVE], "-e", visit], ["site", [SITE]],
     *dealt.each.with_index(1).map { |files, i| ["group #{i}", files] }].map do |name, files, *only|
      test_part("#{name} (LANG=#{locale})", locale, files, ["--seed", seed.to_s, *only])
    end
  end

  # The names of the live view's tests that call this helper.
  def sharing(helper)
    code = File.read(File.join(ROOT, LIVE), encoding: "UTF-8")
    names = code.scan(/^  def (test_\w+)\n(.*?)^  end$/m).select { |_, body| body.include?(helper) }.map(&:first)
    names.empty? ? abort("check: no test in #{LIVE} calls #{helper} any more") : names
  end

  def test_part(name, locale, files, options)
    load_all = "ARGV.shift(#{files.size}).each { require File.expand_path(_1) }"
    env = { "LANG" => locale, "LC_ALL" => locale, "TESTOPTS" => nil, "SEED" => nil }
    Part.new(name, env, [RbConfig.ruby, "-Ilib", "-Itest", "-e", load_all, *files, *options], File.join(LOGS, "#{name.gsub(/[^\w.-]+/, "_")}.log"))
  end

  # The long ones first, so none is left alone at the end; each says how it went as soon as it is
  # done.
  def run_all(parts)
    queue = Queue.new
    parts.sort_by { |part| ["live, one visit", "live", "golden"].index { part.name.start_with?(_1) } || 3 }.each { queue << _1 }
    queue.close
    said = Mutex.new
    Array.new([SLOTS, parts.size].min) do
      Thread.new do
        while (part = queue.pop)
          start = now
          part.ok = system(part.env, *part.command, chdir: ROOT, in: File::NULL, out: part.log, err: %i[child out])
          part.seconds = now - start
          said.synchronize { puts format("%-4s %3d s  %-36s %s", part.ok ? "ok" : "FAIL", part.seconds, part.name, summary(part)) }
        end
      end
    end.each(&:join)
  end

  def log(part) = File.read(part.log, encoding: "UTF-8").scrub

  def summary(part) = log(part)[/^\d+ runs, .*|identical: .*/].to_s

  # What went wrong, and the command that does this part again.
  def tell(part)
    text = log(part)
    puts "", "== #{part.name}", text[/^ +1\) (?:Failure|Error|Skipped):.*/m]&.slice(0, 6000) || text.lines.last(30).join
    env = part.env.filter_map { |key, value| "#{key}=#{value}" if value }
    puts "again: #{[*env, *part.command.map { |word| word.match?(%r{\A[\w./=:+-]+\z}) ? word : "'#{word}'" }].join(" ")}", "the whole log: #{part.log.delete_prefix("#{ROOT}/")}", ""
  end

  def notes = [uncommitted, older_minitest].compact

  def uncommitted
    files = IO.popen(["git", "-C", ROOT, "status", "--short"], &:read).lines.map { _1[3..].chomp }
    "not committed, so GitHub does not see it: #{files.join(", ")}" unless files.empty?
  end

  def older_minitest
    require "minitest"
    newest = Gem.latest_version_for("minitest") or return
    "GitHub tests with minitest #{newest}, this computer with #{Minitest::VERSION}: gem install minitest" if newest > Gem::Version.new(Minitest::VERSION)
  rescue StandardError
    nil # no network: nothing to say
  end

  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
end

exit(Check.run(Integer(ENV.fetch("SEED", rand(1..65_535)))))
