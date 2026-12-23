# frozen_string_literal: true

# Checks since: in site/data/examples.yml, the first version of asobi each
# piece of the gallery runs on, which its page says. Every piece is run with
# lib/ of every released version (the v* tags of this repository):
#
#   rake site:since
#
# Prints a line per piece whose since: is wrong, and fails then.
require "json"
require "open3"
require "rbconfig"
require "tmpdir"
require "yaml"

ROOT = File.expand_path("..", __dir__)
RUN = <<~RUBY
  ENV["ASOBI_LIVE"] = "0"
  require "asobi"
  require "json"
  out = $stdout.dup
  $stdout = $stderr = File.open(File::NULL, "w")
  runs = JSON.parse(File.read(ARGV[0])).select do |_, file|
    load file, true
    true
  rescue Exception
    false
  end
  out.puts JSON.generate(runs.map(&:first))
RUBY

pieces = YAML.safe_load_file(File.join(ROOT, "site/data/examples.yml"))
tags = Open3.capture2("git", "-C", ROOT, "tag", "--list", "v*").first.split.sort_by { Gem::Version.new(_1.delete_prefix("v")) }
abort "no version tags here (git fetch --tags)" if tags.empty?

runs = Dir.mktmpdir("asobi-since") do |dir|
  files = pieces.map { |piece| [piece["id"], File.join(ROOT, "examples", "#{piece["id"]}.rb")] }
  File.write(File.join(dir, "files.json"), JSON.generate(files))
  tags.map do |tag|
    Thread.new do
      lib = File.join(dir, tag)
      Dir.mkdir(lib)
      system("git", "-C", ROOT, "archive", "--output", "#{lib}.tar", tag, "lib", exception: true)
      system("tar", "-xf", "#{lib}.tar", "-C", lib, exception: true)
      out, status = Open3.capture2(RbConfig.ruby, "-I", File.join(lib, "lib"), "-e", RUN, File.join(dir, "files.json"), chdir: File.join(ROOT, "examples"))
      abort "#{tag}: could not run the pieces" unless status.success?
      [tag, JSON.parse(out)]
    end
  end.to_h(&:value)
end

wrong = pieces.filter_map do |piece|
  id = piece["id"]
  first = tags.find { |tag| tags.drop(tags.index(tag)).all? { runs[_1].include?(id) } }
  minor = first && first[/\d+\.\d+/]
  "#{id}: since is #{piece["since"].inspect}, but it runs from #{first || "no released version"}" if piece["since"] != minor
end
puts wrong.empty? ? "#{pieces.size} pieces, #{tags.size} versions (#{tags.first} to #{tags.last}): every since: is right" : wrong
exit 1 unless wrong.empty?
