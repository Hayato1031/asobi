# frozen_string_literal: true

require "rake/testtask"

Rake::TestTask.new(:test) do |t|
  t.libs << "lib" << "test"
  t.pattern = "test/**/*_test.rb"
  t.warning = false
end

task default: :test

desc "Build the website (docs + playground) from site/ into _site/"
task :site do
  ruby "-Ilib", "site/build.rb", "--out", "_site"
end

namespace :site do
  desc "Build the website for opening _site/index.html straight from the disk (links keep .html)"
  task :local do
    ruby "-Ilib", "site/build.rb", "--out", "_site", "--file-links"
  end
end

desc "Golden check: does lib/ make exactly what the released 0.3.0 made? (needs the v0.3.0 tag; add DETERMINISM=1 to run twice)"
task :golden do
  args = ENV["DETERMINISM"] ? ["--determinism"] : []
  args << "--keep" if ENV["KEEP"]
  ruby "tools/golden/golden.rb", *args
end

desc "Build time and size of every example, to docs/v0.4.0/baseline.md and tmp/golden/baseline.json"
task :baseline do
  ruby "-Ilib", "tools/golden/baseline.rb"
end

desc "Canvas reels and the SVG of every still example and of every kind of node, to tmp/canvas/ (for test/web/pixels.mjs)"
task :canvas_fixtures do
  ruby "-Ilib", "tools/canvas/fixtures.rb"
end
