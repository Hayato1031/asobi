# frozen_string_literal: true

# The golden check: does the current lib/ make exactly what the released
# 0.3.0 made, byte for byte?
#
#   ruby tools/golden/golden.rb [--determinism] [--only SUBSTRING] [--tag v0.3.0]
#   rake golden
#
# Nothing is stored in git: the expected files are made on this machine, now,
# from lib/ extracted from the tag (float math can differ in the last bit
# between machines, so a stored digest would be flaky). Both sides run
# in their own Ruby process, side by side, and write to tmp/golden/.
#
# With --determinism the current lib/ also runs a second time and must match
# its own first run. The outputs (about 500 MB) are removed when everything
# is identical; --keep keeps them.
#
# Each difference is also sorted into a kind (DESIGN.md section 16, "② の
# 確かめの細部"): "same shapes, numbers within 0.5" when the two files are
# the same once every number is taken out and no number moved by more than
# 0.5 (a place, a room, a view a little different); "same shapes, numbers
# moved more" when only numbers differ; else "other" (the shapes differ).
require "fileutils"
require "yaml"
require "optparse"
require "etc"
require_relative "corpus"

module GoldenCheck
  ROOT = Golden::ROOT
  OUT = File.join(ROOT, "tmp", "golden")
  RUNNER = File.join(__dir__, "run.rb")
  ALLOWLIST = File.join(__dir__, "allowlist.yml")
  CONTEXT = 50
  NUMBER = /-?(?:\d+\.?\d*|\.\d+)(?:e[-+]?\d+)?/i
  ID = /asobi-[0-9a-z]{6,}/
  NEAR = 0.5
  KINDS = { near: "same shapes, numbers within #{NEAR}", moved: "same shapes, numbers moved more",
            other: "other (the shapes differ)" }.freeze

  module_function

  def main(argv)
    options = { tag: "v0.3.0", determinism: false, only: nil, keep: false }
    OptionParser.new do |o|
      o.on("--tag TAG") { options[:tag] = _1 }
      o.on("--determinism") { options[:determinism] = true }
      o.on("--only SUBSTRING") { options[:only] = _1 }
      o.on("--keep") { options[:keep] = true }
    end.parse!(argv)

    started = Time.now
    old_lib = extract(options[:tag])
    runs = { "0.3.0" => [old_lib, "0.3.0"], "current" => [File.join(ROOT, "lib"), "current"] }
    runs["current2"] = [File.join(ROOT, "lib"), "current2"] if options[:determinism]
    run_all(runs, options[:only])

    ok = true
    result = compare(File.join(OUT, "0.3.0"), File.join(OUT, "current"))
    allowed = allowlist
    unexpected = result[:different].reject { |d| allowed.key?(d[:item]) }
    expected = result[:different].select { |d| allowed.key?(d[:item]) }
    stale = allowed.keys - result[:different].map { _1[:item] } - [nil]
    write_report(result, unexpected, expected, allowed, options)

    puts "golden: #{result[:items]} items, #{result[:files]} files compared with #{options[:tag]}"
    puts "  identical: #{result[:same]}   different: #{result[:different].size} " \
         "(expected by allowlist: #{expected.size}, unexpected: #{unexpected.size})"
    kinds(result[:different]).each { |kind, (files, items)| puts "    #{kind}: #{files} files of #{items} items" }
    stale.each { puts "  note: allowlist entry #{_1.inspect} no longer differs; remove it" }
    unexpected.first(10).each { |d| puts "  DIFF #{d[:item]} (#{d[:name]}): #{d[:reason]}" }
    puts "  ... and #{unexpected.size - 10} more" if unexpected.size > 10
    ok = unexpected.empty?

    if options[:determinism]
      d = compare(File.join(OUT, "current"), File.join(OUT, "current2"))
      puts "determinism: current vs current again: #{d[:different].size} different of #{d[:files]} files"
      d[:different].first(10).each { |x| puts "  NONDETERMINISTIC #{x[:item]} (#{x[:name]}): #{x[:reason]}" }
      ok &&= d[:different].empty?
    end
    if ok && !options[:keep]
      runs.each_key { FileUtils.rm_rf(File.join(OUT, _1)) }
      puts "  outputs removed: nothing unexpected (--keep or KEEP=1 keeps them)"
    end
    puts format("  report: %s (%.1f s)", File.join(OUT, "report.md").delete_prefix("#{ROOT}/"), Time.now - started)
    ok ? 0 : 1
  end

  # lib/ of the tag, in tmp/golden/lib-<sha>/lib (kept between runs).
  def extract(tag)
    sha = IO.popen(["git", "-C", ROOT, "rev-parse", "--verify", "#{tag}^{commit}"], err: File::NULL, &:read).strip
    abort "golden: no tag #{tag} here (git fetch --tags)" if sha.empty?
    dir = File.join(OUT, "lib-#{sha[0, 10]}")
    unless File.directory?(File.join(dir, "lib"))
      FileUtils.mkdir_p(dir)
      system("git -C #{ROOT} archive #{sha} lib | tar -x -C #{dir}") or abort "golden: git archive failed"
    end
    File.join(dir, "lib")
  end

  # One Ruby process per side, all at once.
  def run_all(runs, only)
    env = { "LANG" => "en_US.UTF-8", "LC_ALL" => "en_US.UTF-8", "ASOBI_LIVE" => "0" }
    pids = runs.map do |name, (lib, dir)|
      args = [RbConfig.ruby, "-I#{lib}", RUNNER, File.join(OUT, dir)]
      args += ["--only", only] if only
      log = File.join(OUT, "#{name}.log")
      FileUtils.mkdir_p(OUT)
      [name, Process.spawn(env, *args, out: log, err: [log, "a"])]
    end
    pids.each do |name, pid|
      Process.wait(pid)
      abort "golden: the #{name} run failed; see tmp/golden/#{name}.log" unless $?.success?
    end
  end

  def files_of(dir) = Dir.children(dir).reject { _1.end_with?(".id.txt") }.sort

  # Compares two output folders byte for byte.
  def compare(left, right)
    names = (files_of(left) | files_of(right)).sort
    different = []
    same = 0
    names.each do |file|
      a = File.join(left, file)
      b = File.join(right, file)
      item = item_of(left, right, file)
      if !File.exist?(a) || !File.exist?(b)
        different << { item:, name: file, reason: File.exist?(a) ? "only in the old run" : "only in the new run" }
        next
      end
      x = File.binread(a)
      y = File.binread(b)
      if x == y
        same += 1
      else
        at = (0...[x.bytesize, y.bytesize].min).find { x.getbyte(_1) != y.getbyte(_1) } || [x.bytesize, y.bytesize].min
        kind, most = kind_of(x, y)
        different << { item:, name: file, at:, left: excerpt(x, at), right: excerpt(y, at), sizes: [x.bytesize, y.bytesize],
                       kind:, most:, reason: "first difference at byte #{at} (#{x.bytesize} vs #{y.bytesize} bytes)" }
      end
    end
    { items: names.map { _1[/\A.*?-[0-9a-f]{6}/] }.uniq.size, files: names.size, same:, different: }
  end

  # [kind, the largest difference of a number]: :near when +x+ and +y+ are
  # the same text once their numbers are taken out and no number differs by
  # more than NEAR, :moved when only numbers differ, else [:other, nil].
  # The ids asobi makes from the numbers of a filter, a gradient or a clip
  # (asobi-1us73oj3uc0xx) count as one.
  def kind_of(x, y)
    a = x.dup.force_encoding(Encoding::UTF_8).scrub.gsub(ID, "asobi-id")
    b = y.dup.force_encoding(Encoding::UTF_8).scrub.gsub(ID, "asobi-id")
    return [:other, nil] unless a.gsub(NUMBER, "#") == b.gsub(NUMBER, "#")

    most = a.scan(NUMBER).zip(b.scan(NUMBER)).map { |l, r| (l.to_f - r.to_f).abs }.max || 0.0
    [most <= NEAR ? :near : :moved, most]
  end

  # { kind name => [files, items] } of the differences.
  def kinds(different)
    different.group_by { _1[:kind] || :other }.to_h do |kind, list|
      [KINDS.fetch(kind), [list.size, list.map { _1[:item] }.uniq.size]]
    end
  end

  def item_of(left, right, file)
    key = file[/\A.*?-[0-9a-f]{6}/]
    [left, right].each do |dir|
      path = File.join(dir, "#{key}.id.txt")
      return File.read(path, encoding: "UTF-8") if File.exist?(path)
    end
    key
  end

  def excerpt(bytes, at)
    from = [at - CONTEXT, 0].max
    bytes.byteslice(from, CONTEXT * 2).to_s.dup.force_encoding(Encoding::UTF_8).scrub("?").gsub("\n", "\\n")
  end

  def allowlist
    list = YAML.safe_load_file(ALLOWLIST, permitted_classes: []) || []
    list.to_h { [_1["item"], _1["reason"]] }
  end

  def write_report(result, unexpected, expected, allowed, options)
    lines = ["# Golden check: current lib/ against #{options[:tag]}", "",
             "- items: #{result[:items]}, files compared: #{result[:files]}, identical: #{result[:same]}",
             "- different: #{result[:different].size} (expected by allowlist: #{expected.size}, unexpected: #{unexpected.size})"]
    kinds(result[:different]).each { |kind, (files, items)| lines << "  - #{kind}: #{files} files of #{items} items" }
    lines << ""
    { "Unexpected differences" => unexpected, "Expected differences (tools/golden/allowlist.yml)" => expected }.each do |title, list|
      next if list.empty?

      lines << "## #{title}" << ""
      list.each do |d|
        lines << "### #{d[:item]}  `#{d[:name]}`" << ""
        lines << "Reason on the allowlist: #{allowed[d[:item]]}" << "" if allowed.key?(d[:item])
        lines << "- #{d[:reason]}"
        lines << "- kind: #{KINDS.fetch(d[:kind] || :other)}#{d[:most] ? format(" (largest difference %.4g)", d[:most]) : ""}"
        if d[:left]
          lines << "- #{options[:tag]}:   `#{d[:left].gsub("`", "'")}`"
          lines << "- current:  `#{d[:right].gsub("`", "'")}`"
        end
        lines << ""
      end
    end
    File.write(File.join(OUT, "report.md"), lines.join("\n"))
  end
end

exit(GoldenCheck.main(ARGV)) if $PROGRAM_NAME == __FILE__
