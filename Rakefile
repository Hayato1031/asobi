# frozen_string_literal: true

require "rake/testtask"

Rake::TestTask.new(:test) do |t|
  t.libs << "lib" << "test"
  t.pattern = "test/**/*_test.rb"
  t.warning = false
end

task default: :test

desc "Before a push: every test, also under LANG=C, and the golden check, at the same time (SEED=n: as an earlier run)"
task :check do
  ruby "tools/check.rb"
end

desc "Build the website (docs + playground) from site/ into _site/"
task :site do
  ruby "-Ilib", "site/build.rb", "--out", "_site"
end

namespace :site do
  desc "Draw the pictures that links to the gallery's pieces show, site/cards/<id>.png, for the pieces whose picture is missing or older than their code (ALL=1: every piece; needs node and Chrome)"
  task :cards do
    ruby "-Ilib", "tools/cards.rb", *(ENV["ALL"] ? ["--all"] : [])
  end

  desc "Check since: in site/data/examples.yml: run every piece of the gallery with each released asobi (needs the version tags)"
  task :since do
    ruby "tools/since.rb"
  end

  desc "How far people get in the playground and with shared sketches, from the totals the site keeps (DAYS=7; asks Cloudflare with wrangler)"
  task :steps do
    ruby "tools/steps.rb"
  end

  desc "Build the website for opening _site/index.html straight from the disk (links keep .html)"
  task :local do
    ruby "-Ilib", "site/build.rb", "--out", "_site", "--file-links"
  end
end

# "Made with asobi" (site/data/community.yml): see the top of that file.
namespace :community do
  desc "Show the code of a playground link pasted on stdin (never seen by the shell), invisible characters made visible, with what Tripwire finds"
  task :read do
    ruby "-Ilib", "site/community.rb", "read"
  end

  desc "Make site/data/community/<id>.json for each piece whose picture is missing or stale, running it only inside macOS's sandbox (ALL=1: every piece)"
  task :make do
    ruby "-Ilib", "site/community.rb", "make", *(ENV["ALL"] ? ["--all"] : [])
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

desc "Canvas reels and the SVG of every still example and of every kind of node, and the Canvas reels of every moving and reacting one, to tmp/canvas/ (for test/web/pixels.mjs and test/canvas_check_test.rb)"
task :canvas_fixtures do
  ruby "-Ilib", "tools/canvas/fixtures.rb"
  ruby "-Ilib", "tools/canvas/moving.rb"
end

desc "Canvas painter against SVG: every reel of tmp/canvas at device scale 1 and 2 in headless Chrome, to tmp/pixels/report.html (needs node and Chrome; makes the fixtures when they are missing)"
task :pixels do
  Rake::Task[:canvas_fixtures].invoke unless File.exist?(File.join(__dir__, "tmp", "canvas", "summary.json"))
  sh "node", "test/web/pixels-corpus.mjs"
end

desc "Moving pictures: each Canvas reel of tmp/canvas/moving against Ruby's at(t), to tmp/pixels/moving/report.html (needs node and Chrome; makes the fixtures when they are missing)"
task :pixels_moving do
  Rake::Task[:canvas_fixtures].invoke unless File.exist?(File.join(__dir__, "tmp", "canvas", "moving.json"))
  sh "node", "test/web/pixels-corpus.mjs", "--moving"
end

namespace :site do
  desc "The site's first pictures against their Canvas reels: builds the site into tmp/site-pixels and compares each picture's inline SVG with paint.js at 0 s, to tmp/pixels/site/report.html (needs node and Chrome)"
  task :pixels do
    out = File.join(__dir__, "tmp", "site-pixels")
    rm_rf out
    sh({ "LANG" => "en_US.UTF-8" }, "ruby", "-Ilib", "site/build.rb", "--out", out)
    sh "node", "test/web/pixels-corpus.mjs", "--site", out
  end
end
