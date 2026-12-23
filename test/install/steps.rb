# frozen_string_literal: true

# ruby test/install/steps.rb SYSTEM DIR: writes each command of site/data/install.yml for SYSTEM
# (mac, windows, linux) to DIR, a file a step (ruby.txt, asobi.txt ...), just as the page shows it.
require "yaml"
require "fileutils"

system, dir = ARGV
data = YAML.safe_load_file(File.expand_path("../../site/data/install.yml", __dir__))
steps = data["systems"].find { _1["id"] == system }&.fetch("steps") or abort "no such system: #{system}"
FileUtils.mkdir_p(dir)
steps.each { |step| File.binwrite(File.join(dir, "#{step["id"]}.txt"), "#{step["command"].strip}\n") if step["command"] }
FileUtils.cp(File.expand_path("../../examples/reactions/drums.rb", __dir__), dir)
FileUtils.cp(File.expand_path("plays.rb", __dir__), dir)
