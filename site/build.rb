# frozen_string_literal: true

# Builds the asobi website (DESIGN.md section 11): the documentation pages in
# English and Japanese, and the in-browser playground.
#
#   ruby -Ilib site/build.rb [--out _site] [--data site/data]
#   rake site
#
# Standard library only. Every code example on the site is run here, with the
# real library, and the build fails if any of them does not work: the docs
# never show a picture that the code would not make.
#
# Optional keys in site/data/home.yml (besides the fixed schema), all used
# only by the home page and all safe to leave out:
#
#   stage: [neon_flower, aurora]   ids from examples.yml. After hero_code, the
#                                  home stage plays these in turn, each one's
#                                  code typed over the picture first. Pick
#                                  pieces on a dark background (the stage is
#                                  dark). Without it the hero just plays.
#   stage_lead:                    the one sentence under the tagline of the
#                                  stage. Without it the whole lead: is shown
#                                  there (lead: is also what machines read).
#   steps:                         "one word at a time": a piece built up step
#     - word: petal                by step. Each step's code is a complete
#       code: |                    sketch (run at build time like any other
#         show petal               example); `word` must be in words.yml and
#                                  is the word that step adds. Without it the
#                                  strip is left out.
#   gallery: [flower, aurora]      ids from examples.yml shown as a glimpse of
#                                  the gallery (default: the first three).
#   films:                         the films of the home page, newest first:
#     - id: play                   site/assets/<id>.mp4 and <id>-poster.png.
#       title: Play                One film per version of asobi. They share
#       version: "0.2"             one frame with a tab each, the newest in
#       seconds: 60                view and marked "New". The one with
#       size: [1280, 720]          `first: true` (what asobi is) also stands
#       date: "2026-11-23"         alone above them. To add a film: put its
#       description: {en:, ja:}    two files in site/assets and add an entry
#                                  at the top.
#
# site/data/community.yml (optional) holds "Made with asobi": pieces people
# sent, shown with their author's name under the official examples. Its
# schema and the steps to add a piece are at the top of that file. Their
# code never runs here (nor in the tests): each piece's picture comes from
# site/data/community/<id>.json, which `rake community:make` makes on a Mac
# by running the piece inside macOS's sandbox (site/community.rb). The build
# treats that file as data from a stranger: CommunityPictures (below) checks
# it with the same checkers the pages use, and stops at a missing, stale or
# wrong one.
#
# site/data/learn/SLUG/ (optional) is a tutorial at /learn/SLUG: en.md, ja.md
# and their pictures. What the Markdown may hold is at the top of
# site/article.rb.
#
# Decoration made by asobi itself (Decor below, drawn with the library at
# build time): the favicon, the registration mark on paper cards, the
# sketchbook grid behind the pages and the wave rule between sections.

require "erb"
require "yaml"
require "json"
require "digest"
require "fileutils"
require "optparse"
require "timeout"
require "open3"
require "rbconfig"
require "tmpdir"
require "ripper"
require "uri"

ENV["ASOBI_LIVE"] = "0"
$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "asobi"
require_relative "piece" # SESSION_SEED, REEL_BUDGET and the steps of one run (Piece)
require_relative "article" # the tutorials under /learn (Article)

module AsobiSite
  ROOT = File.expand_path("..", __dir__)
  SITE = __dir__
  LIB = File.join(ROOT, "lib")
  TEMPLATES = File.join(SITE, "templates")
  ASSETS = File.join(SITE, "assets")
  STAGE = File.join(SITE, "stage")
  PLAYGROUND = File.join(SITE, "playground")
  # The live view's browser files that the site uses too: one copy each, in
  # lib/asobi/web, written among the site's parts (see Builder#write_parts)
  # where its pages load them (the stage window's modules import each other by
  # relative paths, so the shared ones sit beside its own in stage/). Never a
  # second copy under site/.
  WEB = File.join(LIB, "asobi", "web")
  SHARED = {
    "player.js" => "player.js",
    "check.js" => "check.js",
    "paint.js" => "paint.js",
    "screen.js" => "screen.js",
    "tint.js" => "tint.js",
    "code.js" => "stage/code.js",
    "subtitles.js" => "stage/subtitles.js",
    "side.js" => "stage/side.js",
    "flat.js" => "stage/flat.js",
    "flat.css" => "stage/flat.css",
    "grain.js" => "stage/grain.js"
  }.freeze
  # The one script that is not a part: every page loads it first, under this
  # fixed name, and it opens the page again when a part does not come.
  AGAIN = "again.js"
  SITE_URL = "https://asobi.myura.me"
  RUBYGEMS_URL = "https://rubygems.org/gems/asobi"
  GITHUB_URL = "https://github.com/Hayato1031/asobi"
  # Every sketch of the repository; the site's gallery shows examples/*.rb.
  EXAMPLES_URL = "#{GITHUB_URL}/tree/main/examples"
  # GitHub's mark (Octicons, MIT), for the button at the top of every page.
  GITHUB_MARK = '<svg viewBox="0 0 16 16" width="16" height="16" fill="currentColor" aria-hidden="true"><path d="M8 0c4.42 0 8 3.58 8 8a8.013 8.013 0 0 1-5.45 7.59c-.4.08-.55-.17-.55-.38 0-.27.01-1.13.01-2.2 0-.75-.25-1.23-.54-1.48 1.78-.2 3.65-.88 3.65-3.95 0-.88-.31-1.59-.82-2.15.08-.2.36-1.02-.08-2.12 0 0-.67-.22-2.2.82-.64-.18-1.32-.27-2-.27-.68 0-1.36.09-2 .27-1.53-1.03-2.2-.82-2.2-.82-.44 1.1-.16 1.92-.08 2.12-.51.56-.82 1.28-.82 2.15 0 3.06 1.86 3.75 3.64 3.95-.23.2-.44.55-.51 1.07-.46.21-1.61.55-2.33-.66-.15-.24-.6-.83-1.23-.82-.67.01-.27.38.01.53.34.19.73.9.82 1.13.16.45.68 1.31 2.69.94 0 .67.01 1.3.01 1.49 0 .21-.15.45-.55.38A7.995 7.995 0 0 1 0 8c0-4.42 3.58-8 8-8Z"/></svg>'
  CONTACT_URLS = { en: "https://myura.me/en/contact/", ja: "https://myura.me/contact/" }.freeze
  # Where people send a piece for "Made with asobi" (site/data/community.yml):
  # the issue form .github/ISSUE_TEMPLATE/submit_art.yml, the same for both
  # languages. Its fields can be filled from the address by their ids
  # (piece-title, author, author-url, code, comment): the playground adds
  # "&code=" and the sketch.
  SUBMIT_ART_URL = "#{GITHUB_URL}/issues/new?template=submit_art.yml"
  # The tags a post to X starts with (the person posting can change them).
  SHARE_HASHTAGS = %w[asobi_gem ruby].freeze
  AUTHOR_NAME = "Hayato1031"
  AUTHOR_URL = "https://github.com/Hayato1031"
  SPONSORS_URL = "https://github.com/sponsors/#{AUTHOR_NAME}"
  # The same person under other names, for the structured data (no real name).
  AUTHOR_ALTERNATE_NAMES = ["myura", "みゅーら"].freeze
  AUTHOR_SAME_AS = ["https://github.com/Hayato1031", "https://x.com/lit_myura", "https://rubygems.org/profiles/Myura"].freeze
  AUTHOR = {
    "@type" => "Person", "name" => AUTHOR_NAME, "url" => AUTHOR_URL,
    "alternateName" => AUTHOR_ALTERNATE_NAMES, "sameAs" => AUTHOR_SAME_AS
  }.freeze
  SOFTWARE_KEYWORDS = "creative coding, generative art, live coding, SVG, Canvas, animation, Ruby, ruby.wasm, VJ, zero dependencies"
  # Must match required_ruby_version in asobi.gemspec (a test checks it).
  SOFTWARE_REQUIREMENTS = "Ruby >= 3.2"
  OG_IMAGE_URL = "#{SITE_URL}/assets/og-image.png"
  # The picture a link to a piece's own page shows (rake site:cards draws them,
  # tools/cards.rb): site/cards/<id>.png, on the site as cards/<id>.png.
  CARDS = File.join(SITE, "cards")
  # The two programs of the Sonic Pi page, in one file that also runs as it is
  # (AsobiSite.drums), and the page's words.
  DRUMS = File.join(ROOT, "examples", "reactions", "drums.rb")
  SONIC_PI_WORDS = File.join(SITE, "data", "sonic_pi.yml")
  # The MIDI page: its sketch (AsobiSite.ribbon), and its words.
  RIBBON = File.join(ROOT, "examples", "reactions", "ribbon.rb")
  MIDI_WORDS = File.join(SITE, "data", "midi.yml")
  # How to install Ruby and asobi: a part of the guide, of the Sonic Pi page and of the MIDI page.
  INSTALL_WORDS = File.join(SITE, "data", "install.yml")
  INSTALL_SYSTEMS = %w[mac windows linux].freeze # site.css and site.js know these names, too
  MARKER = ".asobi-site" # marks a directory this builder may wipe and rewrite
  # The one song the site ships (as assets/beat.wav): play "beat.wav" in an
  # example on the pages and in the playground plays this file. Its src in a
  # Reel is from the site's root; the page's script puts its root in front.
  SONG = File.join(ROOT, "examples", "reactions", "beat.wav")
  SONG_SRC = "assets/beat.wav"
  # The photo the site ships (as assets/marbles.jpg), and next to it a logo, the
  # site's own flower (assets/logo.svg, Decor): image "marbles.jpg" and image
  # "logo.svg" are for the examples, like the song (AsobiSite.images).
  PHOTO = File.join(ROOT, "examples", "reactions", "marbles.jpg")

  class BuildError < StandardError; end

  # The one external resource of the whole site: ruby.wasm for the
  # playground, from the jsDelivr CDN, at a pinned version.
  # Docs: https://github.com/ruby/ruby.wasm/blob/main/docs/cheat_sheet.md
  RUBY_WASM_VERSION = "2.10.1"
  RUBY_WASM_RUBY = "@ruby/4.0-wasm-wasi" # Ruby 4.0 with the standard library (json, Data)
  RUBY_WASM_API = "@ruby/wasm-wasi"
  RUBY_WASM = {
    "api" => "https://cdn.jsdelivr.net/npm/#{RUBY_WASM_API}@#{RUBY_WASM_VERSION}/dist/browser.umd.js",
    "wasm" => "https://cdn.jsdelivr.net/npm/#{RUBY_WASM_RUBY}@#{RUBY_WASM_VERSION}/dist/ruby+stdlib.wasm",
    # About that one file, unpacked: both change with the version.
    "bytes" => 32_555_374, # how far its download has come (view.js)
    # What the browser changes in it on its way in (patcher in ruby-engine.js):
    # the bytes from byte "at" on, as they are and as they become. As Ruby 4.0
    # starts, it asks for 256 MB for a cache that it also does without when it
    # does not get them (Init_default_shapes in its shape.c). In WebAssembly all
    # of it would really be taken, so here it asks for 0 bytes, which always
    # fails: the second of the two mmap(0, size, 3, 0x22, -1, 0) in there. (The
    # first, 144 bytes before it, is for the shapes themselves.)
    "patch" => { "at" => 6_126_286,
                 "was" => "41 00 20 03 41 03 41 22 41 7f 42 00 10 f6 4e",
                 "now" => "41 00 41 00 41 03 41 22 41 7f 42 00 10 f6 4e" }
  }.freeze
  # Cloudflare puts its Web Analytics script into the pages on the real
  # domain; it sends what it counts to cloudflareinsights.com.
  CLOUDFLARE_ANALYTICS = {
    "script" => "https://static.cloudflareinsights.com",
    "connect" => "https://cloudflareinsights.com"
  }.freeze

  LANGUAGES = { ja: "日本語", en: "English" }.freeze
  GROUPS = %w[shapes combine change color effect arrange to_art motion react show].freeze
  SONIC_PI = "integrations/sonic-pi"
  MIDI = "integrations/midi"
  PAGES = { "index" => :home, "guide" => :guide, "reference" => :reference,
            "examples" => :examples, "playground" => :playground, SONIC_PI => :sonic_pi, MIDI => :midi }.freeze
  NAV = %w[guide reference examples playground].freeze
  RUN_TIMEOUT = 60 # seconds for one example at build time
  # A motion's readout says its loop ("every 4s") up to this many seconds;
  # past it, only the time.
  LOOP_SHOWN = 60
  # The sliders (by(:slider, ...)) on the documentation pages. Their players
  # are mounted with controls: false (no buttons); with this flag the pages
  # get data-knobs and site.js mounts them with knobs: true as well, so a
  # picture that follows a slider shows that slider alone (stage 6, Q3 = A).
  # Off: no sliders there, and such a picture rests at 0 (the playground
  # still shows them).
  PAGE_KNOBS = true

  # Every word of the page chrome, in both languages.
  UI = {
    en: {
      site: "asobi", skip: "Skip to content", menu: "Site", menu_button: "Menu",
      index: "Home", guide: "Getting started", reference: "Reference", examples: "Examples", playground: "Playground",
      language: "Language",
      play_now: "Play now", install: "Install", open_in_playground: "Open in playground",
      see_also: "See also", in_this_step: "Words in this step", contents: "Contents", words: "Words",
      picture: "Picture", picture_of: "Picture: %s", code: "Code",
      copy_link: "Copy link", copied: "Link copied", copy_failed: "Copy the address from the address bar",
      share: "Share", post_on_x: "Post on X", share_text: "Made with asobi",
      send_art: "Send to Made with asobi", send_art_note: "GitHub",
      art_code_copied: "The code is long, so it was copied: paste it into Code on the form",
      art_code_copy_failed: "The code is too long for the form’s address: copy it from the editor and paste it into Code on the form",
      art_code_note: "# Your code was copied to the clipboard. Replace this line with it (paste).",
      save_svg: "Save SVG", save_html: "Save HTML", saved_svg: "Saved asobi.svg", saved_html: "Saved asobi.html",
      wait_to_save: "The motion is still being worked out. Try again in a moment.",
      save_failed: "Could not prepare the file to save.",
      loading_ruby: "Loading Ruby…", ruby_ready: "Ruby is ready", running: "running…",
      ruby_failed: "Ruby could not be loaded. Check the connection and reload the page.",
      effects_failed: "The screen effects could not be loaded. Reload the page to see them.",
      too_slow: "This sketch took more than %d seconds, so it was stopped. Is there a loop that never ends?",
      crashed: "Ruby stopped working while it ran this sketch, so it was started again. Change the code to try once more.",
      blocked: "This picture has something the playground does not draw, so it was not shown. The playground draws only what asobi's own words make.",
      editor_hint: "Edit the code; the picture follows. Tab inserts two spaces. Press Esc, then Tab, to leave the editor.",
      words_hint: "Each word opens its reference in a new tab.",
      reset: "Start again",
      reset_confirm: "Go back to the example? Undo brings your code back, as long as this page stays open.",
      undo: "Undo", undo_hint: "Undo (⌘Z or Ctrl+Z)",
      keep: "Keep beside",
      keep_hint: "Keeps this picture in the corner, moving, so you can change the code and compare the two.",
      beside_swap: "Swap: edit this one", beside_drop: "Remove this one",
      stage_window: "Stage window",
      stage_window_hint: "Opens a window that mirrors the code and the picture, to put on a projector.",
      choose_file: "Choose file",
      choose_file_hint: "Use a photo or a song from your computer: choose it here or drop it on the playground, and the code shows it " \
                        "with image \"…\" or plays it with play \"…\". The file stays in this browser tab; nothing is uploaded.",
      photo_ready: "%s is here now: write image \"%s\"",
      photo_reading: "Reading %s…",
      song_ready: "Playing %s (click the picture if you hear nothing)",
      file_kind: "%s can't be used here. Choose a picture (#{Asobi::ImageFile::KINDS.keys.join(" ")}) or a song (#{Asobi::Song::KINDS.keys.join(" ")}).",
      file_unread: "Could not read %s.",
      song_too_big: "%s is %s MB, too big to save inside the page (#{Asobi::Song::EMBED_LIMIT / 1024 / 1024} MB at most). " \
                    "Use a shorter or more compressed file.",
      remix: "Remix", remix_hint: "Opens this code in the playground, to change it. The link you were given stays as it is.",
      view_title: "A sketch made with asobi",
      view_description: "A picture written in a few lines of Ruby. Watch it here, then remix it in your browser.",
      view_crashed: "Ruby stopped working while it ran this sketch.",
      view_no_script: "This page needs JavaScript to draw the picture.",
      footer_playground: "Your sketch runs in your browser. To share it, use “Share” → “Copy link”.",
      footer_sponsor: "Sponsor asobi on GitHub",
      footer_license: "MIT License",
      watch_film: "Watch the film", film_info: "Short film · %d seconds · Music",
      films_label: "Films", film_version: "asobi %s",
      contribute: "Help improve asobi",
      issue_invitation: "Found a bug? Share a sketch or the steps that reproduce it. For a feature idea, tell us what you’d like to draw or animate. English and Japanese are both welcome.",
      pr_invitation: "Fixes, examples and documentation are welcome too. Fork the repository, make your changes and open a pull request to main.",
      report_bug: "Report a bug", suggest_feature: "Suggest a feature", fork_repo: "Fork on GitHub",
      contact: "Contact",
      contact_invitation: "For talks, events, press or private inquiries rather than a public issue, get in touch directly.",
      contact_form: "Contact form",
      sponsor_invitation: "Enjoy playing with asobi? ", sponsor_link: "Sponsor its development",
      edit_sketch: "Edit this sketch",
      sp_title: "%s - Ruby Creative Coding | asobi", sp_means: "Value",
      sp_same_colour: "Names in the same colour", sp_same_name: "Names that are the same", midi_plays: "What you play",
      install_on: "Your computer", step_see: "It worked if you see %s", step_trouble: "If it doesn't work",
      work_title: 'Example "%s" - Ruby Creative Coding | asobi',
      work_since: "asobi %s or newer", try_label: "Change this first", try_open: "Open this version", near_title: "Made in a similar way",
      work_description: "%s %d lines of Ruby. Change them in your browser, with nothing to install.",
      press_label: "Featured in", press_more: "Also featured in",
      groups: { "shapes" => "Shapes", "combine" => "Combine", "change" => "Change", "color" => "Colour",
                "effect" => "Effects", "arrange" => "Arrange", "to_art" => "Object to Art", "motion" => "Motion",
                "react" => "React and sound", "show" => "Show" },
      group_summaries: {
        "shapes" => "Built-in geometric and organic shapes, all centred at the origin with optional arguments, plus helpers that answer a colour (`hsl`) or a smoothly changing number (`noise`).",
        "combine" => "Layer, repeat, pick from, and line up pictures side by side or stacked (by their middles or their edges)—everything returns a single immutable picture.",
        "change" => "Translate, rotate, scale, and mirror pictures around the origin or a point you name (`around:`, `from:`), without mutating the original value.",
        "color" => "Apply solid fills, rotating multi-colour palettes, linear or radial gradients mixed in Oklab so their middles stay vivid, strokes, and opacity.",
        "effect" => "Add glow, Gaussian blur, blend modes, drop shadows, shape clipping masks, and mirrored kaleidoscopes.",
        "arrange" => "Distribute groups of pictures in rows and columns (lined up by an edge if you like), grids, rings, fans, spirals, or stable random scatter.",
        "to_art" => "Object to Art: convert numbers, strings, arrays, ranges, hashes, and your own Ruby classes into composable pictures; nested arrays and hashes become aligned tables.",
        "motion" => "Pure-function animations (`seconds -> art`) that loop seamlessly, count in seconds or in beats of a tempo (`bpm`), stagger `one_by_one`, and leave fading trails.",
        "react" => "Let a click, the pointer, a key, the microphone or a song turn a motion, and make notes and drum sounds as it does.",
        "show" => "Display live-reloading sketches in the browser (alone, beside their code, or in a stage window for a projector), export SVG or standalone HTML, and measure bounding boxes."
      },
      creative_coding: "Creative coding", chapters_count: "%02d chapters", pieces_count: "%02d pieces", groups_count: "%d groups",
      guide_lead: "From installing to Object to Art, immutable composition, and your own drawing classes—one small step at a time.",
      reference_lead: "Every word asobi knows. Each example runs; motions move.",
      examples_lead: "Finished pieces. Open any of them in the playground and change it.",
      community_label: "Community", community_title: "Made with asobi",
      more_examples_jump: "%d more on GitHub",
      more_examples_title: "%d more on GitHub",
      more_examples: "%{showcase} bigger pieces in [showcase](%{showcase_url}), and %{reactions} in [reactions](%{reactions_url}) that answer clicks, keys, sound, [MIDI](%{midi_url}) and [Sonic Pi](%{sonic_pi_url}).",
      more_examples_button: "See all %d sketches",
      stars: "stars",
      made_title: "Made something with asobi?",
      made: "I’d love to see it! If you’ve used it for a live show, an exhibition, an event, or a commercial project, even a quick [note about how you used it](%{contact}) would make my day. Commercial use is welcome. No prior permission is needed, and getting in touch is entirely optional.",
      community_lead: "Made something with asobi? Send it in. The pieces we pick are shown here, with your name.",
      submit_art: "Submit your art", community_by: "by %s",
      playground_title: "Playground",
      get_started: "Get started", play: "Play", copy: "Copy", copied_short: "Copied",
      show_code: "Code", now_playing: "Now playing", still: "still", reacts: "reacts", effects: "effects", saving_svg: "Drawing the SVG...",
      every: "every %ss", frames: "%d frames", stage_label: "A piece playing, with its code",
      philosophy: "What asobi believes",
      articles_label: "Written by the author", written_in_en: "in English", written_in_ja: "in Japanese",
      cycle_label: "Object ⇄ Art",
      cycle_title: "The two-way loop",
      cycle_lead: "Unlike imperative canvas tools, asobi turns Ruby values into pictures and returns every picture as an immutable Ruby object.",
      conversions_title: "What every Ruby object becomes with to_art",
      one_word: "One word at a time",
      one_word_lead: "Start from a plain Ruby array with `to_art`, then chain one word at a time into a glowing loop.",
      step: "step", gallery_glimpse: "From the gallery", all_examples: "All examples",
      reference_way: "Every word, one page", reference_way_lead: "%d words in %d groups. Each one with a picture that runs.",
      compare_label: "Architecture",
      compare_title: "Object ⇄ Art vs. procedural canvas",
      compare_lead: "How immutable art objects differ from setup / draw canvas commands.",
      compare_aspect: "Dimension",
      compare_asobi: "asobi (Object ⇄ Art)",
      compare_canvas: "Canvas libraries (setup / draw)",
      faq_label: "FAQ",
      faq_title: "Questions & answers",
      faq_lead: "Core concepts, dependencies, output formats, and differences from p5.js, Processing, and Ruby 2D.",
      words_count: ->(n) { n == 1 ? "1 word" : "#{n} words" }, on_this_page: "On this page", file: "play.rb", words_jump: "Words",
      skip_editor: "Skip to the picture",
      groups_jump: "Groups",
      next_steps: "Keep exploring", tutorials: "Tutorials", more_tutorials: "More tutorials",
      tutorials_lead: "Make one thing from beginning to end.",
      seo_titles: {
        "index" => "asobi — Object to Art. Art to Object. | Ruby Creative Coding",
        "guide" => "Getting started — Object to Art in %d chapters | asobi",
        "reference" => "Reference (%d words) — asobi Ruby Creative Coding API",
        "examples" => "Examples (%d sketches) — Ruby Creative Coding | asobi",
        "playground" => "Playground (ruby.wasm) — Live Ruby Art Editor | asobi"
      },
      seo_descriptions: {
        "index" => "A zero-dependency Ruby creative coding gem. Turn numbers, arrays and your own classes into art and loops with to_art, drawn live on Canvas, and compose them as immutable objects.",
        "guide" => "Learn Ruby creative coding with asobi in %d chapters: live reload, shapes, colour, to_art, motion in beats, sound, glow, kaleidoscopes and custom classes.",
        "reference" => "The full asobi API: %d words in %d groups with live Canvas examples — shapes, combine, change, colour, effects, arrange, to_art, motion, react and sound, show.",
        "examples" => "%d interactive Ruby creative coding examples built with asobi: custom classes with to_art, solar orbits, Fibonacci stars, aurora and paper cut-outs.",
        "playground" => "Write and run asobi Ruby sketches directly in your browser using ruby.wasm. Convert objects with to_art, animate loops on Canvas, and share creations via URL."
      }
    },
    ja: {
      site: "asobi", skip: "本文へ移動", menu: "サイト", menu_button: "メニュー",
      index: "トップ", guide: "はじめかた", reference: "リファレンス", examples: "見本集", playground: "遊び場",
      language: "表示言語",
      play_now: "遊んでみる", install: "インストール", open_in_playground: "遊び場で開く",
      see_also: "関連", in_this_step: "このステップの言葉", contents: "目次", words: "言葉",
      picture: "絵", picture_of: "絵：%s", code: "コード",
      copy_link: "リンクをコピー", copied: "リンクをコピーしました", copy_failed: "アドレスバーから URL をコピーしてください",
      share: "共有", post_on_x: "X に投稿", share_text: "asobi で作りました",
      send_art: "みんなの作品に送る", send_art_note: "GitHub",
      art_code_copied: "コードが長いのでコピーしました。フォームの「コード」に貼ってください",
      art_code_copy_failed: "コードが長く、フォームのアドレスに入りません。エディタからコピーして、フォームの「コード」に貼ってください",
      art_code_note: "# コードをクリップボードにコピーしました。この行を消して貼り付けてください。",
      save_svg: "SVG を保存", save_html: "HTML を保存", saved_svg: "asobi.svg を保存しました", saved_html: "asobi.html を保存しました",
      wait_to_save: "動きを用意しているところです。少し待ってからもう一度どうぞ。",
      save_failed: "保存用のファイルを用意できませんでした。",
      loading_ruby: "Ruby を読み込み中…", ruby_ready: "Ruby の準備ができました", running: "実行中…",
      ruby_failed: "Ruby を読み込めませんでした。通信を確かめて、ページを読み込み直してください。",
      effects_failed: "画面の効果を読み込めませんでした。ページを読み込み直すと見えます。",
      too_slow: "%d 秒以上かかったので止めました。終わらないくり返しがないか確かめてください。",
      crashed: "このスケッチの実行中に Ruby が止まってしまったので、起動し直しました。コードを書き換えると、もう一度動かします。",
      blocked: "この絵には playground が描かないものが入っているので、表示しませんでした。playground が描くのは、asobi の言葉で作った絵だけです。",
      editor_hint: "コードを書き換えると絵が変わります。Tab で空白2つ。エディタから出るには Esc のあと Tab。",
      words_hint: "言葉を選ぶと、そのリファレンスが新しいタブで開きます。",
      reset: "最初に戻す",
      reset_confirm: "見本に戻しますか？ 書いたコードは、このページを開いている間なら「元に戻す」で取り戻せます。",
      undo: "元に戻す", undo_hint: "元に戻す（⌘Z か Ctrl+Z）",
      keep: "この絵を残す",
      keep_hint: "この絵を隅に残します。残した絵も動いたままなので、コードを書き換えながら見比べられます。",
      beside_swap: "大きい絵と入れ替えて、こっちを編集", beside_drop: "この絵を消す",
      stage_window: "別ウィンドウ",
      stage_window_hint: "コードと絵をそのまま映すウィンドウを開きます。プロジェクター用です。",
      choose_file: "ファイルを選ぶ",
      choose_file_hint: "パソコンにある写真や曲を使います。ここで選ぶか遊び場にドロップすると、写真はコードの image \"…\" で出て、" \
                        "曲は play \"…\" で流れます。ファイルはこのタブの中だけで使い、アップロードはしません。",
      photo_ready: "%s を使えます。コードに image \"%s\" と書いてください",
      photo_reading: "%s を読み込み中…",
      song_ready: "%s を流します（聞こえないときは絵をクリックしてください）",
      file_kind: "%s は使えません。写真（#{Asobi::ImageFile::KINDS.keys.join(" ")}）か曲（#{Asobi::Song::KINDS.keys.join(" ")}）を選んでください。",
      file_unread: "%s を読み込めませんでした。",
      song_too_big: "%s は %s MB あり、ページに入れて保存するには大きすぎます（#{Asobi::Song::EMBED_LIMIT / 1024 / 1024} MB まで）。" \
                    "短いファイルか、もっと圧縮したファイルにしてください。",
      remix: "Remix", remix_hint: "このコードを遊び場で開いて、書き換えます。受け取ったリンクはそのまま残ります。",
      view_title: "asobi で作った作品",
      view_description: "数行の Ruby で描いた絵です。ここで見て、そのままブラウザで書き換えて遊べます。",
      view_crashed: "このスケッチの実行中に Ruby が止まってしまいました。",
      view_no_script: "絵を描くには JavaScript が必要です。",
      footer_playground: "スケッチはブラウザで動きます。「共有」→「リンクをコピー」で人に渡せます。",
      footer_sponsor: "GitHub Sponsors で asobi の開発を応援する",
      footer_license: "MIT ライセンス",
      watch_film: "紹介映像を見る", film_info: "紹介映像 · %d秒 · 音楽あり",
      films_label: "Films", film_version: "asobi %s",
      contribute: "asobi の改善に参加する",
      issue_invitation: "不具合を見つけたら、再現できるスケッチや手順を教えてください。機能の提案は「こんな絵を描きたい」「こんな動きを作りたい」からどうぞ。日本語・英語どちらも歓迎です。",
      pr_invitation: "コードの修正、作例の追加、ドキュメントの改善も歓迎します。リポジトリをフォークして変更を加え、main 宛てにプルリクエストを送ってください。",
      report_bug: "不具合を報告する", suggest_feature: "機能を提案する", fork_repo: "GitHub でフォークする",
      contact: "お問い合わせ",
      contact_invitation: "公開の Issue には書きにくい登壇・取材・イベントのご依頼や個人的なご連絡は、フォームから直接お送りください。",
      contact_form: "お問い合わせフォーム",
      sponsor_invitation: "asobi で遊ぶのが楽しかったら、", sponsor_link: "開発を応援する",
      edit_sketch: "この作品を編集",
      sp_title: "%s - Ruby クリエイティブコーディング | asobi", sp_means: "送るもの",
      sp_same_colour: "同じ色の名前", sp_same_name: "同じ名前", midi_plays: "動かすもの",
      install_on: "お使いのパソコン", step_see: "%s と出たら成功", step_trouble: "うまくいかないとき",
      work_title: 'Example "%s" - Ruby クリエイティブコーディング | asobi',
      work_since: "asobi %s から", try_label: "まず、ここを変える", try_open: "変えた絵を開く", near_title: "似た作り方の作品",
      work_description: "%sRuby %d行。インストールなしで、ブラウザですぐ書き換えて遊べます。",
      press_label: "紹介されたところ", press_more: "ほかの紹介",
      groups: { "shapes" => "形", "combine" => "合わせる", "change" => "変える", "color" => "色",
                "effect" => "効果", "arrange" => "並べる", "to_art" => "Object to Art（オブジェクトを絵に）", "motion" => "動き",
                "react" => "反応と音", "show" => "画面に出す" },
      group_summaries: {
        "shapes" => "原点を中心にした基本図形。数字はすべて省略できます。色を返す `hsl` と、なめらかに変わる数を返す `noise` もここにあります。",
        "combine" => "絵を重ねる・横に並べる・縦に積む・増やす・一部を選ぶ（真ん中でも辺でもそろえられます）。組み合わせた結果も1枚の不変の絵です。",
        "change" => "元の絵を変えずに、移動・回転・拡大縮小・左右や上下の反転をした新しい絵を返します。基準は原点か、名前で選んだ点（`around:`・`from:`）です。",
        "color" => "単色塗り・交互配色・線形や放射グラデーション（Oklab で混ぜるので途中も鮮やか）・輪郭線・透明度を指定します。",
        "effect" => "発光（glow）、ぼかし、ブレンドモード、影、形の窓での切り抜き、鏡で映し合う万華鏡を足します。",
        "arrange" => "増やした絵を一列・縦（辺でそろえることもできます）・格子・輪・扇・らせん・安定したランダム配置に並べます。",
        "to_art" => "Object to Art：数値・文字列・配列・範囲・ハッシュや自作クラスを絵に変換します。配列の配列とハッシュは、列のそろった表になります。",
        "motion" => "時刻（秒）から絵を返す純粋関数としてループアニメーションを作り、秒でもテンポの拍（`bpm`）でも長さを書け、時間差や残像を加えます。",
        "react" => "クリック・マウスの位置・キー・マイク・曲で動きを進め、そのときに音階や太鼓の音を鳴らします。",
        "show" => "ブラウザへのライブ表示（絵だけ、コードと並べて、プロジェクター用の別ウィンドウ）・SVG や単体 HTML への保存・外接サイズ計測を行います。"
      },
      creative_coding: "クリエイティブコーディング", chapters_count: "全%d章", pieces_count: "全%d作品", groups_count: "%dグループ",
      guide_lead: "インストールから Object to Art、不変オブジェクトの合成、自作クラスの描画まで。一歩ずつ。",
      reference_lead: "asobi が知っているすべての言葉。どの例も実際に動き、動きの例は動いて見えます。",
      examples_lead: "完成した作品。どれも遊び場で開いて書き換えられます。",
      community_label: "Community", community_title: "みんなの作品",
      more_examples_jump: "GitHub にあと%d作",
      more_examples_title: "GitHub に、あと%d作あります",
      more_examples: "大きな作品の [showcase](%{showcase_url}) が%{showcase}作、クリックやキー、音、[MIDI](%{midi_url})、[Sonic Pi](%{sonic_pi_url}) に反応する [reactions](%{reactions_url}) が%{reactions}作です。",
      more_examples_button: "全%d作を見る",
      stars: "スター",
      made_title: "asobiで何か作ったら、ぜひ見せてください！",
      made: "特にライブや展示、イベント、お仕事で使っていただけたら、どんな場所でどんなふうに遊んでもらえたのか、ひとことでも[教えてもらえると](%{contact})とても嬉しいです。商用利用も歓迎です。事前の許可は不要で、ご連絡は任意です。",
      community_lead: "asobi で作った作品を送ってください。選んだ作品を、お名前つきでここに載せます。",
      submit_art: "作品を送る", community_by: "作：%s",
      playground_title: "遊び場",
      get_started: "はじめる", play: "遊ぶ", copy: "コピー", copied_short: "コピーしました",
      show_code: "コード", now_playing: "再生中", still: "静止画", reacts: "反応する", effects: "効果", saving_svg: "SVG を描いています…",
      every: "%s秒で1周", frames: "%dコマ", stage_label: "作品とそのコード",
      philosophy: "asobi の考え",
      articles_label: "作者が書いた記事", written_in_en: "英語", written_in_ja: "日本語",
      cycle_label: "Object ⇄ Art",
      cycle_title: "オブジェクトと絵の往復",
      cycle_lead: "キャンバスへ命令して終わる描画ツールとは異なり、asobi は Ruby の値を絵に変え、返ってきた絵も不変の Ruby オブジェクトとして扱えます。",
      conversions_title: "to_art で Ruby の各オブジェクトが何になるか",
      one_word: "言葉をひとつずつ",
      one_word_lead: "Ruby の配列を `to_art` で絵にするところから始めて、1語ずつメソッドを足していきます。",
      step: "ステップ", gallery_glimpse: "見本集から", all_examples: "見本集をすべて見る",
      reference_way: "すべての言葉を1ページに", reference_way_lead: "%d の言葉、%d のまとまり。どれにも動く絵が付いています。",
      compare_label: "設計比較",
      compare_title: "Object ⇄ Art と手続き型キャンバスの違い",
      compare_lead: "不変の絵オブジェクトと、`setup` / `draw` のキャンバス命令との構造的な違い。",
      compare_aspect: "比較軸",
      compare_asobi: "asobi（Object ⇄ Art）",
      compare_canvas: "従来のキャンバス型（setup / draw）",
      faq_label: "FAQ",
      faq_title: "よくある質問",
      faq_lead: "設計思想、依存関係、出力形式、p5.js や Processing・Ruby 2D との違いについて。",
      words_count: "%d語", on_this_page: "このページ", file: "play.rb", words_jump: "言葉",
      skip_editor: "絵へ移動",
      groups_jump: "グループ一覧",
      next_steps: "さらに学ぶ", tutorials: "チュートリアル", more_tutorials: "ほかのチュートリアル",
      tutorials_lead: "作品をひとつ、最初から最後まで作ります。",
      seo_titles: {
        "index" => "asobi — Object to Art. Art to Object. | Ruby クリエイティブコーディング",
        "guide" => "はじめかた — 全%d章で学ぶ Object to Art | asobi",
        "reference" => "リファレンス（全%d語）— asobi Ruby API ドキュメント",
        "examples" => "見本集（全%d作品）— Ruby クリエイティブコーディング作例 | asobi",
        "playground" => "ブラウザ遊び場 (ruby.wasm) — インストール不要エディタ | asobi"
      },
      seo_descriptions: {
        "index" => "asobi（遊び）は Ruby 3.2 以上だけで動くクリエイティブコーディング用 gem。数値・配列・自作クラスを to_art で静止画やループアニメーションに変換して Canvas にその場で描き、不変のオブジェクトとして自在に合成できます。",
        "guide" => "Ruby クリエイティブコーディング gem「asobi」の入門ガイド（全%d章）。インストールとライブ表示から、図形、to_art による変換、秒や拍で書くループアニメーション、クリックや音への反応、発光や万華鏡のエフェクト、自作クラスの描画まで学べます。",
        "reference" => "asobi の全%d語（%dグループ）を Canvas で動く作例付きで網羅した API リファレンス。形・合わせる・変える・色・効果・並べる・to_art・動き・反応と音・画面に出すを収録。",
        "examples" => "asobi で作成した全%d作品のクリエイティブコーディング作例集。自作クラス Planet の to_art やフィボナッチの星、オーロラ、切り絵のコードをブラウザの遊び場で試せます。",
        "playground" => "インストール不要で ruby.wasm 上で動く asobi のブラウザ遊び場。Ruby のオブジェクトを to_art で絵やアニメーションに変え、URL で作品をそのまま共有できます。"
      }
    }
  }.freeze

  PLAY_TIMEOUT = 15 # seconds before the playground gives up on a sketch
  # Making every frame of a motion can take longer than running the sketch
  # (its preview is already on screen by then), so that step has more time.
  # It is made in slices, each followed by a "still working" message; the
  # playground stops it only when nothing comes for this long.
  PLAY_WHOLE_TIMEOUT = 60

  module_function

  # ---- small helpers ------------------------------------------------------

  def h(text) = ERB::Util.html_escape(text.to_s)

  # A short glimpse of a value from the data, for an error message: a
  # string's first 60 characters (inspect shows what is invisible), a
  # number as it is, anything bigger only by its kind (never the whole of it).
  def glimpse(value)
    case value
    when String then value.length > 60 ? "#{value[0, 60].inspect}..." : value.inspect
    when Integer, Float, true, false, nil then value.inspect[0, 60]
    when Hash then "a map"
    when Array then "a list"
    else "a #{value.class}"
    end
  end

  # Asobi::VERSION, which the site writes into its pages (escaped), its
  # Markdown, a Ruby comment and a JavaScript comment: only a plain version
  # (1.2.3, 1.2.3.pre1), or the build stops.
  def version
    v = Asobi::VERSION
    return v if v.is_a?(String) && v.match?(/\A\d+\.\d+\.\d+(?:\.[0-9A-Za-z]+)*\z/)

    raise BuildError, "Asobi::VERSION is #{glimpse(v)}, not a plain version like 1.2.3 or 1.2.3.pre1; fix lib/asobi/version.rb"
  end

  # An address someone else gave (a community piece's author_url): https,
  # with a host, without a user part ("https://github.com:x@evil.example/"
  # goes to evil.example), printable ASCII only (no space of any kind) and
  # at most Content::URL_LIMIT characters.
  def https_url?(url)
    return false unless url.is_a?(String) && url.length <= Content::URL_LIMIT && url.match?(/\A[\x21-\x7e]+\z/)

    uri = URI.parse(url)
    uri.is_a?(URI::HTTPS) && !uri.host.to_s.empty? && uri.userinfo.nil?
  rescue URI::Error
    false
  end

  # ---- Markdown for text someone else wrote -----------------------------------

  # The ASCII marks Markdown may read as syntax (emphasis, code, links and
  # images, HTML and entities, headings, lists, quotes, tables, autolinks):
  # a backslash in front of each makes it plain text (CommonMark allows one
  # before any ASCII punctuation). Line breaks become spaces, so the text
  # stays one paragraph and no line of it starts a block of its own.
  MARKDOWN_MARKS = /[\\`*_{}\[\]()<>#+\-.!|~&:]/

  def markdown_text(text) = text.to_s.gsub(MARKDOWN_MARKS) { "\\#{_1}" }.gsub(/[ \t]*\n\s*/, " ")

  # An address for inside a Markdown link's (...): everything but the plain
  # characters of a URL is %-encoded, so no ")", "<", ">", space or
  # backslash can end it or start something else.
  def markdown_url(url) = url.to_s.gsub(%r{[^A-Za-z0-9\-._~:/?#@!$&'*+,;=%]}) { format("%%%02X", _1.ord) }

  # A fence for +code+ in Markdown: more backticks than the longest run of
  # them inside it (at least three), so the code cannot close it.
  def markdown_fence(code) = "`" * [3, code.to_s.scan(/`+/).map(&:size).max.to_i + 1].max

  def page_url(page, lang)
    "#{SITE_URL}#{page_path(page, lang)}"
  end

  # The page of one piece of the gallery: "examples/kaleidoscope-lace".
  def work_page(id) = "examples/#{id.tr("_", "-")}"

  # The clean path of a page ("/", "/guide", "/ja/", "/ja/guide").
  def page_path(page, lang)
    directory = lang == :en ? "/" : "/#{lang}/"
    "#{directory}#{page unless page == "index"}"
  end

  # The path of a page's Markdown twin ("/index.md", "/ja/guide.md").
  def markdown_path(page, lang) = "#{lang == :en ? "/" : "/#{lang}/"}#{page}.md"

  # Every Markdown file a build with these +pages+ writes, as a URL path: the
  # page twins of both languages and the agent skill. _headers has one rule per
  # entry.
  def markdown_paths(pages)
    LANGUAGES.keys.product(pages).map { |lang, page| markdown_path(page, lang) } +
      ["/.well-known/agent-skills/asobi/SKILL.md"]
  end

  # How many sketches examples/ has, counted from the files, so the pages never
  # say an old number: the ones in the gallery (examples/*.rb), the two folders
  # that are only on GitHub, both together (more), and all.
  def sketches
    @sketches ||= begin
      count = ->(*path) { Dir.glob(File.join(ROOT, "examples", *path, "*.rb")).size }
      showcase = count["showcase"]
      reactions = count["reactions"]
      { showcase:, reactions:, more: showcase + reactions, all: count[] + showcase + reactions }.freeze
    end
  end

  # What is only on GitHub, and the invitation to tell how asobi was used, as
  # Markdown (the pages turn the links into HTML: PageView#links).
  def more_examples(lang, sonic_pi_url: page_url(SONIC_PI, lang), midi_url: page_url(MIDI, lang))
    format(UI.fetch(lang)[:more_examples], **sketches.slice(:showcase, :reactions),
           sonic_pi_url:, midi_url:, showcase_url: "#{EXAMPLES_URL}/showcase", reactions_url: "#{EXAMPLES_URL}/reactions")
  end

  def made_text(lang) = format(UI.fetch(lang)[:made], contact: CONTACT_URLS.fetch(lang))

  # Finished pieces (the gallery, the home page, the playground) show the
  # require line, so they can be copied into a file and run as they are.
  def display_code(code) = code.start_with?("require") ? code : "require \"asobi\"\n\n#{code}"

  # The two halves of examples/reactions/drums.rb: the sketch without its
  # comment, and the Sonic Pi code that the comment holds (set in by three spaces).
  def drums
    @drums ||= begin
      note, art = File.readlines(DRUMS, encoding: "UTF-8").partition { _1.start_with?("#") }
      sound = note.drop_while { !_1.start_with?("#   ") }.map { _1.delete_prefix("#").delete_prefix("   ") }
      { art: art.join.gsub(/\n{3,}/, "\n\n"), sound: sound.join }.freeze
    end
  end

  # The sketch of the MIDI page: examples/reactions/ribbon.rb without the comment at its top.
  def ribbon
    @ribbon ||= File.read(RIBBON, encoding: "UTF-8").sub(/^#.*?\n\n/m, "").freeze
  end

  # The programs that a step of these pages may show (`code:` in their words), and where each goes:
  # the file to save it as, or Sonic Pi. "art" and "sound" are the drums'; "tempo_..." and
  # "back_..." are the Sonic Pi page's own, in its words.
  PROGRAMS = { "art" => "drums.rb", "sound" => "Sonic Pi", "tempo_art" => "tempo.rb", "tempo_sound" => "Sonic Pi",
               "back_art" => "steps.rb", "back_sound" => "Sonic Pi", "ribbon" => "ribbon.rb" }.freeze

  def program(name)
    return ribbon if name == "ribbon"

    part, half = name.split("_")
    half ? sonic_pi_words.dig(part, "programs", half) : drums[name.to_sym]
  end

  # The words of the Sonic Pi page, of the MIDI page, and of the install steps.
  def sonic_pi_words = @sonic_pi_words ||= read_steps(SONIC_PI_WORDS, %w[connect tempo back perform])
  def midi_words = @midi_words ||= read_steps(MIDI_WORDS, %w[knobs clock])

  def read_steps(file, parts)
    read_words(file).tap { |words| parts.each { check_steps(words.dig(_1, "steps"), "site/data/#{File.basename(file)}, #{_1}") } }
  end

  def install_words = @install_words ||= check_install(read_words(INSTALL_WORDS))

  # The steps of +system+ (an entry of install_words) for a page: the ones for every page, and
  # the ones that are for +only+ this page. Its trouble, too.
  def install_steps(system, only) = system["steps"].select { [nil, only].include?(_1["only"]) }
  def install_trouble(system, only) = system["trouble"].select { [nil, only].include?(_1["only"]) }

  # A file of words, every { "en" =>, "ja" => } in it as { en:, ja: }.
  def read_words(file)
    here = "site/data/#{File.basename(file)}"
    both_languages(YAML.safe_load(File.read(file, encoding: "UTF-8")), here)
  rescue Psych::Exception => e
    raise BuildError, "#{here}: not valid YAML: #{e.message}"
  end

  def both_languages(value, here)
    case value
    when Array then value.each_with_index.map { |item, i| both_languages(item, "#{here}, #{i + 1}") }
    when Hash
      return value.to_h { |key, item| [key, both_languages(item, "#{here}, #{key}")] } unless value.key?("en") || value.key?("ja")
      return { en: value["en"], ja: value["ja"] } if value.size == 2 && value.values.all? { _1.is_a?(String) && !_1.strip.empty? }

      raise BuildError, "#{here}: should have both en: and ja:, each a text"
    else value
    end
  end

  # What the entries of the steps may hold (site/data/install.yml says what each is for): each kind
  # by its name in an error.
  WORD_KINDS = {
    text: ["a text", ->(v) { v.is_a?(String) && !v.strip.empty? }],
    words: ["a text in both languages", ->(v) { v.is_a?(Hash) && v.key?(:en) }],
    either: ["a text, or one in both languages", ->(v) { v.is_a?(Hash) ? v.key?(:en) : v.is_a?(String) }],
    list: ["a list with something in it", ->(v) { v.is_a?(Array) && !v.empty? }],
    id: ["lowercase letters and underscores", ->(v) { v.is_a?(String) && v.match?(/\A[a-z_]+\z/) }],
    page: ["sonic_pi", ->(v) { v == "sonic_pi" }],
    program: ["one of #{PROGRAMS.keys.join(", ")}", ->(v) { PROGRAMS.key?(v) }]
  }.freeze
  STEP_NEEDS = { "id" => :id, "title" => :words, "text" => :words }.freeze
  STEP_MAY = { "command" => :text, "code" => :program, "after" => :words, "see" => :text, "done" => :words, "note" => :words,
               "trouble" => :list, "only" => :page }.freeze

  # Has +entry+ all that it +needs+, and nothing else than that and what it +may+ have?
  def check_words(entry, at, needs, may = {})
    raise BuildError, "#{at}: should be a map of keys, got #{glimpse(entry)}" unless entry.is_a?(Hash)
    (needs.keys - entry.keys).each { raise BuildError, "#{at}: missing required key \"#{_1}\"" }
    entry.each do |key, value|
      name, right = WORD_KINDS[needs[key] || may[key]] || raise(BuildError, "#{at}: unknown key #{glimpse(key)}")
      raise BuildError, "#{at}, #{key}: should be #{name}, got #{glimpse(value)}" unless right.(value)
    end
  end

  def check_steps(steps, at)
    steps.each.with_index(1) do |step, i|
      check_words(step, "#{at}, step #{i}", STEP_NEEDS, STEP_MAY)
      check_trouble(step["trouble"] || [], "#{at}, step #{i}")
    end
    raise BuildError, "#{at}, steps: two have the same id" if steps.uniq { _1["id"] } != steps
  end

  def check_trouble(list, at)
    list.each.with_index(1) { |trouble, i| check_words(trouble, "#{at}, trouble #{i}", { "says" => :either, "fix" => :words }, { "only" => :page }) }
  end

  # The words of site/data/install.yml (read_words), when every entry has what it needs and nothing else.
  def check_install(words)
    here = "site/data/install.yml"
    check_words(words, here, { "lead" => :words, "systems" => :list })
    words["systems"].each_with_index do |system, i|
      check_words(system, "#{here}, system #{i + 1}", { "id" => :id, "name" => :text, "steps" => :list, "trouble" => :list })
      check_steps(system["steps"], "#{here}, #{system["id"]}")
      check_trouble(system["trouble"], "#{here}, #{system["id"]}")
    end
    ids = words["systems"].map { _1["id"] }
    raise BuildError, "#{here}, systems: should be #{INSTALL_SYSTEMS.join(", ")}, got #{ids.join(", ")}" unless ids == INSTALL_SYSTEMS
    words
  end

  # The playground link's fragment: base64url (no padding) of the UTF-8 code.
  def encode_code(code) = [code.to_s.encode(Encoding::UTF_8)].pack("m0").tr("+/", "-_").delete("=")

  def decode_code(text)
    s = text.to_s.tr("-_", "+/")
    s += "=" * ((4 - s.length % 4) % 4)
    s.unpack1("m0").force_encoding(Encoding::UTF_8)
  end

  # What a link has after "&set=": how a sketch's sliders and switches are
  # (the form is in site/assets/code-url.js).
  def encode_set(set) = encode_code(JSON.generate(set))

  # Is +set+ such settings, with something in them: { "s" => { slider => 0 to 1 },
  # "k" => [keys switched on], "p" => [pads clicked on] }?
  def settings?(set)
    return false unless set.is_a?(Hash) && !set.empty? && (set.keys - %w[s k p]).empty?

    sliders, keys, pads = set.fetch("s", {}), set.fetch("k", []), set.fetch("p", [])
    sliders.is_a?(Hash) && sliders.all? { |name, v| name.is_a?(String) && (v.is_a?(Integer) || v.is_a?(Float)) && v.between?(0, 1) } &&
      keys.is_a?(Array) && keys.all?(String) && pads.is_a?(Array) && pads.all? { _1.is_a?(Integer) && _1 >= 0 }
  end

  # The id of the site's song (the same as play gives it: Asobi::Song).
  def song_id = @song_id ||= Digest::SHA256.file(SONG).hexdigest[0, 12]

  # The files of the pictures the site ships: name => bytes. The examples run
  # next to them.
  def image_files = @image_files ||= { "marbles.jpg" => File.binread(PHOTO), "logo.svg" => Decor.logo }.freeze

  # The same as image sees them (Asobi::ImageFile), by name. What the site
  # serves is their copies, as everywhere, and their src in a Reel is from the
  # site's root.
  def images
    @images ||= image_files.to_h { |name, bytes| [name, Asobi::ImageFile.read(bytes, name:).with(src: "assets/#{name}")] }.freeze
  end

  # For an error: image "marbles.jpg" or image "logo.svg".
  def images_to_write = images.keys.map { "image #{_1.inspect}" }.join(" or ")

  # FNV-1a (32 bit) of the UTF-8 bytes: names a reel file. The playground
  # computes the same in JavaScript to find a pre-rendered picture.
  def code_key(code)
    hash = 0x811c9dc5
    code.to_s.encode(Encoding::UTF_8).each_byte { |b| hash = ((hash ^ b) * 0x01000193) & 0xffffffff }
    format("r%08x", hash)
  end

  # A stable anchor for a word: the word itself when it is a plain name, the
  # name alone for a keyword of show ("crt:" -> "crt"), otherwise a
  # spelled-out version ("+" -> "op-plus"). Two words never share one
  # (Content#check_words).
  def anchor(word)
    w = word.to_s
    return w if w.match?(/\A[a-z_][a-z0-9_]*\z/)
    return w.chomp(":") if w.match?(/\A[a-z_][a-z0-9_]*:\z/)

    names = { "+" => "plus", "*" => "times", "?" => "-q", "!" => "-bang", "=" => "-eq", "-" => "minus",
              "/" => "slash", "|" => "bar", "<" => "lt", ">" => "gt", "[" => "at", "]" => "" }
    "op-" + w.chars.map { |c| c.match?(/[a-z0-9_]/i) ? c : names.fetch(c, "x") }.join
  end

  # ---- Ruby tinting ---------------------------------------------------------

  KEYWORDS = %w[def end do if elsif else unless while until case when then class module return yield
                begin rescue ensure self nil true false and or not in break next super loop lambda proc].freeze

  # Ruby code as HTML with <span class="t-..."> around comments (c), strings
  # (s), symbols and keyword labels (y), numbers (n), keywords (k),
  # constants (t) and asobi words (w; +fresh+ ones also get t-new). The text
  # stays exactly the code, so copying it copies the code.
  def highlight(code, words = [], fresh: [])
    require "strscan"
    scan = StringScanner.new(code.to_s)
    out = +""
    prev = ""
    tag = ->(cls, text) { out << %(<span class="#{cls}">#{h(text)}</span>) }
    until scan.eos?
      if scan.scan(/#[^\n]*/)
        tag.("t-c", scan.matched)
      elsif scan.scan(/"(?:\\.|[^"\\\n])*"?|'(?:\\.|[^'\\\n])*'?/)
        tag.("t-s", scan.matched)
      elsif !prev.match?(/[\w:\])]/) && scan.scan(/:[A-Za-z_]\w*[?!]?/)
        tag.("t-y", scan.matched)
      elsif scan.scan(/[A-Za-z_]\w*[?!]?:(?!:)/)
        tag.("t-y", scan.matched)
      elsif scan.scan(/\d[\d_]*(?:\.\d+)?/)
        tag.("t-n", scan.matched)
      elsif scan.scan(/[A-Z]\w*/)
        tag.("t-t", scan.matched)
      elsif scan.scan(/[a-z_]\w*[?!]?/)
        word = scan.matched
        if KEYWORDS.include?(word) then tag.("t-k", word)
        elsif fresh.include?(word) then tag.("t-w t-new", word)
        elsif words.include?(word) then tag.("t-w", word)
        else out << h(word)
        end
      else
        out << h(scan.getch)
      end
      prev = scan.matched.to_s[-1].to_s
    end
    out
  end

  # Light or dark: a picture on a light background is a sheet of paper on
  # the stage; a dark one is a screen.
  def light?(css)
    r, g, b = Asobi::Color.rgb(css)
    return true unless r

    lum = [r, g, b].map { |c| c /= 255.0; c <= 0.03928 ? c / 12.92 : ((c + 0.055) / 1.055)**2.4 }
    (0.2126 * lum[0] + 0.7152 * lum[1] + 0.0722 * lum[2]) > 0.4
  rescue StandardError
    true
  end

  # ---- data ---------------------------------------------------------------

  Snippet = Struct.new(:code, :file, :entry, :label, :result, keyword_init: true)
  # One example's run: its reel, and what the pages say about it, worked
  # out in Ruby while building (never read back from the reel's printed
  # form):
  #   moving   it changes by itself: a motion whose loop is longer than 0 s
  #   every    that loop in seconds (nil when it does not move)
  #   reacts   it waits for a click, the pointer, a key, a slider or a sound,
  #            or it plays a song
  #   effects  it has screen effects (crt, glitch ...), which only the player draws
  #   first    its picture at 0 seconds as SVG, for inside the page's <svg>
  #            (reacting parts at rest, the grain on top; no background)
  Result = Struct.new(:key, :reel, :moving, :every, :reacts, :effects, :first, keyword_init: true) do
    def moving? = moving
    def reacts? = reacts
    def effects? = effects
    # Does the picture get a player on the pages (anything but a still)?
    def live? = moving || reacts || effects

    # A Canvas reel's background is [r, g, b, a] (numbers only); a SVG reel's
    # is a CSS colour.
    def background
      value = reel["background"]
      value.is_a?(Array) ? "rgba(#{value[0..2].join(",")},#{value[3]})" : value.to_s
    end

    # The picture at 0 seconds, as a whole <svg> on its background.
    def still(first_attributes = 'xmlns="http://www.w3.org/2000/svg"', last_attributes = "")
      x, y, w, h = reel["view"]
      %(<svg #{first_attributes} viewBox="#{[x, y, w, h].join(" ")}" preserveAspectRatio="xMidYMid meet" ) +
        %(stroke-linejoin="round" stroke-linecap="round"#{last_attributes}>) +
        %(<rect x="#{x}" y="#{y}" width="#{w}" height="#{h}" fill="#{ERB::Util.html_escape(background)}"/>#{first}</svg>)
    end

    # The result of a run that answered +reel+, while Asobi::Sketch.shown
    # (+shown+) still holds what the sketch showed.
    def self.of(key, reel, shown)
      return svg(key, reel) unless reel["asobi"] == "canvas"

      every, first = Piece.still(reel, shown)
      canvas(key, reel, every:, first:)
    end

    # A Canvas reel, with what only the run could tell: its loop (+every+,
    # nil when it does not move by itself) and its picture at 0 seconds
    # (+first+). The rest is read from the reel.
    def self.canvas(key, reel, every:, first:)
      new(key:, reel:, moving: !every.nil?, every:,
          reacts: reel.key?("values") || reel.key?("song") || %w[scene shared frames].any? { reacting?(reel[_1]) },
          effects: reel.key?("screen"), first:)
    end

    # A SVG reel (renderer: :svg): its frames, each at the reel's fps.
    def self.svg(key, reel)
      frames = reel["frames"]
      moving = frames.size > 1
      new(key:, reel:, moving:, every: (frames.size / reel["fps"].to_f if moving),
          reacts: reel.key?("parts") || reel.key?("song"), effects: false, first: frames.first)
    end

    # What a hand sets on the picture that then stays, under the letters a
    # link keeps it with (site/assets/code-url.js): its sliders' names, the
    # keys of its switches (toggle: true), and whether a click switches too.
    # A SVG reel has none of them.
    def set_by_hand
      values = reel["values"] || {}
      found = %w[scene shared frames].flat_map { Result.switches(reel[_1]) }
      { "s" => values["sliders"] || [], "k" => (values["toggles"] || []) | found.filter_map { _1["key"] },
        "p" => found.any? { _1["turn"] == "click" } }
    end

    def set_by_hand? = set_by_hand.values.any? { _1 && _1 != [] }

    # The react nodes with toggle: true in this part of a Canvas reel: their fields.
    def self.switches(node)
      case node
      when Array
        own = node[0] == "react" && node[1].is_a?(Hash) && node[1]["toggle"] ? [node[1]] : []
        own + node.flat_map { switches(_1) }
      when Hash then node.each_value.flat_map { switches(_1) }
      else []
      end
    end

    # Is there a react node (["react", {...}, node]) anywhere in this part
    # of a Canvas reel? It walks the data.
    def self.reacting?(node)
      case node
      when Array then (node[0] == "react" && node[1].is_a?(Hash)) || node.any? { reacting?(_1) }
      when Hash then node.each_value.any? { reacting?(_1) }
      else false
      end
    end
  end

  # ---- the pictures of community pieces ---------------------------------------

  # A piece in community.yml is code from a stranger, so nothing in the
  # build or the tests runs it. Its picture comes from a data file,
  # site/data/community/<id>.json, made by `rake community:make` (which runs
  # the piece inside macOS's sandbox: site/community.rb):
  #
  #   { "format": 1,
  #     "id": "<the piece's id>",
  #     "code_sha256": "<SHA-256 of the code as the site shows it (with its require line)>",
  #     "every": <its loop in seconds, or null>,    Canvas reels only (else null)
  #     "first": "<its picture at 0 s, SVG>",       Canvas reels only (else null)
  #     "reel": { ... } }                           the reel, as the builder keeps it
  #
  # The file is data from a stranger too (it is made from their code, and a
  # pull request can change it). Here it is checked before anything uses it,
  # and only the checked copies are used:
  #
  #   - in Ruby: its size, its JSON, its keys and their types, its id, the
  #     SHA-256 of the piece's code (a stale file stops the build), the
  #     reel's code, REEL_BUDGET, the site's one song (beat.wav), and no
  #     picture files (image);
  #   - in node, once for all pieces (site/community_check.cjs), with the
  #     checkers the pages themselves use: AsobiCheck.reel
  #     (lib/asobi/web/check.js) for a Canvas reel, AsobiSafeReel.reel
  #     (site/assets/safe-reel.js) for a SVG reel, AsobiSafeReel.markup for
  #     the first picture. The checked reel must be the whole reel (nothing
  #     left out), and it is that copy the pages get.
  #
  # What the reel can tell (moving, reacting, screen effects) is read from
  # the checked reel, never from the file.
  module CommunityPictures
    FORMAT = 1
    KEYS = %w[format id code_sha256 every first reel].freeze
    FILE_LIMIT = 4_000_000   # bytes of one data file
    FIRST_LIMIT = 2_000_000  # characters of its first picture
    EVERY_LIMIT = 86_400     # seconds of a loop
    NESTING = 4_000          # levels of JSON (a Canvas reel's scene may go 1000 deep)
    NODE_TIMEOUT = 300       # seconds for node to check all the pictures
    CHECKER = File.join(SITE, "community_check.cjs")
    MAKE = "make it again on a Mac with `rake community:make` (never by hand), then commit it"

    class Invalid < StandardError; end

    module_function

    def path(data, id) = File.join(data, "community", "#{id}.json")

    # The file's name as the maintainer knows it.
    def shown_path(data, id)
      full = path(File.expand_path(data), id)
      full.start_with?("#{ROOT}/") ? full.delete_prefix("#{ROOT}/") : full
    end

    # The SHA-256 of a piece's code, as the site shows it (display_code).
    def digest(code) = Digest::SHA256.hexdigest(AsobiSite.display_code(code).encode(Encoding::UTF_8))

    # The pictures of +pieces+ (Content#community), from the data folder
    # +data+: { id => Result }. Raises BuildError naming every file that is
    # missing, stale or wrong, and what to do.
    def read(data, pieces)
      errors = []
      entries = pieces.filter_map do |piece|
        where = shown_path(data, piece["id"])
        text = load(path(data, piece["id"]))
        [piece, facts(parse(text), id: piece["id"], code: piece["code"])]
      rescue Invalid => e
        errors << "#{where}: #{e.message}"
        nil
      end
      raise BuildError, problems(errors) unless errors.empty?

      checked = check(entries.map(&:last))
      pictures = {}
      entries.zip(checked).each do |(piece, facts), answer|
        pictures[piece["id"]] = result(facts, answer, code: AsobiSite.display_code(piece["code"]))
      rescue Invalid => e
        errors << "#{shown_path(data, piece["id"])}: #{e.message}"
      end
      raise BuildError, problems(errors) unless errors.empty?

      pictures
    end

    def problems(errors)
      "The pictures of community pieces are not right:\n" + errors.map { "  - #{_1}" }.join("\n")
    end

    # The text of a data file, at most FILE_LIMIT bytes, as UTF-8.
    def load(file)
      raise Invalid, "is missing; make it on a Mac with `rake community:make` (it runs the piece in a sandbox), then commit it" unless File.file?(file)
      raise Invalid, "is #{File.size(file)} bytes, more than #{FILE_LIMIT}; #{MAKE}" if File.size(file) > FILE_LIMIT

      text = File.open(file, "rb") { _1.read(FILE_LIMIT + 1) }.to_s
      raise Invalid, "is more than #{FILE_LIMIT} bytes; #{MAKE}" if text.bytesize > FILE_LIMIT

      text.force_encoding(Encoding::UTF_8)
      raise Invalid, "is not UTF-8; #{MAKE}" unless text.valid_encoding?

      text
    end

    # Plain JSON (JSON.parse makes no objects of its own classes), at most
    # NESTING levels deep.
    def parse(text)
      JSON.parse(text, max_nesting: NESTING, allow_nan: false)
    rescue JSON::ParserError, JSON::NestingError, ArgumentError, EncodingError => e
      raise Invalid, "is not JSON (#{e.message.to_s[0, 80].inspect}); #{MAKE}"
    end

    # What Ruby checks of a data file +data+ for the piece +id+ with +code+
    # (as written in community.yml): its facts for the node check, or Invalid.
    def facts(data, id:, code:)
      raise Invalid, "should be a JSON object; #{MAKE}" unless data.is_a?(Hash)

      unknown = data.keys - KEYS
      missing = KEYS - data.keys
      raise Invalid, "has unknown key(s) #{unknown.map { AsobiSite.glimpse(_1) }.join(", ")}; #{MAKE}" unless unknown.empty?
      raise Invalid, "has no #{missing.join(", ")}; #{MAKE}" unless missing.empty?
      raise Invalid, "has format #{AsobiSite.glimpse(data["format"])}, this builder reads #{FORMAT}; #{MAKE}" unless data["format"] == FORMAT && data["format"].is_a?(Integer)
      raise Invalid, "is the file of #{AsobiSite.glimpse(data["id"])}, not of #{id.inspect}; #{MAKE}" unless data["id"] == id

      sha = data["code_sha256"]
      raise Invalid, "code_sha256 should be 64 hex digits, got #{AsobiSite.glimpse(sha)}; #{MAKE}" unless sha.is_a?(String) && sha.match?(/\A[0-9a-f]{64}\z/)
      unless sha == digest(code)
        raise Invalid, "was made for other code (its code_sha256 is not the SHA-256 of the piece's code in community.yml): " \
                       "the code changed since. Read the new code, then run `rake community:make` again and commit the file"
      end

      reel = data["reel"]
      raise Invalid, "reel should be a JSON object, got #{AsobiSite.glimpse(reel)}; #{MAKE}" unless reel.is_a?(Hash)
      raise Invalid, "reel is an error reel (the piece did not run); #{MAKE}" unless reel["error"].nil?
      raise Invalid, "reel's code is not the piece's code; #{MAKE}" unless reel["code"] == AsobiSite.display_code(code)

      canvas = reel["asobi"] == "canvas"
      every, first = data.values_at("every", "first")
      if canvas
        unless every.nil? || ((every.is_a?(Integer) || every.is_a?(Float)) && every.to_f.finite? && every.positive? && every <= EVERY_LIMIT)
          raise Invalid, "every should be null or a number of seconds above 0 and at most #{EVERY_LIMIT}, got #{AsobiSite.glimpse(every)}; #{MAKE}"
        end
        raise Invalid, "first should be the SVG of its picture at 0 s, got #{AsobiSite.glimpse(first)}; #{MAKE}" unless first.is_a?(String)
        raise Invalid, "first is #{first.length} characters, more than #{FIRST_LIMIT}; #{MAKE}" if first.length > FIRST_LIMIT
      else
        # a SVG reel tells both itself (its frames)
        raise Invalid, "every and first should be null for a SVG reel; #{MAKE}" unless every.nil? && first.nil?
      end

      song = reel["song"]
      unless song.nil? || (song.is_a?(Hash) && song["id"] == AsobiSite.song_id && song["src"] == SONG_SRC)
        raise Invalid, "its reel plays a song other than the site's own (beat.wav): the site has only one song; " \
                       "the piece must use play \"beat.wav\""
      end
      # (check.js lets a photo through that is inside the reel: nobody here has looked at it.)
      raise Invalid, "its reel shows a picture file (image): the pieces people send have none for now" if reel.key?("images")

      size = Asobi::Reel.json(reel).bytesize
      if size > REEL_BUDGET
        raise Invalid, "its reel is #{size / 1000} kB, more than the #{REEL_BUDGET / 1000} kB one picture may add to a page"
      end

      { "kind" => canvas ? "canvas" : "svg", "reel" => reel, "every" => every&.to_f, "first" => first }
    end

    # The answers of the page-side checkers for each of +list+ (facts),
    # from one run of node: { "reel" => checked copy } or { "error" => why }.
    def check(list)
      return [] if list.empty?

      node = AsobiSite.node
      unless node
        raise BuildError, "#{list.size} community piece(s) need node to check their pictures " \
                          "(site/data/community/*.json) with the checkers the pages use, and node is not on the PATH. " \
                          "Install Node.js (https://nodejs.org) and build again."
      end
      input = JSON.generate(list.map { _1.slice("kind", "reel", "first") }, max_nesting: false)
      out, err, status = AsobiSite.capture(NODE_TIMEOUT, node, CHECKER, File.join(WEB, "check.js"),
                                           File.join(ASSETS, "safe-reel.js"), stdin: input)
      raise BuildError, "node could not check the community pictures: #{status.nil? ? "it took more than #{NODE_TIMEOUT} s" : err.to_s[0, 500]}" unless status&.success?

      answers = JSON.parse(out, max_nesting: NESTING + 4)
      return answers if answers.is_a?(Array) && answers.size == list.size && answers.all?(Hash)

      raise BuildError, "node did not answer one check for each of the #{list.size} community pictures"
    end

    # The Result of one piece, from its +facts+ and the checkers' +answer+.
    def result(facts, answer, code:)
      raise Invalid, "#{answer["error"]}; #{MAKE}" if answer["error"]

      reel = answer["reel"]
      # The checkers answer a fresh copy with only what they know: it must
      # be the whole reel, or the file holds something they left out.
      raise Invalid, "its reel has something the page's checker leaves out; #{MAKE}" unless reel.is_a?(Hash) && reel == facts["reel"]

      key = AsobiSite.code_key(code)
      return Result.svg(key, reel) if facts["kind"] == "svg"

      Result.canvas(key, reel, every: facts["every"], first: facts["first"])
    end
  end

  # node on the PATH, or nil.
  def self.node
    ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.file?(_1) && File.executable?(_1) }
  end

  # Runs +command+ (no shell) with +stdin+, and stops it after +seconds+:
  # [stdout, stderr, status], status nil when it was stopped.
  def self.capture(seconds, *command, stdin: "")
    Open3.popen3(*command, pgroup: true) do |input, output, errors, wait|
      writer = Thread.new do
        input.write(stdin)
      rescue IOError, Errno::EPIPE
        nil
      ensure
        input.close unless input.closed?
      end
      out = Thread.new { output.read }
      err = Thread.new { errors.read }
      unless wait.join(seconds)
        Process.kill("KILL", -wait.pid)
        wait.join
        [writer, out, err].each(&:join)
        return [out.value, err.value, nil]
      end
      writer.join
      [out.value.force_encoding(Encoding::UTF_8), err.value.force_encoding(Encoding::UTF_8), wait.value]
    end
  end

  # ---- the tripwire for community code ---------------------------------------

  # A piece in community.yml was written by someone the maintainer may not
  # know. Nothing here keeps a machine safe from it: the build and the tests
  # never run its code (its picture is data, checked by CommunityPictures),
  # and only `rake community:make` runs it, inside macOS's sandbox
  # (site/community.rb).
  #
  # Tripwire is a reading aid. Content runs it on every piece while reading
  # the data, and `rake community:read` shows what it finds: it reads the
  # tokens with Ripper, so a word inside a string or a comment is only text,
  # and points at what a picture never needs: other programs and files,
  # loading or evaluating more code, reaching methods, constants and
  # variables by name, where the code runs, Ruby's insides, the site builder
  # itself, and asobi's save (it writes a file). No other word of words.yml
  # is refused (test/site_test.rb checks that).
  #
  # It is a list, so it is easy to get past on purpose (a method name built
  # from numbers, inject with a name in a string ...): it catches plain
  # mistakes, plain attacks and a slip while reading, never a careful one.
  # It is not a sandbox and never stands in for one (DESIGN.md section 11).
  module Tripwire
    # Method names, by what they do. A name is refused where it is called,
    # defined or aliased, and as a :symbol ([art, "x.svg"].inject(:save)
    # calls save).
    METHODS = {
      "it runs a program or opens a file" => %w[system exec spawn fork syscall popen open],
      "it loads more code" => %w[require require_relative load autoload],
      "it runs code from text or as another object" =>
        %w[eval instance_eval class_eval module_eval instance_exec class_exec module_exec binding],
      "it reaches methods, modules, constants or variables by name" =>
        %w[send __send__ public_send method public_method singleton_method instance_method public_instance_method
           define_method alias_method ancestors included_modules const_get const_set remove_const
           instance_variable_get instance_variable_set class_variable_get class_variable_set set_trace_func],
      "it tells where the build runs" => %w[caller caller_locations backtrace backtrace_locations],
      "it stops the build or hooks into it" => %w[exit exit! abort at_exit trap],
      "it writes a file" => %w[save]
    }.freeze
    # Of those, the ones Ruby keeps private (Kernel's), public only on the
    # constants refused below (File.open, Process.exit): a :symbol cannot
    # call them (inject(:system) and &:exit stop at a private method), so a
    # symbol may have their name, as a slider called :open does.
    PRIVATE = %w[system exec spawn fork syscall popen open require require_relative load autoload
                 caller caller_locations exit exit! abort at_exit trap].freeze
    CONSTANTS = {
      "it reaches files, programs, the network or the machine" =>
        %w[File IO Dir Pathname FileUtils Kernel Process ENV ARGV ARGF STDIN STDOUT STDERR Open3
           Socket TCPSocket TCPServer UDPSocket UNIXSocket Net URI OpenURI RbConfig Etc Gem Bundler],
      "it reaches Ruby's insides" => %w[ObjectSpace Thread Fiber Ractor Signal GC RubyVM TracePoint Marshal TOPLEVEL_BINDING],
      "it turns text into code or objects" => %w[ERB YAML Psych JSON],
      "it writes a file" => %w[SAVERS],
      "it reaches the site builder" => %w[AsobiSite]
    }.freeze
    WHY = [METHODS, CONSTANTS].flat_map { |table| table.flat_map { |why, names| names.map { [_1, why] } } }.to_h.freeze
    # With a receiver (String.include(M)), these change a class that is not
    # the sketch's own. Inside the sketch's own class (include Asobi::Art)
    # they are fine.
    CHANGERS = %w[include extend prepend].freeze
    QUIET = %i[on_sp on_ignored_sp on_nl on_ignored_nl on_comment on_embdoc_beg on_embdoc on_embdoc_end on_words_sep].freeze
    # The nodes of a parameter list that hold only names (a default value is
    # an expression, and stops the search for names).
    NAME_NODES = %i[mlhs mlhs_paren mlhs_add_star rest_param kwrest_param blockarg].freeze

    # Reads code as Ruby into Ripper's tree, and keeps the first mistake it
    # finds (if any).
    class Reader < Ripper::SexpBuilderPP
      attr_reader :mistake

      def on_parse_error(message) = (@mistake ||= [lineno, message])
      def compile_error(message) = on_parse_error(message)
    end

    module_function

    # What +code+ uses that community code may not: [word, line, why] for
    # each word, at the line where it comes first, in order. Empty when
    # nothing trips (which is not the same as safe).
    def check(code)
      reader = Reader.new(code)
      tree = reader.parse
      if reader.mistake || reader.error?
        line, message = reader.mistake || [1, "syntax error"]
        return [["(the code)", line, "Ruby could not read it to check it (#{message})"]]
      end

      variables = locals(tree).to_h { [_1, true] }
      tokens = Ripper.lex(code).reject { QUIET.include?(_2) }
      found = {}
      tokens.each_with_index do |(at, event, text), i|
        next if event == :on_ident && variables[at] # a local variable named system calls nothing

        word, why = trip(tokens, i, event, text)
        found[word] ||= [word, at[0], why] if word
      end
      found.values
    end

    # Where Ripper's +tree+ names a local variable or a parameter: [line,
    # column] of each such name (the planets of examples.yml are added up
    # in a block with |system, planet|). A name read or written as a local
    # variable is never a call: a call is a different node (fcall, vcall,
    # command, call), even when a local variable has the same name.
    def locals(node, found = [])
      return found unless node.is_a?(Array)

      case node[0]
      when :var_ref, :var_field
        found << node[1][2] if node[1].is_a?(Array) && node[1][0] == :@ident
      when :params # required, optional (the name, not its default), rest, post, keyword rest, block
        _, required, optional, rest, post, _keywords, keyword_rest, block = node
        [required, rest, post, keyword_rest, block, *Array(optional).map { _1.is_a?(Array) ? _1.first : nil }].each { names(_1, found) }
      when :block_var # |a, b; c|: c is a block-local variable
        names(node[2], found)
      end
      node.each { locals(_1, found) }
      found
    end

    # The [line, column] of every name in a part of a parameter list.
    def names(node, found)
      return unless node.is_a?(Array)
      return found << node[2] if node[0] == :@ident
      return if node[0].is_a?(Symbol) && !NAME_NODES.include?(node[0])

      node.each { names(_1, found) }
    end

    # The word and why for the token at +i+, or nil when it may stay.
    def trip(tokens, i, event, text)
      case event
      when :on_backtick then [text.start_with?("%x") ? "%x" : "`", "it runs a program"]
      when :on_gvar, :on_backref then [text, "it is a global variable of the build"]
      when :on_ident
        previous = i.positive? ? tokens[i - 1] : nil
        symbol = previous && previous[1] == :on_symbeg
        return if symbol && PRIVATE.include?(text)
        return [symbol ? ":#{text}" : text, WHY[text]] if WHY.key?(text)

        receiver = previous && (previous[1] == :on_period || (previous[1] == :on_op && %w[&. ::].include?(previous[2])))
        [".#{text}", "it changes a class or module that is not the sketch's own"] if receiver && CHANGERS.include?(text)
      when :on_const then [text, WHY[text]] if WHY.key?(text)
      when :on_kw
        return [text, "it hooks into the build"] if %w[BEGIN END].include?(text)
        return unless %w[class module].include?(text)

        path = tokens[(i + 1)..].take_while { |_, ev, tx| ev == :on_const || (ev == :on_op && tx == "::") }.map { _3 }
        ["#{text} #{path.join}", "it opens a class or module of Ruby or asobi"] if path.include?("::")
      end
    end
  end

  # Reads and checks site/data/*.yml (or a fixture directory).
  class Content
    attr_reader :words, :guide, :examples, :community, :home, :articles, :errors

    FILES = %w[words guide examples home].freeze
    # Ids a community piece may not take: other anchors of the examples page.
    RESERVED_IDS = %w[community main].freeze
    # The id of an example or a community piece: an anchor, a file name and
    # part of an address on the pages.
    ID = /\A[a-z0-9_]+\z/
    # What a community piece may have, and how long its texts may be (in
    # characters; a title and a text in each language).
    COMMUNITY_KEYS = %w[id title author author_url issue text set code].freeze
    AUTHOR_LIMIT = 60
    TITLE_LIMIT = 80
    TEXT_LIMIT = 500
    CODE_LIMIT = 20_000
    URL_LIMIT = 200
    # Characters that are not there to be seen: control characters (but the
    # line breaks and tabs a text may allow), and format characters such as
    # the bidi overrides and isolates (which make text read in another order
    # than it runs) and zero-width spaces and joiners; also the line and
    # paragraph separators.
    INVISIBLE = /[\p{Cc}\p{Cf}\u2028\u2029]/

    def initialize(dir)
      @dir = dir
      @errors = []
      raw = FILES.to_h { |name| [name, read(name)] }
      @words = check_words(raw["words"])
      @guide = check_guide(raw["guide"])
      @examples = check_examples(raw["examples"])
      @community = check_community(read("community", optional: true))
      @home = check_home(raw["home"])
      @articles = Article.all(File.join(dir, "learn"))
      check_links
      raise BuildError, "The site data has mistakes:\n" + @errors.map { "  - #{_1}" }.join("\n") unless @errors.empty?
    end

    def word_names = @words.map { _1["word"] }

    private

    def rel(name) = File.join(File.basename(@dir), "#{name}.yml").then { |r| @dir.start_with?(File.join(ROOT, "site")) ? "site/#{r}" : r }

    # The data of +name+.yml. An optional file that is not there is nil.
    def read(name, optional: false)
      path = File.join(@dir, "#{name}.yml")
      unless File.file?(path)
        @errors << "#{rel(name)}: file not found (#{path})" unless optional
        return nil
      end
      # No aliases: an alias of an alias of ... is a small file that reads
      # as a huge one, and the data has no use for them.
      YAML.safe_load(File.read(path, encoding: "UTF-8"), aliases: false, filename: path)
    rescue Psych::Exception => e
      @errors << "#{rel(name)}: not valid YAML: #{e.message}"
      nil
    end

    def where(file, index, entry, key = nil)
      name = entry.is_a?(Hash) && (entry["word"] || entry["id"])
      name = name.to_s.gsub(Content::INVISIBLE, "?")[0, 40] if name
      at = name ? "entry #{index + 1} (#{name})" : "entry #{index + 1}"
      key ? "#{rel(file)}, #{at}, #{key}" : "#{rel(file)}, #{at}"
    end

    def list_of(file, value)
      return [] if value.nil?
      return value if value.is_a?(Array)

      @errors << "#{rel(file)}: should be a list (each entry starting with \"- \")"
      []
    end

    def require_keys(entry, keys, here)
      unless entry.is_a?(Hash)
        @errors << "#{here}: should be a map of keys, got #{AsobiSite.glimpse(entry)}"
        return false
      end
      missing = keys.reject { |k| entry.key?(k) && !entry[k].nil? }
      missing.each { |k| @errors << "#{here}: missing required key \"#{k}\"" }
      missing.empty?
    end

    # A text map {en:, ja:}. Required texts need both languages; an optional
    # one with a single language shows that language on both sites.
    def text(value, here, required: true)
      if value.nil?
        @errors << "#{here}: missing required text" if required
        return nil
      end
      unless value.is_a?(Hash)
        @errors << "#{here}: should be a map like { en: \"...\", ja: \"...\" }"
        return nil
      end
      en, ja = value["en"], value["ja"]
      ok = ->(s) { s.is_a?(String) && !s.strip.empty? }
      if required
        @errors << "#{here}: missing \"en\"" unless ok.(en)
        @errors << "#{here}: missing \"ja\"" unless ok.(ja)
        return nil unless ok.(en) && ok.(ja)
      elsif !ok.(en) && !ok.(ja)
        @errors << "#{here}: has neither \"en\" nor \"ja\""
        return nil
      end
      { en: ok.(en) ? en : ja, ja: ok.(ja) ? ja : en }
    end

    # Someone else's text +s+: no invisible characters (line breaks only
    # with +lines+, tabs only with +tabs+) and at most +limit+ characters.
    def plain(s, here, limit, lines: false, tabs: false)
      allowed = [("\n" if lines), ("\t" if tabs)].compact
      bad = s.each_char.select { _1.match?(INVISIBLE) && !allowed.include?(_1) }.uniq
      unless bad.empty?
        @errors << "#{here}: has characters that do not show (#{bad.map { format("U+%04X", _1.ord) }.join(", ")}); " \
                   "take them out (rake community:read shows where they are)"
      end
      @errors << "#{here}: is #{s.length} characters long, more than #{limit}; make it shorter" if s.length > limit
    end

    def code(value, here)
      unless value.is_a?(String) && !value.strip.empty?
        @errors << "#{here}: code should be a non-empty block of Ruby"
        return nil
      end
      value.end_with?("\n") ? value : "#{value}\n"
    end

    def unique(list, key, file)
      list.group_by { _1[key] }.each do |name, same|
        @errors << "#{rel(file)}: #{key} \"#{name}\" is used #{same.size} times; each must be unique" if same.size > 1
      end
    end

    def check_words(raw)
      words = list_of("words", raw).each_with_index.filter_map do |e, i|
        here = where("words", i, e)
        next unless require_keys(e, %w[word group signature summary], here)

        unless GROUPS.include?(e["group"].to_s)
          @errors << "#{here}: unknown group \"#{e["group"]}\" (use one of: #{GROUPS.join(", ")})"
          next
        end
        examples = list_of("words", e["examples"]).each_with_index.filter_map do |ex, j|
          eh = "#{here}, example #{j + 1}"
          next unless require_keys(ex, %w[code], eh)

          { "code" => code(ex["code"], eh), "caption" => text(ex["caption"], "#{eh}, caption", required: false) }
        end
        see = e["see"].nil? ? [] : Array(e["see"]).map(&:to_s)
        { "word" => e["word"].to_s, "group" => e["group"].to_s, "signature" => e["signature"].to_s,
          "summary" => text(e["summary"], "#{here}, summary"),
          "details" => text(e["details"], "#{here}, details", required: false),
          "examples" => examples, "see" => see, "index" => i }
      end
      unique(words, "word", "words")
      words.group_by { AsobiSite.anchor(_1["word"]) }.each do |anchor, same|
        names = same.map { _1["word"] }.uniq
        @errors << "#{rel("words")}: #{names.map(&:inspect).join(" and ")} share the anchor ##{anchor}; rename one" if names.size > 1
      end
      words
    end

    def check_guide(raw)
      chapters = list_of("guide", raw).each_with_index.filter_map do |e, i|
        here = where("guide", i, e)
        next unless require_keys(e, %w[id title steps], here)

        steps = list_of("guide", e["steps"]).each_with_index.filter_map do |s, j|
          sh = "#{here}, step #{j + 1}"
          next unless require_keys(s, %w[text], sh)

          { "text" => text(s["text"], "#{sh}, text"),
            "code" => s["code"].nil? ? nil : code(s["code"], sh),
            "words" => s["words"].nil? ? [] : Array(s["words"]).map(&:to_s), "link" => page_link(s["link"], "#{sh}, link"),
            "install" => install?(s["install"], sh), "where" => sh }
        end
        { "id" => e["id"].to_s, "title" => text(e["title"], "#{here}, title"), "steps" => steps }
      end
      unique(chapters, "id", "guide")
      chapters
    end

    # Does the step show how to install (site/data/install.yml)? install: true, or no such key.
    def install?(value, here)
      @errors << "#{here}: install should be true, got #{AsobiSite.glimpse(value)}" unless [nil, true].include?(value)
      value == true
    end

    # A step's way to another page of the site: { page:, text: }, or none.
    def page_link(value, here)
      return if value.nil? || !require_keys(value, %w[page text], here)

      @errors << "#{here}: page: #{AsobiSite.glimpse(value["page"])} is not a page" unless PAGES.key?(value["page"])
      { "page" => value["page"], "text" => text(value["text"], "#{here}, text") }
    end

    def check_examples(raw)
      list = list_of("examples", raw).each_with_index.filter_map do |e, i|
        here = where("examples", i, e)
        next unless require_keys(e, %w[id title code], here)

        # an id goes into the pages as an anchor, a file name and an address
        unless e["id"].to_s.match?(ID)
          @errors << "#{here}: id should be lowercase letters, digits and underscores, got #{AsobiSite.glimpse(e["id"].to_s)}"
        end
        source = code(e["code"], here)
        { "id" => e["id"].to_s, "title" => text(e["title"], "#{here}, title"),
          "text" => text(e["text"], "#{here}, text", required: false), "code" => source,
          "since" => since(e["since"], here), "near" => Array(e["near"]).map(&:to_s), "try" => change(e["try"], source, "#{here}, try") }
      end
      unique(list, "id", "examples")
      ids = list.map { _1["id"] }
      list.each do |e|
        wrong = e["near"].reject { ids.include?(_1) && _1 != e["id"] }
        @errors << "#{rel("examples")}: #{e["id"]}: near should name other pieces, got #{wrong.join(", ")}" unless wrong.empty?
      end
      list
    end

    # A version as "0.3" (quoted: 0.10 as a number is 0.1).
    def since(value, here)
      return if value.nil?
      return value if value.is_a?(String) && value.match?(/\A\d+\.\d+\z/)

      @errors << "#{here}: since should be a version like \"0.3\" (with the quotes), got #{AsobiSite.glimpse(value)}"
      nil
    end

    # The one thing to change first in a piece: {from:, to:, title:}, with the
    # changed code. Its from has to be in the code exactly once.
    def change(value, source, here)
      return if value.nil? || source.nil?
      return unless require_keys(value, %w[from to title], here)

      from, to = value.values_at("from", "to").map(&:to_s)
      found = from.empty? ? 0 : source.scan(from).size
      @errors << "#{here}: #{AsobiSite.glimpse(from)} is in the code #{found} times; it should be there once" unless found == 1
      { "from" => from, "to" => to, "title" => text(value["title"], "#{here}, title"), "code" => source.sub(from) { to } }
    end

    # "Made with asobi" (community.yml): pieces people sent, written by
    # someone the maintainer may not know. Every text of theirs is held to
    # plain text of a sensible length, and their code is read by Tripwire
    # (a reading aid: nothing here runs it, see CommunityPictures).
    def check_community(raw)
      list = list_of("community", raw).each_with_index.filter_map do |e, i|
        here = where("community", i, e)
        next unless require_keys(e, %w[id title author code], here)

        unknown = e.keys - COMMUNITY_KEYS
        unless unknown.empty?
          @errors << "#{here}: unknown key(s) #{unknown.map { AsobiSite.glimpse(_1.to_s) }.join(", ")} " \
                     "(a piece has only #{COMMUNITY_KEYS.join(", ")})"
        end
        id = e["id"].to_s
        unless id.match?(ID)
          @errors << "#{here}: id should be lowercase letters, digits and underscores, got #{AsobiSite.glimpse(id)}"
        end
        @errors << "#{here}: id \"#{id}\" is taken by the examples page itself; pick another" if RESERVED_IDS.include?(id)
        author = e["author"]
        if author.is_a?(String) && !author.strip.empty?
          plain(author, "#{here}, author", AUTHOR_LIMIT)
        else
          @errors << "#{here}, author: should be the name to show, got #{AsobiSite.glimpse(author)}"
        end
        url = e["author_url"]
        unless url.nil? || AsobiSite.https_url?(url)
          @errors << "#{here}, author_url: should be an https:// address (with a host, without a user name or " \
                     "password, printable ASCII only, at most #{URL_LIMIT} characters), got #{AsobiSite.glimpse(url)}"
        end
        issue = e["issue"]
        unless issue.nil? || (issue.is_a?(Integer) && issue.positive?)
          @errors << "#{here}, issue: should be the number of the issue it came from, got #{AsobiSite.glimpse(issue)}"
        end
        title = text(e["title"], "#{here}, title", required: false)
        words = text(e["text"], "#{here}, text", required: false)
        { "title" => [e["title"], TITLE_LIMIT], "text" => [e["text"], TEXT_LIMIT] }.each do |key, (value, limit)|
          next unless value.is_a?(Hash)

          extra = value.keys - %w[en ja]
          @errors << "#{here}, #{key}: has only \"en\" and \"ja\", not #{extra.map { AsobiSite.glimpse(_1.to_s) }.join(", ")}" unless extra.empty?
          value.slice("en", "ja").each { |lang, s| plain(s, "#{here}, #{key}, #{lang}", limit, lines: key == "text") if s.is_a?(String) }
        end
        code = code(e["code"], here)
        if code
          plain(code, "#{here}, code", CODE_LIMIT, lines: true, tabs: true)
          Tripwire.check(code).each do |word, line, why|
            @errors << "#{here}, line #{line}: community code may not use #{word} (#{why}). " \
                       "Read the whole piece; see the top of community.yml"
          end
        end
        set = e["set"]
        unless set.nil? || AsobiSite.settings?(set)
          @errors << "#{here}, set: should be the line `rake community:read` prints, or the form's " \
                     "\"Sliders and switches\", like {\"s\": {\"size\": 0.5}}, got #{AsobiSite.glimpse(set)}"
          set = nil
        end
        { "id" => id, "title" => title, "author" => author.to_s.strip,
          "author_url" => url, "issue" => issue, "text" => words, "set" => set, "code" => code }
      end
      unique(list, "id", "community")
      (list.map { _1["id"] } & @examples.map { _1["id"] }).each do |id|
        @errors << "#{rel("community")}: id \"#{id}\" is also an id in #{rel("examples")}; both are anchors on the examples page, so pick another"
      end
      list
    end

    def check_home(raw)
      return nil if raw.nil?

      here = rel("home")
      return nil unless require_keys(raw, %w[tagline philosophy hero_code install], here)

      lines = list_of("home", raw["philosophy"]).each_with_index.map { |l, i| text(l, "#{here}, philosophy line #{i + 1}") }
      steps = list_of("home", raw["steps"]).each_with_index.filter_map do |st, i|
        sh = "#{here}, steps, step #{i + 1}"
        next unless require_keys(st, %w[word code], sh)

        { "word" => st["word"].to_s, "code" => code(st["code"], sh), "text" => text(st["text"], "#{sh}, text", required: false), "where" => sh }
      end
      cycle = check_cycle(raw["cycle"], here)
      comparison = check_comparison(raw["comparison"], here)
      faq = check_faq(raw["faq"], here)
      press = list_of("home", raw["press"]).each_with_index.filter_map do |pr, i|
        ph = "#{here}, press #{i + 1}"
        next unless require_keys(pr, %w[name url date], ph)

        if i.zero? && pr["quote"].to_s.strip.empty?
          @errors << "#{ph}: the first entry is shown large as a quote, so it needs \"quote\""
        end
        quote_lang = (pr["quote_lang"] || "en").to_s
        @errors << "#{ph}: quote_lang should be en or ja" unless %w[en ja].include?(quote_lang)
        { "name" => pr["name"].to_s, "url" => pr["url"].to_s, "date" => text(pr["date"], "#{ph}, date"),
          "quote" => pr["quote"].to_s, "quote_lang" => quote_lang.to_sym,
          "translation" => text(pr["translation"], "#{ph}, translation", required: false) }
      end
      articles = check_articles(raw["articles"], here)
      films = check_films(raw["films"], here)
      ids = ->(key) { raw[key].nil? ? nil : Array(raw[key]).map(&:to_s) }
      { "tagline" => text(raw["tagline"], "#{here}, tagline"),
        "lead" => text(raw["lead"], "#{here}, lead", required: false),
        "stage_lead" => text(raw["stage_lead"], "#{here}, stage_lead", required: false),
        "philosophy" => lines,
        "hero_code" => code(raw["hero_code"], "#{here}, hero_code"),
        "install" => text(raw["install"], "#{here}, install"),
        "stage" => ids.("stage") || [],
        "gallery" => ids.("gallery"),
        "steps" => steps,
        "cycle" => cycle,
        "comparison" => comparison,
        "faq" => faq,
        "press" => press,
        "articles" => articles,
        "films" => films }
    end

    # What the author wrote about asobi elsewhere (newest first): only a link,
    # the text stays where it was published. lang is the article's language.
    def check_articles(value, here)
      list_of("home", value).each_with_index.filter_map do |ar, i|
        ah = "#{here}, articles #{i + 1}"
        next unless require_keys(ar, %w[name site url date lang], ah)

        url = ar["url"].to_s
        @errors << "#{ah}: url should start with https://, got #{url.inspect}" unless url.start_with?("https://")
        article_lang = ar["lang"].to_s
        @errors << "#{ah}: lang should be en or ja, got #{article_lang.inspect}" unless %w[en ja].include?(article_lang)
        { "name" => ar["name"].to_s, "site" => ar["site"].to_s, "url" => url,
          "date" => text(ar["date"], "#{ah}, date"), "lang" => article_lang.to_sym }
      end
    end

    # The films of the home page, newest first; each needs its two files in site/assets.
    def check_films(value, here)
      films = list_of("home", value).each_with_index.filter_map do |f, i|
        fh = "#{here}, films #{i + 1}"
        next unless require_keys(f, %w[id title version seconds size date description], fh)

        id = f["id"].to_s
        @errors << "#{fh}: id should be lowercase letters, digits and hyphens, got #{id.inspect}" unless id.match?(/\A[a-z0-9-]+\z/)
        %W[#{id}.mp4 #{id}-poster.png].each do |file|
          @errors << "#{fh}: site/assets/#{file} is missing" unless File.exist?(File.join(ASSETS, file))
        end
        size = Array(f["size"])
        @errors << "#{fh}: size should be [width, height] in pixels" unless size.size == 2 && size.all?(Integer)
        @errors << "#{fh}: seconds should be a whole number" unless f["seconds"].is_a?(Integer)
        { "id" => id, "title" => f["title"].to_s, "version" => f["version"].to_s, "seconds" => f["seconds"].to_i,
          "width" => size[0].to_i, "height" => size[1].to_i, "date" => f["date"].to_s,
          "first" => f["first"] == true, "description" => text(f["description"], "#{fh}, description") }
      end
      @errors << "#{here}, films: two films have the same id" unless films.map { _1["id"] }.uniq.size == films.size
      @errors << "#{here}, films: only one film can be `first: true`" if films.count { _1["first"] } > 1
      films
    end

    def check_cycle(raw, here)
      return nil if raw.nil?

      sides = list_of("home", raw["sides"]).each_with_index.filter_map do |s, i|
        sh = "#{here}, cycle, side #{i + 1}"
        next unless require_keys(s, %w[label title text code], sh)

        { "label" => s["label"].to_s, "title" => text(s["title"], "#{sh}, title"),
          "text" => text(s["text"], "#{sh}, text"), "code" => code(s["code"], sh) }
      end
      conversions = list_of("home", raw["conversions"]).each_with_index.filter_map do |c, i|
        ch = "#{here}, cycle, conversion #{i + 1}"
        next unless require_keys(c, %w[kind result code], ch)

        { "kind" => text(c["kind"], "#{ch}, kind"),
          "result" => text(c["result"], "#{ch}, result"),
          "code" => code(c["code"], ch) }
      end
      { "sides" => sides, "conversions" => conversions }
    end

    def check_comparison(raw, here)
      return nil if raw.nil?

      rows = list_of("home", raw["rows"]).each_with_index.filter_map do |r, i|
        rh = "#{here}, comparison, row #{i + 1}"
        next unless require_keys(r, %w[aspect asobi canvas], rh)

        { "aspect" => text(r["aspect"], "#{rh}, aspect"),
          "asobi" => text(r["asobi"], "#{rh}, asobi"),
          "canvas" => text(r["canvas"], "#{rh}, canvas") }
      end
      { "rows" => rows }
    end

    def check_faq(raw, here)
      list_of("home", raw).each_with_index.filter_map do |item, i|
        fh = "#{here}, faq, item #{i + 1}"
        next unless require_keys(item, %w[q a], fh)

        { "q" => text(item["q"], "#{fh}, q"), "a" => text(item["a"], "#{fh}, a") }
      end
    end

    def check_links
      known = word_names
      if @home
        pieces = @examples.map { _1["id"] }
        (@home["stage"] + Array(@home["gallery"])).uniq.each do |id|
          @errors << "#{rel("home")}: stage/gallery names \"#{id}\", but examples.yml has no such id" unless pieces.include?(id)
        end
        @home["steps"].each do |st|
          @errors << "#{st["where"]}: word: #{st["word"]} is not a word in words.yml" unless known.include?(st["word"])
        end
      end
      @words.each do |w|
        (w["see"] - known).each { |s| @errors << "#{rel("words")}: \"#{w["word"]}\" says see: #{s}, but there is no word \"#{s}\"" }
      end
      @guide.each do |c|
        c["steps"].each do |s|
          (s["words"] - known).each { |x| @errors << "#{s["where"]}: words: #{x} is not a word in words.yml" }
        end
      end
    end
  end

  # ---- the browser bundle -------------------------------------------------

  # The library as ONE Ruby source for ruby.wasm: the files require "asobi"
  # loads, in load order, with require_relative and file-system lookups
  # taken out. live.rb (sockets, threads) never goes in.
  module Bundle
    VIRTUAL_LIB = "/asobi/lib"
    FORBIDDEN = [/require\s+["']socket["']/, /TCPServer/, /Thread\.new/].freeze

    module_function

    # The library files in the order require "asobi" loads them, found by
    # asking a fresh Ruby (so nothing this process loaded leaks in).
    def files
      script = 'require "asobi"; puts $LOADED_FEATURES.select { _1.start_with?(ARGV[0] + "/") }'
      out, err, status = Open3.capture3(RbConfig.ruby, "-I", LIB, "-e", script, LIB)
      raise BuildError, "could not list the library files: #{err}" unless status.success?

      out.lines.map(&:chomp).reject { File.basename(_1) == "live.rb" }
    end

    def source
      parts = files.map do |path|
        rel = path.delete_prefix("#{LIB}/")
        "# ---- #{rel} " + "-" * [60 - rel.size, 4].max + "\n" + transform(File.read(path, encoding: "UTF-8"), rel)
      end
      prelude = <<~RUBY
        # frozen_string_literal: true
        # asobi #{AsobiSite.version}, bundled for the browser (ruby.wasm) by site/build.rb.
        # Generated file: edit lib/ and rebuild instead.
        ENV["ASOBI_LIVE"] = "0" # show only remembers; nothing starts a server or opens a browser
      RUBY
      features = files.map { "#{VIRTUAL_LIB}/#{_1.delete_prefix("#{LIB}/")}" }
      epilogue = <<~RUBY
        # require "asobi" (and "asobi/pure") in a sketch: already loaded.
        $LOAD_PATH.unshift(#{VIRTUAL_LIB.dump})
        #{features.inspect}.each { |f| $LOADED_FEATURES << f unless $LOADED_FEATURES.include?(f) }
      RUBY
      runner = File.read(File.join(PLAYGROUND, "runner.rb"), encoding: "UTF-8")
      unless runner.include?(%("beat.wav" => Song.new(path: "beat.wav", id: "#{AsobiSite.song_id}", src: "#{SONG_SRC}")))
        raise BuildError, "site/playground/runner.rb must offer beat.wav with its id #{AsobiSite.song_id} and src #{SONG_SRC} " \
                          "(the id is the first 12 characters of the SHA-256 of #{SONG.delete_prefix("#{ROOT}/")})"
      end
      # The messages for a song and for a picture the playground does not have name the button that adds one.
      { en: "“%s”", ja: "「%s」" }.each do |lang, quoted|
        button = format(quoted, UI.fetch(lang).fetch(:choose_file))
        { "site/playground/runner.rb: the :play_choose_song message" => runner,
          "lib/asobi/messages.rb: :image_in_playground" => Asobi::Messages::TEXTS.dig(:image_in_playground, lang) }.each do |where, words|
          next if words.include?(button)

          raise BuildError, "#{where} (#{lang}) must name the button as #{button} (UI[:#{lang}][:choose_file])"
        end
      end
      text = prelude + parts.join("\n") + "\n" + epilogue + "\n" + runner + "\n" + shipped
      check(text)
      text
    end

    # The pictures the site ships, offered as the page offers yours: what
    # image has to know of a file is worked out here, once.
    def shipped
      "# ---- the site's own pictures " + "-" * 40 + "\n" + AsobiSite.images.map do |name, file|
        photo = { "id" => file.id, "kind" => file.kind.to_s, "width" => file.width, "height" => file.height, "turn" => file.turn,
                  "size" => file.data.bytesize }
        "Asobi::Web.offer_photo(#{name.inspect}, #{photo.inspect}, src: #{file.src.inspect})\n"
      end.join
    end

    def transform(code, rel)
      dir = File.dirname("#{VIRTUAL_LIB}/#{rel}")
      code = code.sub(/\A# frozen_string_literal: true\n/, "")
      # Parts loaded only when present on disk: already in the bundle.
      code = code.gsub(/^%w\[[^\]]*\]\.each do \|(\w+)\|\n(?:(?!^end$).*\n)*?^end\n/) do |block|
        block.include?("require") ? "# (optional parts: bundled above)\n" : block
      end
      code = code.gsub(/^(\s*)require_relative\s+["'][^"']+["']\s*$/) { "#{$1}nil # require_relative: bundled" }
      code.gsub("__dir__", dir.dump)
    end

    def check(text)
      bad = FORBIDDEN.select { text.match?(_1) }
      bad << /require_relative "/ if text.match?(/^\s*require_relative\s/)
      raise BuildError, "the browser bundle would contain #{bad.map(&:source).join(", ")}" unless bad.empty?
    end
  end

  # ---- decoration, drawn by asobi -------------------------------------------

  # The site's few ornaments are pictures made with the library itself.
  module Decor
    module_function

    # A fan of petals: the browser-tab icon, and the logo for image "logo.svg".
    def flower = Asobi.petal(length: 20, width: 9).repeat(6).in_fan.colored(:deeppink, :cyan)
    def logo = Asobi::SVG.document(flower, margin: 2, background: nil).freeze

    def pictures
      a = Asobi
      plus = a.line(length: 5).outlined("#ffffff", width: 0.6) + a.line(length: 5).rotate(90).outlined("#ffffff", width: 0.6)
      {
        "favicon.svg" => [flower, { margin: 2, background: :black }],
        # the registration mark pinned to the corners of paper cards
        "mark.svg" => [a.ring(radius: 5, thickness: 0.8).colored("#9a9aa6") + a.line(length: 18).outlined("#9a9aa6", width: 0.8) +
                       a.line(length: 18).rotate(90).outlined("#9a9aa6", width: 0.8), { margin: 0, background: nil }],
        # one tile of the sketchbook grid behind the pages
        "grid.svg" => [plus.opacity(0.07), { paper: [32, 32], background: nil }],
        # the wave rule between sections of the home page
        "wave.svg" => [a.wave(length: 480, height: 4, waves: 12).outlined("#3a3a46", width: 1.2), { margin: 2, background: nil }]
      }
    end

    def write(dir)
      pictures.each do |name, (art, options)|
        File.write(File.join(dir, name), Asobi::SVG.document(art, **options))
      end
    end
  end

  # ---- the build ----------------------------------------------------------

  class Builder
    attr_reader :content, :out

    def file_links? = @file_links

    # file_links: keep ".html" (and "index.html") in the site's own links, so
    # _site/ can be opened straight from the disk. Without it the links are
    # clean (what Cloudflare Pages serves without a redirect).
    def initialize(data: File.join(SITE, "data"), out: File.join(ROOT, "_site"), log: $stdout, file_links: false)
      @file_links = file_links
      @data = File.expand_path(data)
      @out = File.expand_path(out)
      @log = log
      @templates = {}
    end

    def build
      # Seedless random words (scattered, noise) draw from a session seed that
      # is new on every start. Fix it, so every build makes the same pictures
      # and a deploy changes only what the sources changed. (The playground's
      # runner keeps its own random seed: people expect a new arrangement.)
      before = Asobi::Random.session_seed
      Asobi::Random.session_seed = SESSION_SEED
      build_site
    ensure
      Asobi::Random.session_seed = before if before
    end

    def build_site
      @warnings = []
      check_version
      @content = Content.new(@data)
      snippets = collect
      run(snippets)
      add_community
      prepare_out
      write_assets
      write_reels
      LANGUAGES.each_key do |lang|
        PAGES.each_key { |page| write_page(page, lang) }
        @content.articles.each { |article| write_view(ArticleView.new(self, article, lang)) }
        write_work_pages(lang)
        write_share_pages(lang)
      end
      write_search_files
      all = @results.values
      say "built #{@out} (#{all.size} pictures, #{all.count(&:moving?)} moving, #{all.count(&:reacts?)} reacting, " \
          "#{all.count(&:effects?)} with screen effects; reels #{all.sum { Asobi::Reel.json(_1.reel).bytesize } / 1000} kB)"
      @out
    end

    # Every page that is in the menu's sense a page: it is in the sitemap and
    # has a Markdown twin (the pages of single pieces do not: write_work_pages).
    def pages = PAGES.keys + @content.articles.map(&:page)

    # Every piece of code on the site, with where it comes from.
    def collect
      list = []
      c = @content
      home = c.home
      list << Snippet.new(code: display_code(home["hero_code"]), file: "home.yml", entry: "hero_code", label: "home") if home
      c.guide.each do |ch|
        ch["steps"].each_with_index do |s, i|
          next unless s["code"]

          list << Snippet.new(code: s["code"], file: "guide.yml", entry: "#{ch["id"]}, step #{i + 1}", label: ch["id"])
        end
      end
      c.words.each do |w|
        w["examples"].each_with_index do |ex, i|
          list << Snippet.new(code: ex["code"], file: "words.yml", entry: "#{w["word"]}, example #{i + 1}", label: w["word"])
        end
      end
      c.examples.each do |ex|
        list << Snippet.new(code: display_code(ex["code"]), file: "examples.yml", entry: ex["id"], label: ex["id"])
        next unless ex["try"]

        list << Snippet.new(code: display_code(ex["try"]["code"]), file: "examples.yml", entry: "#{ex["id"]}, try", label: ex["id"])
      end
      list << Snippet.new(code: AsobiSite.drums[:art], file: "examples/reactions/drums.rb", entry: "the Sonic Pi page", label: "sonic_pi")
      list << Snippet.new(code: AsobiSite.ribbon, file: "examples/reactions/ribbon.rb", entry: "the MIDI page", label: "midi")
      c.articles.each do |article|
        article.programs.each_with_index do |code, i|
          list << Snippet.new(code:, file: "learn/#{article.slug}", entry: "program #{i + 1}", label: "learn_#{article.slug}")
        end
      end
      # (Pieces people sent are not here: their code never runs in the
      # build. Their pictures come from their data files: add_community.)
      home&.fetch("steps")&.each_with_index do |st, i|
        list << Snippet.new(code: st["code"], file: "home.yml", entry: "steps, step #{i + 1} (#{st["word"]})", label: "step_#{i + 1}")
      end
      home&.dig("cycle", "sides")&.each_with_index do |s, i|
        list << Snippet.new(code: s["code"], file: "home.yml", entry: "cycle, side #{i + 1}", label: "cycle_side_#{i + 1}")
      end
      home&.dig("cycle", "conversions")&.each_with_index do |cv, i|
        list << Snippet.new(code: cv["code"], file: "home.yml", entry: "cycle, conversion #{i + 1}", label: "cycle_conv_#{i + 1}")
      end
      list
    end

    def display_code(code) = AsobiSite.display_code(code)

    def run(snippets)
      @results = {}
      failures = []
      language = Asobi::Messages.instance_variable_get(:@language)
      Asobi.language = :en
      scratch = Dir.mktmpdir("asobi-site") # a sketch that saves a file saves it here, not in the project
      FileUtils.cp(SONG, scratch)           # so play "beat.wav" finds the site's song
      AsobiSite.image_files.each { |file, bytes| File.binwrite(File.join(scratch, file), bytes) } # and image its pictures
      snippets.group_by(&:code).each do |code, same|
        first = same.first
        name = first.label.to_s.gsub(/[^\w]+/, "_") + ".rb"
        reel = begin
          Timeout.timeout(RUN_TIMEOUT) { Dir.chdir(scratch) { Asobi::Sketch.run(code, name:) } }
        rescue Timeout::Error
          Asobi::Reel.error("took longer than #{RUN_TIMEOUT} seconds")
        end
        if reel["error"]
          same.each { failures << [_1, reel["error"] + other_image(code)] }
          next
        end
        reel = site_images(site_song(lighter(reel, code, same.first), same.first), same.first)
        key = AsobiSite.code_key(code)
        if (other = @results.values.find { _1.key == key })
          raise BuildError, "two different examples have the same picture key #{key}; change one of them slightly (#{other.reel["code"].lines.first})"
        end
        @results[code] = Result.of(key, reel, Asobi::Sketch.shown) # before the next run forgets what this one showed
        same.each { _1.result = @results[code] }
      end
      Asobi::Sketch.forget
      FileUtils.remove_entry(scratch)
      Asobi::Messages.instance_variable_set(:@language, language)
      return if failures.empty?

      lines = failures.map do |s, error|
        "#{s.file}, #{s.entry}:\n" + s.code.lines.map { "      | #{_1}" }.join.chomp + "\n    error: #{error.gsub("\n", "\n           ")}"
      end
      raise BuildError, "#{failures.size} example(s) do not run. The docs must never show code that fails:\n\n" +
                        lines.map { "  - #{_1}" }.join("\n\n")
    end

    def result_for(code) = @results.fetch(code)
    def result(code) = @results[code]

    attr_reader :warnings

    # A page plays the song from the site itself (assets/beat.wav), not from
    # "/song/ID", which only the live view serves.
    def site_song(reel, snippet)
      song = reel["song"]
      return reel unless song
      unless song["id"] == AsobiSite.song_id
        raise BuildError, "#{snippet.file}, #{snippet.entry}: the site has only one song; use play \"beat.wav\""
      end

      reel.merge("song" => song.merge("src" => SONG_SRC))
    end

    # The pictures of image come from the site itself, too (assets/marbles.jpg),
    # and it has only two. Not in a SVG reel (renderer: :svg): there the picture
    # is inside every frame, and the playground does not draw it.
    def site_images(reel, snippet)
      where = "#{snippet.file}, #{snippet.entry}"
      if reel["asobi"] != "canvas"
        return reel unless reel["frames"].any? { _1.include?("<image ") }

        raise BuildError, "#{where}: the playground does not draw image with renderer: :svg; leave renderer: :svg out"
      end
      return reel unless reel["images"]

      reel.merge("images" => reel["images"].map do |image|
        file = AsobiSite.images.each_value.find { _1.id == image["id"] }
        raise BuildError, "#{where}: the site has only two pictures; use #{AsobiSite.images_to_write}" unless file

        image.merge("src" => file.src)
      end)
    end

    # What to add to the error of an example that names a picture the site does
    # not have, else "".
    def other_image(code)
      names = code.scan(/\bimage[ (]+["']([^"'\n]+)["']/).flatten - AsobiSite.images.keys
      names.empty? ? "" : "\nThe site has only two pictures; use #{AsobiSite.images_to_write}"
    end

    # Pages must stay light. A Canvas reel heavier than REEL_BUDGET stops the
    # build: it has no frame rate to lower. A motion's SVG reel (renderer:
    # :svg) heavier than that is drawn again at a lower fps (the picture is
    # the same, the movement less smooth), and the build says so.
    # (The steps are Piece.lighter, which the community maker runs too.)
    def lighter(reel, code, snippet)
      light = Piece.lighter(reel, code)
      return light if light.equal?(reel)

      size = Asobi::Reel.json(reel).bytesize
      frames = reel["frames"].size
      (@warnings ||= []) << "#{snippet.file}, #{snippet.entry}: its reel was #{size / 1000} kB (#{frames} frames); " \
                            "drawn at #{light["frames"].size} frames (#{Asobi::Reel.json(light).bytesize / 1000} kB) instead. " \
                            "Fewer or simpler shapes, or a shorter every:, keep it smooth."
      say "warning: #{@warnings.last}"
      light
    rescue Piece::TooHeavy => e
      raise BuildError, "#{snippet.file}, #{snippet.entry}: #{e.message}"
    end

    # Pieces people sent (community.yml): their pictures come from their data
    # files, checked as data from a stranger (CommunityPictures), never from
    # running their code. With no pieces, nothing here runs and node is not
    # needed.
    def add_community
      pieces = @content.community
      return if pieces.empty?

      pictures = CommunityPictures.read(@data, pieces)
      pieces.each do |piece|
        code = display_code(piece["code"])
        if @results.key?(code)
          raise BuildError, "community.yml, #{piece["id"]}: its code is the same as the site's own example; it adds nothing to show"
        end

        result = pictures.fetch(piece["id"])
        if (other = @results.values.find { _1.key == result.key })
          raise BuildError, "community.yml, #{piece["id"]}: its picture key #{result.key} is also the key of another picture " \
                            "(#{other.reel["code"].to_s.lines.first.to_s.strip}); change its code slightly"
        end
        check_set(piece, result.set_by_hand) if piece["set"]
        @results[code] = result
      end
    end

    # A piece's settings (set:) name only what its picture has: another name
    # would do nothing, and the piece would not look as it was sent.
    def check_set(piece, has)
      set = piece["set"]
      unknown = { "slider" => set.fetch("s", {}).keys - has["s"], "switch key" => set.fetch("k", []) - has["k"] }
      unknown["pad"] = set["p"] if set["p"]&.any? && !has["p"]
      unknown.each do |what, names|
        next if names.empty?

        raise BuildError, "community.yml, #{piece["id"]}, set: the picture has no #{what} #{AsobiSite.glimpse(names.first)}"
      end
    end

    # Before anything else: the version goes into the pages, the Markdown and
    # the bundle's comments (AsobiSite.version).
    def check_version = AsobiSite.version

    def prepare_out
      if File.exist?(@out)
        unless File.directory?(@out) && (Dir.empty?(@out) || File.exist?(File.join(@out, MARKER)))
          raise BuildError, "#{@out} exists and was not made by this builder; refusing to overwrite it"
        end
        FileUtils.rm_rf(Dir.glob(File.join(@out, "{*,.[!.]*}"), File::FNM_DOTMATCH))
      end
      FileUtils.mkdir_p(File.join(@out, "assets"))
      FileUtils.mkdir_p(File.join(@out, "reels"))
      FileUtils.mkdir_p(File.join(@out, "ja"))
      File.write(File.join(@out, MARKER), "built by site/build.rb; this directory is rewritten by every build\n")
      File.write(File.join(@out, ".nojekyll"), "")
    end

    # assets/ holds the pictures, the films and the song under fixed names, and
    # the site's parts in a folder of their own (write_parts).
    def write_assets
      assets = File.join(@out, "assets")
      Dir.glob(File.join(ASSETS, "*")).reject { part?(_1) }.each { FileUtils.cp(_1, assets) }
      FileUtils.cp(SONG, File.join(@out, SONG_SRC))
      AsobiSite.images.each_value { File.binwrite(File.join(@out, _1.src), _1.data) }
      cards = (@content.examples.map { _1["id"] } + %w[sonic_pi midi] + @content.articles.map { "learn-#{_1.slug}" }).map { File.join(CARDS, "#{_1}.png") }.select { File.file?(_1) }
      FileUtils.mkdir_p(File.join(@out, "cards"))
      FileUtils.cp(cards, File.join(@out, "cards"))
      @content.articles.each do |article| # not under assets/: its one folder holds the parts
        folder = File.join(@out, "pictures", article.slug)
        FileUtils.mkdir_p(folder)
        FileUtils.cp(article.pictures, folder)
      end
      Decor.write(assets)
      write_parts
      write_stage_page
    end

    # The parts: every script and style of the site, and the files they load
    # by themselves (Ruby's worker, the stage window's modules, ...). They only
    # work with each other, so one build's parts live together in one folder,
    # assets/VERSION/, named after what is in it: changed parts are always at
    # a new address. After a deploy, Cloudflare's servers do not all have the
    # new files at the same moment, and browsers keep a script for 4 hours; a
    # part that is not there yet is a 404 (which nobody keeps), never an older
    # file under the new address. The parts load each other by relative paths,
    # so they stay in one build's folder too.
    def write_parts
      making = File.join(@out, "assets", "parts")
      FileUtils.mkdir_p(making)
      Dir.glob(File.join(ASSETS, "*")).select { part?(_1) }.each { FileUtils.cp(_1, making) }
      write_stage(making)
      write_shared(making)
      %w[ruby-engine.js ruby-worker.js].each { FileUtils.cp(File.join(PLAYGROUND, _1), making) }
      ruby = Bundle.source
      File.write(File.join(making, "asobi.rb"), ruby)
      File.write(File.join(making, "asobi-ruby.js"),
                 "/* asobi #{AsobiSite.version} for ruby.wasm, generated by site/build.rb (source: asobi.rb next to this file) */\n" \
                 "self.ASOBI_RUBY = #{JSON.generate(ruby).gsub("</", "<\\/")};\n")
      @parts_version = digest_parts(making)
      File.rename(making, parts_dir)
    end

    def part?(file) = file.end_with?(".js", ".css") && File.basename(file) != AGAIN

    # The first 12 hex digits of a SHA-256 over every part (its path and its
    # bytes) and the headers. The headers, because Ruby's worker takes its
    # policy from its own response, and a cache may keep answering an unchanged
    # file with the old ones.
    def digest_parts(dir)
      digest = Digest::SHA256.new
      [*all_pages_headers, worker_policy].each { digest << "#{_1}\n" }
      Dir.glob("**/*", File::FNM_DOTMATCH, base: dir).sort.each do |rel|
        file = File.join(dir, rel)
        digest << "#{rel}\n#{File.size(file)}\n" << File.binread(file) if File.file?(file)
      end
      digest.hexdigest[0, 12]
    end

    # The name of this build's folder of parts (call it after write_parts).
    def parts_version = @parts_version || raise(BuildError, "the site's parts are not written yet")

    def parts_dir = File.join(@out, "assets", parts_version)

    # A part's path from the site's root: "assets/0123456789ab/site.css".
    def part(name)
      raise BuildError, "a page loads #{name}, which is not among the site's parts" unless File.file?(File.join(parts_dir, name))

      "assets/#{parts_version}/#{name}"
    end

    # The stage window (a second window that mirrors the playground): its page
    # sits at the site's root (served as /stage), the rest of site/stage/ keeps
    # its folders under stage/ among the parts. It is not one of PAGES, so the
    # sitemap, the llms files and the Markdown twins never see it.
    def write_stage(parts)
      Dir.glob(File.join(STAGE, "**", "*"), File::FNM_DOTMATCH).each do |file|
        next unless File.file?(file)

        rel = file.delete_prefix("#{STAGE}/")
        next if rel == "stage.html"

        dest = File.join(parts, "stage", rel)
        FileUtils.mkdir_p(File.dirname(dest))
        FileUtils.cp(file, dest)
      end
    end

    # stage.html names its scripts and styles as "part:NAME".
    def write_stage_page
      page = File.join(STAGE, "stage.html")
      raise BuildError, "#{page} is missing (the playground's stage window button opens it)" unless File.file?(page)

      File.write(File.join(@out, "stage.html"), File.read(page, encoding: "UTF-8").gsub(/(?<=")part:([^"]+)(?=")/) { part($1) })
    end

    # The live view's files the site shares (SHARED), copied from
    # lib/asobi/web. A file of the same name under site/ would be a second
    # copy that drifts from the first: the build refuses it.
    def write_shared(parts)
      SHARED.each do |name, rel|
        source = File.join(WEB, name)
        raise BuildError, "#{source} is missing (the site uses it as #{rel})" unless File.file?(source)

        twin = rel.start_with?("stage/") ? File.join(STAGE, rel.delete_prefix("stage/")) : File.join(ASSETS, rel)
        if File.exist?(twin)
          raise BuildError, "#{twin.delete_prefix("#{ROOT}/")} is a second copy of lib/asobi/web/#{name}; " \
                            "change lib/asobi/web/#{name} and delete the copy"
        end

        FileUtils.mkdir_p(File.dirname(File.join(parts, rel)))
        FileUtils.cp(source, File.join(parts, rel))
      end
    end

    # The headers for every page (the /* block of _headers), one line each.
    # On every page: scripts only from the site itself and the pinned
    # ruby.wasm (the playground's Ruby comes from the address, so a
    # picture that slips through must not be able to run anything).
    # Cloudflare's analytics script and the address it reports to are
    # allowed too: Cloudflare puts that script into the pages on the real
    # domain, and without them the counting stops.
    # Embedding the site elsewhere stays allowed (no frame-ancestors).
    # The microphone stays allowed: the player listens to it.
    def all_pages_headers
      @all_pages_headers ||= begin
        csp = [
          "default-src 'self'",
          "script-src 'self' 'wasm-unsafe-eval' #{RUBY_WASM.fetch("api")} #{CLOUDFLARE_ANALYTICS.fetch("script")}",
          "connect-src 'self' #{RUBY_WASM.fetch("wasm")} #{CLOUDFLARE_ANALYTICS.fetch("connect")}",
          "style-src 'self' 'unsafe-inline'",
          "img-src 'self' data: blob:",
          "media-src 'self' data: blob:",
          "worker-src 'self'",
          "object-src 'none'",
          "base-uri 'self'",
          "form-action 'self'"
        ].join("; ")
        ["Content-Security-Policy: #{csp}", "Strict-Transport-Security: max-age=31536000",
         "Permissions-Policy: camera=(), geolocation=()"].freeze
      end
    end

    # Ruby's worker runs sketches of anybody's (a shared link). On top of the
    # policy every file has (with two, only what both allow is allowed), its
    # own lets it load Ruby and nothing else: not even this site's own pages.
    # The worker gives up the rest by itself (shut in ruby-worker.js).
    def worker_policy
      ["default-src 'none'", "script-src 'self' 'wasm-unsafe-eval' #{RUBY_WASM.fetch("api")}",
       "connect-src #{RUBY_WASM.fetch("wasm")}", "worker-src 'none'"].join("; ")
    end

    # One small script per picture: it registers itself when loaded, so it
    # works from file:// as well as from a server (no fetch of JSON).
    def write_reels
      @results.each_value do |r|
        js = "asobiReel(#{JSON.generate(r.key)}, #{Asobi::Reel.script_json(r.reel)});\n"
        File.write(File.join(@out, "reels", "#{r.key}.js"), js)
      end
      # The tutorials have many pictures each: their pages load the stills as
      # files, when they come near the screen (PageView#picture, file: true).
      @content.articles.flat_map(&:programs).uniq.each do |code|
        r = result_for(code)
        File.write(File.join(@out, "reels", "#{r.key}.svg"), r.still)
      end
    end

    def write_page(page, lang) = write_view({ SONIC_PI => SonicPiView, MIDI => MidiView }.fetch(page, PageView).new(self, page, lang))

    def write_view(view)
      file = page_file(view.page, view.lang)
      FileUtils.mkdir_p(File.dirname(file))
      File.write(file, view.render)
    end

    # A page for each piece of the gallery (WorkView). They are in the sitemap,
    # but have no Markdown twin: examples.md has all of their text and code, and
    # _headers needs a rule for every twin (Cloudflare reads 100 at most).
    def write_work_pages(lang)
      @content.examples.each { |work| write_view(WorkView.new(self, work, lang)) }
    end

    # The address of the picture that a link to the page of piece +id+ shows;
    # nil when it was not drawn yet (rake site:cards), and the page has the
    # site's own.
    def card_url(id)
      "#{SITE_URL}/cards/#{id}.png" if File.file?(File.join(CARDS, "#{id}.png"))
    end

    # What a shared link opens, and where its Remix goes. They are not among
    # PAGES, so the sitemap, the llms files and the Markdown twins never see
    # them.
    #   view.html   shows the sketch and nothing else (view.js)
    #   remix.html  the playground's own bytes at a second address, so that
    #               counting opened pages tells how many people went on from a
    #               shared link (its canonical address is the playground's)
    def write_share_pages(lang)
      File.write(page_file("view", lang), PageView.new(self, "view", lang).partial("view"))
      FileUtils.cp(page_file("playground", lang), page_file("remix", lang))
    end

    def page_file(page, lang) = File.join(*[@out, ("ja" if lang == :ja), "#{page}.html"].compact)

    def write_search_files
      works = @content.examples.map { AsobiSite.work_page(_1["id"]) }
      entries = LANGUAGES.keys.product(pages + works).map do |lang, page|
        alternates = LANGUAGES.keys.map do |alt|
          %(    <xhtml:link rel="alternate" hreflang="#{alt}" href="#{AsobiSite.h(AsobiSite.page_url(page, alt))}"/>)
        end
        alternates << %(    <xhtml:link rel="alternate" hreflang="x-default" href="#{AsobiSite.h(AsobiSite.page_url(page, :en))}"/>)
        "  <url>\n    <loc>#{AsobiSite.h(AsobiSite.page_url(page, lang))}</loc>\n#{alternates.join("\n")}\n  </url>"
      end
      File.write(File.join(@out, "sitemap.xml"), <<~XML)
        <?xml version="1.0" encoding="UTF-8"?>
        <urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:xhtml="http://www.w3.org/1999/xhtml">
        #{entries.join("\n")}
        </urlset>
      XML
      File.write(File.join(@out, "robots.txt"), <<~TXT)
        User-agent: *
        Content-Signal: ai-train=yes, search=yes, ai-input=yes
        Allow: /

        Sitemap: #{SITE_URL}/sitemap.xml
        # LLM context: #{SITE_URL}/llms.txt
      TXT
      File.write(File.join(@out, "llms.txt"), build_llms_txt)
      File.write(File.join(@out, "llms-full.txt"), build_llms_full_txt)
      write_markdown_pages
      write_agent_discovery_files
      FileUtils.cp(File.join(SITE, "404.html"), @out)
    end

    def write_markdown_pages
      LANGUAGES.each_key do |lang|
        PAGES.each_key do |page|
          File.write(File.join(@out, AsobiSite.markdown_path(page, lang)), build_page_markdown(page, lang))
        end
        @content.articles.each do |article|
          text = article.markdown(lang, picture_url: "#{SITE_URL}/pictures/#{article.slug}") { |page| AsobiSite.page_url(page, lang) }
          File.write(File.join(@out, AsobiSite.markdown_path(article.page, lang)),
                     "<!-- Canonical: #{AsobiSite.page_url(article.page, lang)} -->\n\n#{text}")
        end
      end
    end

    def write_agent_discovery_files
      well_known = File.join(@out, ".well-known")
      skills_dir = File.join(well_known, "agent-skills", "asobi")
      FileUtils.mkdir_p(skills_dir)

      skill_md = build_agent_skill_md
      File.write(File.join(skills_dir, "SKILL.md"), skill_md)
      skill_digest = "sha256:#{Digest::SHA256.hexdigest(skill_md)}"

      skill_url = "#{SITE_URL}/.well-known/agent-skills/asobi/SKILL.md"
      File.write(File.join(well_known, "agent-skills", "index.json"), JSON.pretty_generate(
        "$schema" => "https://schemas.agentskills.io/discovery/0.2.0/schema.json",
        "skills" => [
          {
            "name" => "asobi",
            "type" => "skill-md",
            "description" => "Create generative art, looping animations, and pictures that react to clicks and sound in Ruby using the asobi gem (Object to Art. Art to Object.).",
            "url" => skill_url,
            "digest" => skill_digest
          }
        ]
      ) + "\n")

      File.write(File.join(well_known, "ai-catalog.json"), JSON.pretty_generate(
        "specVersion" => "1.0",
        "host" => {
          "displayName" => "asobi",
          "description" => UI[:en][:seo_descriptions]["index"],
          "documentationUrl" => "#{SITE_URL}/",
          "logoUrl" => OG_IMAGE_URL
        },
        "entries" => [
          {
            "identifier" => "urn:air:asobi.myura.me:docs:llms",
            "displayName" => "asobi llms.txt Summary",
            "type" => "text/markdown",
            "url" => "#{SITE_URL}/llms.txt",
            "description" => "Concise architectural summary, Object to Art concept, quick example, and #{@content.words.size}-word index for LLMs.",
            "representativeQueries" => [
              "what is the asobi Ruby gem",
              "asobi Object to Art concept overview",
              "asobi Ruby creative coding quickstart"
            ]
          },
          {
            "identifier" => "urn:air:asobi.myura.me:docs:llms-full",
            "displayName" => "asobi Complete Documentation (llms-full.txt)",
            "type" => "text/markdown",
            "url" => "#{SITE_URL}/llms-full.txt",
            "description" => "Complete English documentation for asobi including guide, full #{@content.words.size}-word reference, gallery examples, and FAQ.",
            "representativeQueries" => [
              "full asobi Ruby API reference",
              "how to animate SVG in Ruby with asobi",
              "complete asobi examples and FAQ"
            ]
          },
          {
            "identifier" => "urn:air:asobi.myura.me:skill:asobi",
            "displayName" => "asobi Agent Skill (SKILL.md)",
            "type" => "text/markdown",
            "url" => skill_url,
            "description" => "Authoritative instructions and syntax rules for AI coding agents writing asobi Ruby sketches.",
            "representativeQueries" => [
              "write an asobi Ruby sketch",
              "convert a Ruby class into SVG art with to_art",
              "create looping SVG motion in Ruby"
            ]
          },
          {
            "identifier" => "urn:air:asobi.myura.me:docs:reference-md",
            "displayName" => "asobi Reference (Markdown)",
            "type" => "text/markdown",
            "url" => "#{SITE_URL}/reference.md",
            "description" => "Machine-friendly Markdown version of the complete word reference.",
            "representativeQueries" => [
              "asobi to_art signature and examples",
              "asobi motion methods spin orbit trail"
            ]
          },
          {
            "identifier" => "urn:air:asobi.myura.me:app:playground",
            "displayName" => "asobi Browser Playground (ruby.wasm & WebMCP)",
            "type" => "text/html",
            "url" => "#{SITE_URL}/playground",
            "description" => "Zero-install browser editor powered by ruby.wasm with WebMCP tools for running Ruby sketches and previewing their art live on Canvas.",
            "representativeQueries" => [
              "try asobi Ruby code in browser",
              "run an asobi sketch online without install"
            ]
          }
        ]
      ) + "\n")

      File.write(File.join(well_known, "api-catalog"), JSON.pretty_generate(
        "linkset" => [
          {
            "anchor" => "#{SITE_URL}/",
            "service-doc" => [
              { "href" => "#{SITE_URL}/reference", "type" => "text/html" },
              { "href" => "#{SITE_URL}/reference.md", "type" => "text/markdown" },
              { "href" => "#{SITE_URL}/guide.md", "type" => "text/markdown" }
            ],
            "describedby" => [
              { "href" => "#{SITE_URL}/llms.txt", "type" => "text/markdown" },
              { "href" => "#{SITE_URL}/llms-full.txt", "type" => "text/markdown" },
              { "href" => "#{SITE_URL}/.well-known/ai-catalog.json", "type" => "application/json" }
            ],
            "related" => [
              { "href" => "#{SITE_URL}/.well-known/agent-skills/index.json", "type" => "application/json" },
              { "href" => "#{SITE_URL}/sitemap.xml", "type" => "application/xml" }
            ]
          }
        ]
      ) + "\n")

      File.write(File.join(well_known, "poppy.json"), JSON.pretty_generate(
        "protocol_version" => "0.1",
        "organization" => {
          "name" => "asobi",
          "domain" => "asobi.myura.me"
        },
        "web" => {
          "url" => "#{SITE_URL}/",
          "documentation_url" => "#{SITE_URL}/guide",
          "llms_txt" => "#{SITE_URL}/llms.txt",
          "sitemap_url" => "#{SITE_URL}/sitemap.xml"
        }
      ) + "\n")

      # Functions (functions/_middleware.js) answer Accept: text/markdown on the
      # page URLs only. Listing exactly those keeps every other file (assets,
      # reels, .md, .well-known) on the plain static server, free of Functions
      # quota. And /stars and /steps are functions of their own
      # (functions/stars.js, functions/steps.js).
      File.write(File.join(@out, "_routes.json"), JSON.generate(
        "version" => 1,
        "include" => LANGUAGES.keys.product(pages).map { |lang, page| AsobiSite.page_path(page, lang) } + ["/stars", "/steps"],
        "exclude" => []
      ) + "\n")

      link_header = %w[
        </.well-known/api-catalog>;\ rel="api-catalog"
        </llms.txt>;\ rel="describedby";\ type="text/markdown"
        </reference>;\ rel="service-doc"
        </.well-known/agent-skills/index.json>;\ rel="agent-skills"
      ].join(", ")
      # Cloudflare applies EVERY rule whose pattern matches and joins equal
      # header names with ", ", and a * matches slashes too. So the rules must
      # stay disjoint (test/site_test.rb checks every file), but for the second
      # policy of Ruby's worker: policies may be joined. Markdown gets one
      # exact rule per real file, not /*.md: headers also go on 404 responses,
      # and a wildcard would label the HTML 404 page of /nope.md as Markdown.
      markdown_rules = AsobiSite.markdown_paths(pages).map do |path|
        "#{path}\n  Content-Type: text/markdown; charset=utf-8\n  Access-Control-Allow-Origin: *"
      end.join("\n")
      File.write(File.join(@out, "_headers"), <<~HEADERS)
        /*
          #{all_pages_headers.join("\n  ")}
        /
          Link: #{link_header}, </index.md>; rel="alternate"; type="text/markdown"
        /ja/
          Link: #{link_header}, </ja/index.md>; rel="alternate"; type="text/markdown"
        /#{part("ruby-worker.js")}
          Content-Security-Policy: #{worker_policy}
        /.well-known/api-catalog
          Content-Type: application/linkset+json; profile="https://www.rfc-editor.org/info/rfc9727"
          Access-Control-Allow-Origin: *
        /.well-known/agent-skills/index.json
          Content-Type: application/json; charset=utf-8
          Access-Control-Allow-Origin: *
        /.well-known/ai-catalog.json
          Content-Type: application/json; charset=utf-8
          Access-Control-Allow-Origin: *
        /.well-known/poppy.json
          Content-Type: application/json; charset=utf-8
          Access-Control-Allow-Origin: *
        #{markdown_rules}
        /llms.txt
          Content-Type: text/markdown; charset=utf-8
          Access-Control-Allow-Origin: *
        /llms-full.txt
          Content-Type: text/markdown; charset=utf-8
          Access-Control-Allow-Origin: *
      HEADERS
    end

    def build_agent_skill_md
      words_summary = GROUPS.filter_map do |g|
        list = @content.words.select { _1["group"] == g }
        next if list.empty?

        "- **#{g}** (#{list.size}): #{list.map { "`#{_1["word"]}`" }.join(", ")}"
      end.join("\n")

      <<~MD
        ---
        name: asobi
        description: Write creative coding sketches, generative art, and pure-function looping animations in Ruby using the asobi gem (Object to Art. Art to Object.). Use when converting Ruby numbers, strings, arrays, hashes, or custom classes into SVG or standalone looping HTML, or when making pictures react to clicks, keys, a microphone or music and play sound.
        ---

        # asobi (Ruby Creative Coding — Object to Art. Art to Object.)

        `asobi` is a zero-dependency Ruby >= 3.2 creative coding library built around one loop:

        1. **Object to Art**: Convert any Ruby value (`Numeric`, `String`, `Array`, `Range`, `Hash`, or custom classes defining `def to_art`) into a picture with `to_art`.
        2. **Art to Object**: Every picture (`Asobi::Art`) and motion (`Asobi::Motion`) is an immutable Ruby value. Chain methods (`colored`, `move`, `rotate`, `in_fan`, `spin`, `glowing`) or combine with `+`, `on`, `beside`, `above` without mutating a shared canvas.

        ## Installation & Execution

        - Install: `gem install asobi` (no native dependencies; Ruby >= 3.2 stdlib only).
        - Pure mode (no core extensions on `Numeric`/`String`/`Array`/`Hash`): `require "asobi/pure"` (`Asobi.art(obj)` instead of `obj.to_art`).
        - Local live coding: `asobi sketch.rb` (opens browser live view and reloads on save).
        - Headless / Script export:
          - `art.save("out.svg")` exports static SVG (or `motion.save("out.html")` for standalone looping HTML).
          - `art.to_svg` returns SVG markup as a String.
          - Sketches evaluated interactively end with `show art, on: :black, grain: true`.

        ## Critical Rules & Gotchas

        - Coordinates are centered at `[0, 0]`, with positive `y` pointing down (`up:` subtracts `y`).
        - All parameters have sensible defaults (`circle` works with zero arguments).
        - Motion durations (`spin(every: 6)`, `orbit(40, every: 6)`) must be **non-negative** (`>= 0`). To spin or orbit counter-clockwise, pass `clockwise: false` instead of a negative `every:`.
        - Do not call `array.to_art` and then `.in_fan`: `array.to_art` lays items out in a row first; build centered items (`petal(...).repeat(n).in_fan`) or arrange with `.in_ring(r)`.
        - Removed in 0.3.0: `grow` / `shrink` (use `scale(2)`, `scale(0.5)`), `0.25.turn` (write degrees: `90`), `gray(50)` (use the colour `:gray` or `hsl(0, 0, 50)`), and the shapes `moon`, `drop`, `cloud`.

        ## Tempo, Noise, Kaleidoscope & Anchors

        - Count motions in beats: `bpm 128` on its own line before the motion words, then `flower.spin(beats: 16).pulse(beats: 1)`. `beats(4)` (alias `beat`) answers seconds that remember they are beats, for `one_by_one(gap: beats(0.25))` or `trail(gap: beats(0.125))`; `every: beats(8)` is the same as `beats: 8`. Give a motion word `every:` or `beats:`, never both. The tempo is 120 at the start of every run.
        - The beat can come from outside while the picture plays: `bpm on_osc("/beat"), start: 128` (one message, one beat), `bpm on_midi(:clock)` (a DAW, a drum machine or DJ software) or `bpm when_pressed("t")` (tapped by hand). Motions written in beats follow it; motions written in seconds do not. `start:` is the tempo until the first beat (120 if left out). NOT allowed: `bpm on_beat` (a kick is not always a beat) and `bpm by(...)`.
        - `noise(x = 0, y = 0, z = 0, loop: nil, radius: 1, seed: nil)` answers a Float from 0 to 1 (a number, not a picture) that changes smoothly. Inside `animate { |pic, t| ... }`, `noise(i * 0.2, loop: t)` loops without a seam; a bigger `radius:` changes more per loop. Without `seed:` it follows the run's seed (stable while editing, new each start), like `scattered`.
        - `art.kaleidoscope(6)` (or `kaleidoscope(slices, mirror: false)`) shows only the wedge just right of straight up from the origin, laid round in mirrored pairs: move the content into that wedge first (`.move(up: 40)`); if nothing of the picture is there, it looks from the side the picture is on. It works on motions (`star.orbit(30).kaleidoscope(8)`). The picture is written once per frame and every slice reuses it (`<use>`), so a reel stays about the size of the picture plus a small window per slice; the browser still paints every slice.
        - Anchors: `rotate(30, around: :bottom)` and `scale(height: 2, from: :bottom)` take `:center`, `:top`, `:bottom`, `:left`, `:right`, the four corners (`:top_left` ...), `:origin` (the default) or `[x, y]`. `in_row(gap: 4, align: :bottom)` / `beside(..., align:)` take `:top`, `:center`, `:bottom`; `in_column(align: :left)` / `above(..., align:)` take `:left`, `:center`, `:right`.
        - Picking from a group keeps it a picture: `dots.take(5)`, `drop`, `first(3)`, `last(3)`, `dots[2..5]`, `select { }`, `reject { }` answer a Many with the same places and group style; `dots[0]`, `first` and `last` answer one picture.
        - Colours between two ends (gradients, `shift_color`) are mixed in Oklab, so the middle stays vivid (blue to yellow passes turquoise). An array of arrays `to_art` is a table with aligned columns; a hash is two aligned columns.

        ## Reactions & Sound

        - A reaction word comes right after a motion and says who turns its frames instead of the clock: `flower.pulse.when_clicked`, `flower.spin.while_hovered`, `string.pulse.when_hovered` (once each time the pointer comes over it, to its end), `flower.spin.when_pressed("a")`, `ring.pulse.on_beat` (the microphone) or `on_beat(:music)`.
        - `by` picks the frame from a value: `by(:mouse_x)`, `by(:mouse_y)`, `by(:mic)`, `by(:mic, :low)` (also `:mid`, `:high`, `:pitch`), `by(:music)`, `by(:music, :low)`.
        - The answer is still a picture: `dot.pulse.when_clicked.repeat(12).in_ring(60)` gives twelve dots that each react on their own.
        - `play "song.mp3"` is a top-level word like `show`: one song per sketch, looped, read from the sketch's folder (`volume: 0.5` to turn it down). `:music` means the sound asobi itself plays.
        - `sounding(sound)` comes right after `when_clicked`, `while_hovered`, `when_hovered`, `when_pressed`, `on_beat`, `on_osc` or `on_midi`, never after `by(...)` or a plain motion. Sounds: `:pop`, `:kick`, `:snare`, `:hat`, `:clap`, `:bell`, or a note such as `:c4`, `:cs4`, `"Bb3"`.
        - Browsers start sound and the microphone only after a click or key press on the picture. A saved `.html` still reacts and carries its song (up to 20 MB); a saved `.svg` shows the picture at rest.
        - `show art, controls: false` hides the buttons for projecting; `m` mutes, and `f` fills the screen (in the local live view it is for performing, see below).
        - The local live view (`asobi sketch.rb`): `0` shows the picture alone, `1` or `3` puts the code beside it, `c` shows or hides the code (it lies over the picture), `r` records. To perform on one screen: `f` fills it with the picture, `Enter` starts writing over the picture, `⌘/Ctrl+Enter` saves to the sketch's file and runs it, `Esc` stops writing, `Ctrl+Shift+H` hides the code at once, `Tab` shows the tempo, knobs and keys. Only the window asobi opened can write, and only to that one file; on Linux or with `--no-open`, open the address with `#` and a key that the terminal prints. A Stage window (`/stage`, `/stage#side`) mirrors the picture and code for a projector and makes no sound. A moving sketch keeps playing while an edit is being built.

        ## Sums with live values

        - `by(...)`, `on_beat`, `on_osc(...)`, `on_midi(...)` and `when_pressed(...)` on their own are values from 0 to 1. Do sums with them (`+ - * / **`, `.abs`, `.clamp(0, 30)`) and write the result wherever a picture word takes a number: `circle(10 + by(:music, :low) * 40)`, `move(right: x * 50, down: y * 50)`, `colored(hsl(x * 360, 90, 60))`, `glowing(low * 8)`, `show art, glitch: low * 0.5`, `flower.pulse.by(low * 2)` (`by` and effects hold it to 0..1). The browser does the sums; Ruby does not run again. The Canvas renderer (the default) only.
        - NOT allowed: counts (`repeat(n)`, polygon and star points, `kaleidoscope(n)`, grid columns), times (`every:`, `beats:`, `animate(n)`, a gap in seconds), numbers of motion words (`pulse(to: low)`; write `flower.pulse(to: 3).by(low)` or `flower.scale(1 + low)`), `noise(low)`, the colours of `shift_color`, the background and other `show`/`save` settings (`on:`, `paper:`, `grain:`) and `volume:` (the error says what to write instead).
        - One number follows one value: `low * 10 + high * 10` is an error; only `move` can take a different value for each direction. A value cannot be compared (`low > 0.5`; use `clamp` or `fade(from: 0, to: 1).by(low)`), and Ruby's own words (`Math.sin(low)`, `low.round`) are errors too. Only `if low` and `"\#{low}"` run silently, once, and do not follow it.
        - To scatter or arrange several groups together, put them in an array: `[a, b].to_art.scattered(over: 300)` (`(a + b).scattered` scatters just the two groups).
        - A sum that leaves a word's range is an error at that line: `circle((low * 40 - 10).clamp(0, 30))`.
        - A knob can start anywhere: `by(:slider, :size, start: 0.5)`; give one knob only one start (make it once and reuse it).

        ## Photos and logos

        - `image("cat.jpg")` makes a photo or logo a picture (PNG, JPG, SVG; 10 MB each; 16 per picture), with the longer side 100; `image("cat.jpg", 80)`, `width:`, `height:` (both stretch it). All picture words work on it: `image("cat.jpg", 200).spin(every: 20).kaleidoscope(8)`.
        - The file lies next to the sketch. `.colored(:hotpink)` on the image itself paints what can be seen (on a group, `colored(..., all: true)`).
        - The copies asobi shows or saves leave out the camera's records, such as the place. A saved `.html` or `.svg` holds the photo. In the playground, "Choose file" or a drop puts the file's name in the code; a shared link does not carry the file.
        - `renderer: :svg` cannot draw a moving picture with a photo.

        ## OSC: Sonic Pi and other music tools

        - Receiving: `ring.flash.on_osc("/kick")` plays once per message; `by(:osc, "/bass")` follows the first number (0 to 1; `in: 0..127` for another range). The live view listens on port 4568 (`asobi sketch.rb --osc 9000`).
        - Following Sonic Pi's beat: `bpm on_osc("/beat"), start: 128` in the sketch, and in Sonic Pi `use_osc "127.0.0.1", 4568` with `live_loop :beat do; use_bpm 128; osc "/beat", tick; sleep 1; end`. The number says which beat it is and can be left out.
        - Sending: `sending("/step")` comes after a motion (sends each time it starts over; with `one_by_one` each copy sends with its index last) or after a reaction word (`dot.pulse.when_clicked.sending("/note", 60)`; a value is allowed there). `send_osc "/cutoff", by(:slider, :cutoff)` is a line of its own, like `show`, and needs at least one value. A still picture cannot `sending`, and `by(...)` cannot be followed by it. Up to 8 numbers or strings per message, 16 addresses per picture.
        - Where it goes: Sonic Pi on this computer (`127.0.0.1:4560`). Only the command changes it: `asobi sketch.rb --osc-to 9000` or `--osc-to 192.168.1.5:9000`; a sketch cannot. The playground and a saved `.html` send nothing.
        - In Sonic Pi always write `use_real_time` and wait with `sync "/osc*/step"`, start with `use_bpm 120`, and send back with `use_osc "127.0.0.1", 4568` (not `localhost`).

        ## MIDI: controllers and clocks

        - `by(:midi, cc: 21)` follows a knob or fader (0 to 1), `by(:midi, note: 36)` is how hard a pad or key is held, `by(:midi, :pitch)` how high the last key was. `ring.flash.on_midi(note: 36)` plays once per hit (`toggle: true` makes the pad a switch, `on_midi` alone means any pad or key, `on_midi(cc: 41)` a button that sends a control number). `channel: 10` (1 to 16) hears one channel only; without it, all.
        - Numbers differ from controller to controller. Do not guess them: ask the user to press `L`, touch the knob or pad and read its number (`cc 21 0.50`).
        - It works in Chrome, Edge and Firefox (not Safari), in the live view, the playground and a saved `.html`, after one click on the picture and the browser's permission. Up to 32 knobs, pads and keys per picture. asobi receives MIDI and does not send it.

        ## Limits

        - A huge count stops with an error at once: `repeat` 1,000,000; `polygon` sides and `star` points 100,000; `kaleidoscope` slices, `trail` count and `wave` waves 10,000; an `arc` 1,000 turns.

        ## Vocabulary (#{@content.words.size} Words in #{GROUPS.size} Groups)

        #{words_summary}

        ## Documentation Endpoints

        - Human Reference: #{SITE_URL}/reference (Markdown: #{SITE_URL}/reference.md)
        - Full LLM Context: #{SITE_URL}/llms-full.txt
        - Interactive ruby.wasm Playground: #{SITE_URL}/playground
      MD
    end

    def build_llms_txt
      home = @content.home
      words_by_group = GROUPS.filter_map do |g|
        list = @content.words.select { _1["group"] == g }
        next if list.empty?

        "- **#{g}** (#{list.size}): #{list.map { "`#{_1["word"]}`" }.join(", ")}"
      end.join("\n")
      tagline = home ? home["tagline"][:en] : "Object to Art. Art to Object."
      articles = (home ? home["articles"] : []).map do |a|
        "\n- Article (#{a["lang"] == :ja ? "Japanese" : "English"}, #{a["site"]}): #{a["name"]} — #{a["url"]}"
      end.join
      tutorials = @content.articles.map do |a|
        "\n- [#{a.title(:en)}](#{SITE_URL}/#{a.page}) · [Markdown](#{SITE_URL}/#{a.page}.md): #{a.description(:en)}"
      end.join
      lead = home && home["lead"] ? home["lead"][:en].delete("`") : "Turn Ruby numbers, arrays, and your own classes into pictures and looping animations with to_art."
      <<~MD
        # asobi

        > #{tagline} #{lead}

        - Gem: `asobi` (v#{AsobiSite.version}, Ruby >= 3.2, zero runtime dependencies, MIT License)
        - Module: `Asobi` (`require "asobi"` or `require "asobi/pure"` for no core extensions)
        - Website: #{SITE_URL}/
        - Japanese Website: #{SITE_URL}/ja/
        - Full LLM Context: #{SITE_URL}/llms-full.txt
        - Markdown on request: every page URL answers in Markdown with `Accept: text/markdown` (`curl -H "Accept: text/markdown" #{SITE_URL}/reference`)
        - Agent Skill: #{SITE_URL}/.well-known/agent-skills/asobi/SKILL.md
        - AI Catalog (ARD): #{SITE_URL}/.well-known/ai-catalog.json
        - Source Code: #{GITHUB_URL}
        - RubyGems: #{RUBYGEMS_URL}#{articles}

        ## Core Concept: Object to Art. Art to Object.

        1. **Object to Art**: Ask any Ruby object for `to_art` (like `to_s` or `to_a`).
           - `Numeric`: circle of that radius (negative = outlined, `0` = nothing, or pass `as: star`).
           - `String` / `Symbol`: text picture (`"asobi".chars.to_art` for per-letter styling).
           - `Array` / `Range`: row of pictures; an array of arrays is a table whose columns line up (cells centred).
           - `Hash`: two aligned columns, one row per pair: keys flush right against their values, values flush left.
           - Custom classes: define `def to_art` (optionally `include Asobi::Art` to chain words like `spin`, `colored`, `move`).
        2. **Art to Object**: Every picture is an immutable Ruby value (`Data` / `Asobi::Art`). Calling `.colored(:crimson)` or `.rotate(45)` returns a new picture without mutating the original—never mutating a global canvas.
        3. **Pure-Function Motion**: Animations (`Asobi::Motion`) are pure functions of `seconds -> art`, allowing live browser reload without resetting motion phase and clean `.trail` afterimages.
        4. **Reactions and Sound**: A word after a motion says who turns its frames instead of the clock: `when_clicked`, `while_hovered`, `when_hovered`, `when_pressed("a")`, `on_beat`, `on_midi(note: 36)`, or `by(:mouse_x)` / `by(:mic, :low)` / `by(:music)` / `by(:midi, cc: 21)`. On its own, `by(...)` is a value you can do sums with and write where a number goes: `circle(10 + by(:music, :low) * 40)` (not for counts or times). `play "song.mp3"` loops a song, and `sounding(:kick)` or `sounding(:c4)` after a reaction plays a synthesized drum sound or note. `image("cat.jpg")` is a photo or logo as a picture (PNG, JPG, SVG). Editing the code does not restart the song, for live coding and VJ sets. In the live view a picture also talks OSC both ways: `on_osc("/kick")` receives, `sending("/step")` and `send_osc` send (to Sonic Pi on port 4560; `asobi sketch.rb --osc-to N` changes it).
        5. **Live Coding to a Tempo**: `bpm 128` sets the tempo and every motion word takes `beats:` (`spin(beats: 8)`); the beat can also come from outside with `bpm on_osc("/beat")`, `bpm on_midi(:clock)` or `bpm when_pressed("t")`; `noise(x, loop: t)` gives smooth numbers that loop seamlessly inside `animate`; `kaleidoscope(6)` lays mirrored slices round the centre; gradients and `shift_color` mix colours in Oklab so their middles stay vivid. The local live view shows the picture alone (`0`) or beside its code (`1`), lets you write over the picture in full screen (`F`, then `Enter`; `⌘/Ctrl+Enter` runs it and saves the file), and opens a silent Stage window for a projector.

        ## Quick Example

        ```ruby
        require "asobi"

        class Planet
          include Asobi::Art
          def initialize(size, distance, color, year) = (@size, @distance, @color, @year = size, distance, color, year)
          def to_art = ring(@distance, 0.4).colored(:dimgray) + circle(@size).colored(@color).orbit(@distance, every: @year)
        end

        stars = [3, 1, 4, 1, 5, 9].to_art(as: star).in_ring(38).colored(:hotpink, :gold, :cyan)
        show stars.spin(every: 6).glowing, on: :black, grain: true
        ```

        ## Documentation Pages (HTML & Markdown)

        - [Home (English)](#{SITE_URL}/) · [Markdown](#{SITE_URL}/index.md): Overview, Object ⇄ Art loop, live stage, FAQ
        - [Getting Started (#{@content.guide.size} chapters)](#{SITE_URL}/guide) · [Markdown](#{SITE_URL}/guide.md): Step-by-step tutorial
        - [Reference (#{@content.words.size} words)](#{SITE_URL}/reference) · [Markdown](#{SITE_URL}/reference.md): Complete API vocabulary with live Canvas examples
        - [Examples (#{@content.examples.size} pieces)](#{SITE_URL}/examples) · [Markdown](#{SITE_URL}/examples.md): Finished sketches, each also on a page of its own
        - [#{AsobiSite.sonic_pi_words["title"][:en]}](#{SITE_URL}/#{SONIC_PI}) · [Markdown](#{SITE_URL}/#{SONIC_PI}.md): A picture that moves with Sonic Pi, with both programs to copy; following its tempo; ringing it from a picture; live coding on the full screen
        - [#{AsobiSite.midi_words["title"][:en]}](#{SITE_URL}/#{MIDI}) · [Markdown](#{SITE_URL}/#{MIDI}.md): Knobs, pads and keys of a MIDI controller, and the tempo of a DAW (MIDI clock)#{tutorials}
        - [Browser Playground (ruby.wasm)](#{SITE_URL}/playground) · [Markdown](#{SITE_URL}/playground.md): Zero-install live Ruby editor
        - 日本語: [トップ](#{SITE_URL}/ja/) · [はじめかた](#{SITE_URL}/ja/guide.md) · [リファレンス](#{SITE_URL}/ja/reference.md) · [見本集](#{SITE_URL}/ja/examples.md) · [#{AsobiSite.sonic_pi_words["title"][:ja]}](#{SITE_URL}/ja/#{SONIC_PI}.md) · [#{AsobiSite.midi_words["title"][:ja]}](#{SITE_URL}/ja/#{MIDI}.md) · [遊び場](#{SITE_URL}/ja/playground.md)

        ## Vocabulary Index (#{@content.words.size} words in #{GROUPS.size} groups)

        #{words_by_group}
      MD
    end

    def build_llms_full_txt
      lines = [build_llms_txt.rstrip, "", "---", ""]
      lines.concat(markdown_guide_lines(:en, heading_level: 2))
      lines << "---"
      lines << ""
      lines.concat(markdown_reference_lines(:en, heading_level: 2))
      lines << "---"
      lines << ""
      lines.concat(markdown_examples_lines(:en, heading_level: 2))
      lines.concat(markdown_community_lines(:en, heading_level: 2))
      if @content.home && @content.home["faq"] && !@content.home["faq"].empty?
        lines << "---"
        lines << ""
        lines.concat(markdown_faq_lines(:en, heading_level: 2))
      end
      lines.join("\n")
    end

    def build_page_markdown(page, lang)
      ui_lang = UI.fetch(lang)
      canonical = AsobiSite.page_url(page, lang)
      lines = ["<!-- Canonical: #{canonical} -->", ""]
      case page
      when "index"
        home = @content.home
        lines << "# asobi — #{home["tagline"][lang]}"
        lines << ""
        lines << "> #{home["lead"][lang]}" if home["lead"]
        lines << ""
        lines << "#{ui_lang[:install]}: `gem install asobi`"
        lines << ""
        lines << home["install"][lang]
        lines << ""
        unless home["articles"].empty?
          lines << "## #{ui_lang[:articles_label]}"
          lines << ""
          home["articles"].each do |a|
            note = a["lang"] == lang ? "" : " (#{ui_lang[:"written_in_#{a["lang"]}"]})"
            lines << "- #{a["date"][lang]} · #{a["site"]}: [#{a["name"].gsub(/[\[\]]/) { "\\#{_1}" }}](#{a["url"]})#{note}"
          end
          lines << ""
        end
        lines << "## #{ui_lang[:philosophy]}"
        lines << ""
        home["philosophy"].each_with_index { |p, i| lines << "#{i + 1}. #{p[lang]}" }
        lines << ""
        lines << "```ruby"
        lines << AsobiSite.display_code(home["hero_code"]).rstrip
        lines << "```"
        lines << ""
        if home["cycle"]
          lines << "## #{ui_lang[:cycle_title]}"
          lines << ""
          lines << ui_lang[:cycle_lead]
          lines << ""
          home["cycle"]["sides"].each do |s|
            lines << "### #{s["title"][lang]}"
            lines << ""
            lines << s["text"][lang]
            lines << ""
            lines << "```ruby"
            lines << s["code"].rstrip
            lines << "```"
            lines << ""
          end
          unless home["cycle"]["conversions"].empty?
            lines << "### #{ui_lang[:conversions_title]}"
            lines << ""
            home["cycle"]["conversions"].each do |cv|
              lines << "- **#{cv["kind"][lang]}**: #{cv["result"][lang]} (`#{cv["code"].strip.tr("\n", "; ")}`)"
            end
            lines << ""
          end
        end
        if home["comparison"] && !home["comparison"]["rows"].empty?
          lines << "## #{ui_lang[:compare_title]}"
          lines << ""
          lines << "| #{ui_lang[:compare_aspect]} | #{ui_lang[:compare_asobi]} | #{ui_lang[:compare_canvas]} |"
          lines << "| --- | --- | --- |"
          home["comparison"]["rows"].each do |r|
            lines << "| #{r["aspect"][lang]} | #{r["asobi"][lang]} | #{r["canvas"][lang]} |"
          end
          lines << ""
        end
        lines.concat(markdown_faq_lines(lang, heading_level: 2)) if home["faq"] && !home["faq"].empty?
        lines.push("", "## #{ui_lang[:made_title]}", "", AsobiSite.made_text(lang), "")
      when "guide"
        lines << "# #{ui_lang[:guide]} — asobi"
        lines << ""
        lines << ui_lang[:guide_lead]
        lines << ""
        lines.concat(markdown_guide_lines(lang, heading_level: 2, include_banner: false))
      when "reference"
        lines << "# #{ui_lang[:reference]} — asobi"
        lines << ""
        lines << ui_lang[:reference_lead]
        lines << ""
        lines.concat(markdown_reference_lines(lang, heading_level: 2, include_banner: false))
      when "examples"
        lines << "# #{ui_lang[:examples]} — asobi"
        lines << ""
        lines << ui_lang[:examples_lead]
        lines << ""
        lines.concat(markdown_examples_lines(lang, heading_level: 2, include_banner: false))
        lines.push("## #{format(ui_lang[:more_examples_title], AsobiSite.sketches[:more])}", "", AsobiSite.more_examples(lang), "",
                   "[#{format(ui_lang[:more_examples_button], AsobiSite.sketches[:all])}](#{EXAMPLES_URL})", "")
        lines.concat(markdown_community_lines(lang, heading_level: 2))
      when "playground"
        lines << "# #{ui_lang[:playground]} — asobi"
        lines << ""
        lines << ui_lang[:seo_descriptions]["playground"]
        lines << ""
        lines << "```ruby"
        lines << AsobiSite.display_code(@content.home["hero_code"]).rstrip
        lines << "```"
        lines << ""
      when SONIC_PI
        lines.concat(markdown_sonic_pi_lines(lang))
      when MIDI
        lines.concat(markdown_midi_lines(lang))
      end
      lines.join("\n")
    end

    # +text+ as Markdown. Its links to pages of the site get their whole
    # address: this text is read away from the site, too.
    def markdown_words(text, lang)
      text[lang].gsub(/\]\((?!https:)([^)#]+)(#[^)]+)?\)/) { "](#{AsobiSite.page_url($1, lang)}#{$2})" }
    end

    def markdown_code(code, kind) = ["```#{kind}", code.rstrip, "```", ""]

    # Steps to follow (the HTML: _steps.html.erb). What is to paste is not set in under the numbers,
    # so it can be copied as it is.
    def markdown_steps(steps, lang)
      say = ->(text) { markdown_words(text, lang) }
      steps.each.with_index(1).flat_map do |step, n|
        lines = ["#{n}. **#{say[step["title"]]}**#{lang == :ja ? "：" : ": "}#{say[step["text"]]}", ""]
        lines.concat(markdown_code(step["command"], "sh")) if step["command"]
        lines.concat(markdown_code(AsobiSite.program(step["code"]), "ruby")) if step["code"]
        done = step["done"] ? say[step["done"]] : step["see"] && format(UI.fetch(lang)[:step_see], "`#{step["see"]}`")
        [step["after"] && say[step["after"]], done && "✓ #{done}", step["note"] && say[step["note"]]].compact.each { lines.push(_1, "") }
        lines.concat(markdown_trouble(step["trouble"], lang)) if step["trouble"]
        lines
      end
    end

    def markdown_trouble(list, lang)
      items = list.map do |trouble|
        says = trouble["says"].is_a?(Hash) ? trouble["says"][lang] : trouble["says"]
        "- `#{says}`#{lang == :ja ? "：" : ": "}#{markdown_words(trouble["fix"], lang)}"
      end
      ["**#{UI.fetch(lang)[:step_trouble]}**", "", *items, ""]
    end

    # How to install, for every system (the HTML: _install.html.erb).
    def markdown_install_lines(lang, heading_level:, only: nil)
      words = AsobiSite.install_words
      lines = [markdown_words(words["lead"], lang), ""]
      words["systems"].each do |system|
        lines.push("#{"#" * heading_level} #{system["name"]}", "", *markdown_steps(AsobiSite.install_steps(system, only), lang))
        lines.concat(markdown_trouble(AsobiSite.install_trouble(system, only), lang))
      end
      lines
    end

    # The Sonic Pi page as Markdown.
    def markdown_sonic_pi_lines(lang)
      words = AsobiSite.sonic_pi_words
      say = ->(text) { markdown_words(text, lang) }
      own = words["own"]
      lines = ["# #{say[words["title"]]}", "", say[words["lead"]], "", say[words["note"]], ""]
      words["drums"].each { |drum| lines << "- `osc \"#{drum["address"]}\"`: #{say[drum["does"]]}" }
      lines.push("", *markdown_ready(words, lang, only: "sonic_pi"))
      %w[connect tempo back perform].each { lines.concat(markdown_part(words[_1], lang)) }
      lines.push("## #{say[own["title"]]}", "", say[own["text"]].sub(UI.fetch(lang)[:sp_same_colour], UI.fetch(lang)[:sp_same_name]), "")
      own["lines"].each { |line| lines << "- #{say[line["where"]]}#{lang == :ja ? "：" : ": "}`#{line["code"]}`" }
      lines.push("", say[own["names"]], "", "### #{say[own["numbers"]]}", "", "| #{UI.fetch(lang)[:sp_means]} | Sonic Pi | asobi |", "| --- | --- | --- |")
      own["rows"].each { |row| lines << "| #{say[row["means"]]} | `#{row["sound"]}` | `#{row["art"]}` |" }
      lines.push("", say[own["use"]], "", *markdown_code(own["example"], "ruby"), say[own["more"]], "", *markdown_help(words["help"], lang))
    end

    # The MIDI page as Markdown.
    def markdown_midi_lines(lang)
      words = AsobiSite.midi_words
      say = ->(text) { markdown_words(text, lang) }
      own = words["own"]
      lines = ["# #{say[words["title"]]}", "", say[words["lead"]], "", say[words["note"]], "", *markdown_ready(words, lang)]
      %w[knobs clock].each { lines.concat(markdown_part(words[_1], lang)) }
      lines.push("## #{say[own["title"]]}", "", say[own["text"]], "", "| #{UI.fetch(lang)[:midi_plays]} | asobi |", "| --- | --- |")
      own["rows"].each { |row| lines << "| #{say[row["means"]]} | `#{row["art"]}` |" }
      lines.push("", say[own["use"]], "", *markdown_code(own["example"], "ruby"), say[own["more"]], "", *markdown_help(words["help"], lang))
    end

    # What the two pages share (the HTML: _ready, _part and _help.html.erb): how to get ready, a part
    # with its steps, and what to do when the picture doesn't move.
    def markdown_ready(words, lang, only: nil)
      ["## #{words["ready"][lang]}", "", markdown_words(words["skip"], lang), "", *markdown_install_lines(lang, heading_level: 3, only:)]
    end

    def markdown_part(part, lang)
      ["## #{part["title"][lang]}", "", *(part["lead"] && [markdown_words(part["lead"], lang), ""]), *markdown_steps(part["steps"], lang)]
    end

    def markdown_help(help, lang)
      say = ->(text) { markdown_words(text, lang) }
      lines = ["## #{say[help["title"]]}", "", say[help["text"]], ""]
      help["cases"].each do |trouble|
        lines.push("### #{say[trouble["title"]]}", "", say[trouble["text"]], "", *trouble["tries"].map { "- #{say[_1]}" }, "")
      end
      lines
    end

    def markdown_guide_lines(lang, heading_level:, include_banner: true)
      h = "#" * heading_level
      sub = "#" * (heading_level + 1)
      lines = include_banner ? ["#{h} Getting Started Guide", ""] : []
      @content.guide.each_with_index do |ch, i|
        title = lang == :en ? "#{ch["title"][:en]} (#{ch["title"][:ja]})" : ch["title"][lang]
        lines << "#{sub} #{i + 1}. #{title}"
        lines << ""
        ch["steps"].each do |st|
          lines << st["text"][lang]
          lines.push("", *markdown_install_lines(lang, heading_level: heading_level + 2)) if st["install"]
          if st["code"]
            lines << ""
            lines << "```ruby"
            lines << st["code"].rstrip
            lines << "```"
          end
          lines.push("", "[#{st["link"]["text"][lang]}](#{AsobiSite.page_url(st["link"]["page"], lang)})") if st["link"]
          lines << ""
        end
      end
      lines
    end

    def markdown_reference_lines(lang, heading_level:, include_banner: true)
      h = "#" * heading_level
      sub = "#" * (heading_level + 1)
      item = "#" * (heading_level + 2)
      lines = include_banner ? ["#{h} Complete Reference (#{@content.words.size} Words)", ""] : []
      GROUPS.each do |g|
        list = @content.words.select { _1["group"] == g }
        next if list.empty?

        lines << "#{sub} #{UI[lang][:groups][g]} (`#{g}`)"
        summary = UI[lang].dig(:group_summaries, g)
        lines << "" << summary if summary
        lines << ""
        list.each do |w|
          lines << "#{item} `#{w["word"]}` — `#{w["signature"]}`"
          lines << ""
          lines << w["summary"][lang]
          if w["details"]
            lines << ""
            lines << w["details"][lang]
          end
          w["examples"].each do |ex|
            lines << ""
            lines << "```ruby"
            lines << ex["code"].rstrip
            lines << "```"
            lines << "_#{ex["caption"][lang]}_" if ex["caption"]
          end
          lines << ""
        end
      end
      lines
    end

    def markdown_examples_lines(lang, heading_level:, include_banner: true)
      h = "#" * heading_level
      sub = "#" * (heading_level + 1)
      lines = include_banner ? ["#{h} Examples Gallery (#{@content.examples.size} Sketches)", ""] : []
      @content.examples.each do |ex|
        lines << "#{sub} #{ex["title"][lang]} (`#{ex["id"]}.rb`)"
        lines << ex["text"][lang] if ex["text"]
        lines << ""
        lines << AsobiSite.page_url(AsobiSite.work_page(ex["id"]), lang)
        lines << ""
        lines << "```ruby"
        lines << AsobiSite.display_code(ex["code"]).rstrip
        lines << "```"
        lines << ""
      end
      lines
    end

    # "Made with asobi", as on the examples page: where to send a piece, then
    # the pieces people sent, each with its author. Never in the counts.
    # Their title, text and name are someone else's: Markdown's marks in
    # them are escaped, the link's address cannot end early, and the code's
    # fence is longer than any run of backticks inside it.
    def markdown_community_lines(lang, heading_level:)
      ui = UI.fetch(lang)
      sub = "#" * (heading_level + 1)
      lines = ["#{"#" * heading_level} #{ui[:community_title]}", "", ui[:community_lead], "",
               "#{ui[:submit_art]}: #{SUBMIT_ART_URL}", ""]
      @content.community.each do |piece|
        name = AsobiSite.markdown_text(piece["author"])
        code = AsobiSite.display_code(piece["code"]).rstrip
        fence = AsobiSite.markdown_fence(code)
        lines << "#{sub} #{AsobiSite.markdown_text(piece["title"][lang])}"
        lines << format(ui[:community_by], piece["author_url"] ? "[#{name}](#{AsobiSite.markdown_url(piece["author_url"])})" : name)
        lines << "" << AsobiSite.markdown_text(piece["text"][lang]) if piece["text"]
        lines << ""
        lines << "#{fence}ruby"
        lines << code
        lines << fence
        lines << ""
      end
      lines
    end

    def markdown_faq_lines(lang, heading_level:)
      h = "#" * heading_level
      title = lang == :en ? "Frequently Asked Questions" : UI[lang][:faq_title]
      lines = ["#{h} #{title}", ""]
      @content.home["faq"].each do |item|
        lines << "**Q: #{item["q"][lang]}**"
        lines << item["a"][lang]
        lines << ""
      end
      lines
    end

    def template(name)
      @templates[name] ||= ERB.new(File.read(File.join(TEMPLATES, "#{name}.html.erb"), encoding: "UTF-8"), trim_mode: "-").tap do |erb|
        erb.filename = File.join(TEMPLATES, "#{name}.html.erb")
      end
    end

    def say(text) = @log&.puts(text)
  end

  # What a template sees: the data, the language, and helpers.
  class PageView
    include ERB::Util

    attr_reader :page, :lang, :content

    def initialize(builder, page, lang)
      @builder = builder
      @page = page
      @lang = lang
      @content = builder.content
      @words = content.words.to_h { [_1["word"], _1] }
    end

    def render
      body = partial(PAGES.fetch(@page).to_s)
      partial("layout", body:)
    end

    def partial(name, **locals)
      b = binding
      locals.each { |k, v| b.local_variable_set(k, v) }
      @builder.template(name).result(b)
    end

    def ui(key, *args)
      text = UI.fetch(@lang).fetch(key)
      return text.call(*args) if text.respond_to?(:call)

      args.empty? ? text : format(text, *args)
    end

    def t(map) = map && map.fetch(@lang)

    # From this page up to the folder of its language's home page.
    def up = "../" * @page.count("/")

    # Relative path from this page to the site root.
    def root = @lang == :en ? up : "#{up}../"

    # The page of the menu this one belongs to.
    def nav_page = @page

    # Its name in the class of <body>: "page-guide".
    def page_class = "page-#{@page}"

    # Its text as Markdown.
    def markdown_href = "#{File.basename(@page)}.md"

    # The picture a link to this page shows, and what it is.
    def og_image = OG_IMAGE_URL
    def og_image_alt = "asobi — Object to Art. Art to Object."

    # The address of one of the site's own CSS or JS files, from this page:
    # "../assets/0123456789ab/site.css" (see Builder#write_parts).
    def asset(name) = "#{root}#{@builder.part(name)}"

    # A link to a page in this language: clean ("playground", "./" for the
    # home page) unless the build is for opening the files from the disk.
    def href(page, fragment = nil)
      target = if @builder.file_links? then "#{page}.html"
               elsif page != "index" then page
               else up.empty? ? "./" : ""
               end
      "#{up}#{target}#{fragment ? "##{fragment}" : ""}"
    end

    def other_language_href
      folder = @lang == :en ? "#{up}ja/" : "#{up}../"
      return "#{folder}#{"index.html" if @builder.file_links?}" if @page == "index"

      "#{folder}#{@page}#{".html" if @builder.file_links?}"
    end
    def other_lang = @lang == :en ? :ja : :en
    def contact_url = CONTACT_URLS.fetch(@lang)

    def title
      tpl = ui(:seo_titles)[@page]
      return "#{ui(@page.to_sym)} — asobi" unless tpl

      case @page
      when "guide" then format(tpl, content.guide.size)
      when "reference" then format(tpl, content.words.size)
      when "examples" then format(tpl, content.examples.size)
      else tpl
      end
    end

    def meta_description
      tpl = ui(:seo_descriptions)[@page]
      return plain_text(t(content.home && content.home["tagline"])) unless tpl

      case @page
      when "guide" then format(tpl, content.guide.size)
      when "reference" then format(tpl, content.words.size, groups.size)
      when "examples" then format(tpl, content.examples.size)
      else tpl
      end
    end

    def og_type
      case @page
      when "guide", "reference", "examples" then "article"
      else "website"
      end
    end

    def og_locale = @lang == :ja ? "ja_JP" : "en_US"
    def og_locale_alternate = @lang == :ja ? "en_US" : "ja_JP"

    def plain_text(text) = text.to_s.delete("`").gsub(/\s+/, " ").strip

    def structured_data
      canonical = AsobiSite.page_url(@page, @lang)
      home_url = AsobiSite.page_url("index", @lang)
      graph = [
        {
          "@type" => "WebSite",
          "@id" => "#{SITE_URL}/#website",
          "url" => "#{SITE_URL}/",
          "name" => "asobi",
          "inLanguage" => %w[en ja],
          "description" => UI[:en][:seo_descriptions]["index"]
        }
      ]
      if @page == "index"
        graph << software_schema(canonical)
        content.home["films"].each { |film| graph << video_schema(film, canonical) }
        faq = faq_schema
        graph << faq if faq
      else
        graph << breadcrumb_schema(home_url, canonical)
        graph << page_schema(canonical)
      end
      script_json("@context" => "https://schema.org", "@graph" => graph)
    end

    def software_schema(canonical)
      {
        "@type" => %w[SoftwareApplication SoftwareSourceCode],
        "@id" => "#{SITE_URL}/#software",
        "name" => "asobi",
        "alternateName" => ["asobi gem", "Asobi"],
        "slogan" => "Object to Art. Art to Object.",
        "description" => meta_description,
        "url" => canonical,
        "inLanguage" => @lang.to_s,
        "applicationCategory" => "DeveloperApplication",
        "operatingSystem" => "Cross-platform (macOS, Linux, Windows, WebAssembly)",
        "programmingLanguage" => "Ruby",
        "runtimePlatform" => "Ruby >= 3.2, ruby.wasm",
        "softwareVersion" => Asobi::VERSION,
        "license" => "https://opensource.org/licenses/MIT",
        "codeRepository" => GITHUB_URL,
        "installUrl" => RUBYGEMS_URL,
        "sameAs" => [GITHUB_URL, RUBYGEMS_URL],
        "keywords" => SOFTWARE_KEYWORDS,
        "softwareRequirements" => SOFTWARE_REQUIREMENTS,
        "image" => OG_IMAGE_URL,
        "author" => AUTHOR,
        "offers" => { "@type" => "Offer", "price" => "0", "priceCurrency" => "USD" },
        "featureList" => [
          "Object to Art via to_art on numbers, strings, arrays, ranges, hashes, and custom Ruby classes",
          "Immutable Ruby picture values (Asobi::Art)",
          "Pure-function looping animations (Asobi::Motion)",
          "Reactions to clicks, the pointer, keys, the microphone and music (when_clicked, on_beat, by)",
          "Songs and synthesized notes and drum sounds for live coding and VJ sets (play, sounding)",
          "Motion in beats of a tempo (bpm, beats), seamlessly looping noise, kaleidoscopes, and Oklab colour mixing",
          "Zero runtime dependencies beyond Ruby 3.2+ standard library",
          "Live browser reload, SVG and standalone HTML export, and ruby.wasm playground"
        ]
      }
    end

    def video_schema(film, canonical)
      {
        "@type" => "VideoObject",
        "name" => "#{film["title"]} — asobi",
        "description" => t(film["description"]),
        "thumbnailUrl" => "#{SITE_URL}/assets/#{film["id"]}-poster.png",
        "contentUrl" => "#{SITE_URL}/assets/#{film["id"]}.mp4",
        "embedUrl" => "#{canonical}#film-#{film["id"]}",
        "uploadDate" => film["date"],
        "duration" => "PT#{film["seconds"]}S",
        "inLanguage" => "en"
      }
    end

    def faq_schema
      items = content.home && content.home["faq"]
      return nil if items.nil? || items.empty?

      {
        "@type" => "FAQPage",
        "inLanguage" => @lang.to_s,
        "mainEntity" => items.map do |item|
          {
            "@type" => "Question",
            "name" => plain_text(t(item["q"])),
            "acceptedAnswer" => {
              "@type" => "Answer",
              "text" => plain_text(t(item["a"]))
            }
          }
        end
      }
    end

    # The way here from the home page: [name, address] of every page on it.
    def trail(canonical) = [[ui(@page.to_sym), canonical]]

    def breadcrumb_schema(home_url, canonical)
      steps = [[ui(:index), home_url], *trail(canonical)]
      { "@type" => "BreadcrumbList",
        "itemListElement" => steps.each_with_index.map { |(name, item), i| { "@type" => "ListItem", "position" => i + 1, "name" => name, "item" => item } } }
    end

    def page_schema(canonical)
      case @page
      when "guide"
        {
          "@type" => "TechArticle",
          "headline" => title,
          "description" => meta_description,
          "url" => canonical,
          "inLanguage" => @lang.to_s,
          "proficiencyLevel" => "Beginner",
          "dependencies" => "Ruby >= 3.2",
          "about" => { "@id" => "#{SITE_URL}/#software" },
          "author" => AUTHOR
        }
      when "reference"
        {
          "@type" => "TechArticle",
          "headline" => title,
          "description" => meta_description,
          "url" => canonical,
          "inLanguage" => @lang.to_s,
          "about" => { "@id" => "#{SITE_URL}/#software" },
          "author" => AUTHOR
        }
      when "examples"
        {
          "@type" => "CollectionPage",
          "name" => title,
          "description" => meta_description,
          "url" => canonical,
          "inLanguage" => @lang.to_s,
          "about" => { "@id" => "#{SITE_URL}/#software" }
        }
      when "playground"
        {
          "@type" => "WebApplication",
          "name" => title,
          "description" => meta_description,
          "url" => canonical,
          "inLanguage" => @lang.to_s,
          "applicationCategory" => "DeveloperApplication",
          "operatingSystem" => "Web browser (WebAssembly)",
          "browserRequirements" => "Requires WebAssembly and JavaScript",
          "offers" => { "@type" => "Offer", "price" => "0", "priceCurrency" => "USD" }
        }
      end
    end

    def group_summary(group) = ui(:group_summaries)[group]

    def groups
      GROUPS.filter_map do |g|
        list = content.words.select { _1["group"] == g }
        [g, list] unless list.empty?
      end
    end

    def word_href(word, new_tab: false)
      a = AsobiSite.anchor(word)
      @page == "reference" && !new_tab ? "##{a}" : href("reference", a)
    end

    # The playground with +code+ in it; +set+: how its sliders and switches are (a community piece's).
    def play_href(code, set = nil)
      "#{href("playground")}#code=#{AsobiSite.encode_code(code)}#{"&set=#{AsobiSite.encode_set(set)}" if set}"
    end

    # The attributes of a link that opens +code+ in the playground. With
    # data-of, site.js finds the code's picture on the page by its data-reel,
    # and the link takes along how that picture is set just then.
    def opens(code, set = nil)
      r = @builder.result(code)
      %(href="#{h(play_href(code, set))}"#{%( data-of="#{r.key}") if r&.set_by_hand?})
    end

    # How to install (site/data/install.yml), with a switch between the systems. Its headings start at
    # h+level+; +only+: the name of the page, for the steps that are only there.
    def install_part(level:, only: nil) = partial("_install", words: AsobiSite.install_words, level:, only:)

    # A command to paste into a terminal, and its copy button (all its lines at once, without the last line's end).
    def command_box(id, command)
      lines = command.chomp.lines.map { %(<span class="ln" style="--in:0">#{h(_1)}</span>) }
      %(<div class="cmd"><pre><code id="#{id}">#{lines.join}</code></pre>#{copy_button(id)}</div>)
    end

    # Copies the text of the element +id+ (site.js).
    def copy_button(id)
      %(<button type="button" class="small" data-copy="#{id}" data-copied="#{h(ui(:copied_short))}">#{h(ui(:copy))}</button>)
    end

    # The words of a file in site/data as HTML: `code`, and [text](https:... or a page of this site).
    # +words+: does a word of the reference in `code` link there?
    def prose(text, file: "sonic_pi", words: true)
      inline(t(text), words:).gsub(/\[([^\]]+)\]\(([^)\s]+)\)/) do
        label, to = $1, $2
        page, fragment = to.split("#", 2)
        raise BuildError, "site/data/#{file}.yml: a link goes to #{to}, which is not a page" unless to.start_with?("https://") || PAGES.key?(page)

        %(<a href="#{to.start_with?("https://") ? to : href(page, fragment)}">#{label}</a>)
      end
    end

    # Text with `code` spans; a backticked reference word becomes a link.
    # Blank lines separate paragraphs.
    def rich(text, tag: "p")
      return "" if text.nil? || text.strip.empty?

      text.strip.split(/\n\s*\n/).map do |para|
        "<#{tag}>#{inline(para.gsub(/\s*\n\s*/, " "))}</#{tag}>"
      end.join("\n")
    end

    def inline(text, words: true)
      text.split(/(`[^`]+`)/).map do |part|
        if part.start_with?("`") && part.end_with?("`") && part.size > 2
          inner = part[1..-2]
          word = linked_word(inner) if words
          code = "<code>#{h(inner)}</code>"
          word ? %(<a href="#{h(word_href(word))}">#{code}</a>) : code
        else
          h(part)
        end
      end.join
    end

    # The site's own sentences with [text](address) in them (AsobiSite.made_text).
    def links(text)
      h(text).gsub(%r{\[([^\]]+)\]\((https:[^)\s]+|[\w./-]+)\)}) { %(<a href="#{$2}">#{$1}</a>) }
    end

    # The tutorials to choose from, but this page: [page, name, description, the program of its picture].
    def tutorials
      list = content.articles.map { [_1.page, _1.name(@lang), _1.description(@lang), _1.top] }
      [[SONIC_PI, AsobiSite.sonic_pi_words, AsobiSite.drums[:art]], [MIDI, AsobiSite.midi_words, AsobiSite.ribbon]].each do |page, words, code|
        list << [page, plain_text(t(words["title"])).sub(/\A(?:Tutorial: |チュートリアル：)/, ""), t(words["description"]), code]
      end
      list.reject { |page, *| page == @page }
    end

    def sketches = AsobiSite.sketches
    def more_examples_text = links(AsobiSite.more_examples(@lang, sonic_pi_url: href(SONIC_PI), midi_url: href(MIDI)))
    def made_text = links(AsobiSite.made_text(@lang))

    # `circle`, `circle(radius: 12)`, `.repeat` and `a.on(b)` style mentions.
    def linked_word(inner)
      return inner if @words.key?(inner)

      m = inner.match(/\A\.?([a-z_][a-z0-9_]*[?!]?)(?:\(|\z)/) || inner.match(/\A[a-z_][a-z0-9_]*\.([a-z_][a-z0-9_]*[?!]?)(?:\(|\z)/)
      m && @words.key?(m[1]) ? m[1] : nil
    end

    def result_for(code) = @builder.result_for(code)

    # The picture for a piece of code, with a small readout under it. Its
    # picture at 0 seconds is inline SVG, written by Ruby, so it shows at
    # once (also without JavaScript, and with reduced motion). A picture
    # that moves, reacts or has screen effects also gets data-reel: site.js
    # mounts the player on it while it is in view, which draws the reel on
    # a canvas over the SVG (the stage on the home page plays its own:
    # live: false). A page with screen effects loads screen.js (layout).
    # With file: true (a tutorial's program) the still picture is a file next
    # to its reel instead. +set+: how its sliders and switches are when it
    # starts to play (a community piece's); a page with a picture that has
    # any loads sketch-engine.js too.
    #
    # A light background reads as a sheet of paper pinned on the dark stage
    # ("paper"); a dark one as a screen ("screen").
    def picture(code, label, css: "", live: true, readout: true, file: false, set: nil)
      r = result_for(code)
      _, _, w, hgt = r.reel["view"]
      ratio = (w.to_f / [hgt.to_f, 1e-9].max).clamp(0.6, 2.4).round(3)
      bg = r.background
      still = if file then %(<img class="pic-still" src="#{root}reels/#{r.key}.svg" alt="" loading="lazy">)
              else from_assets(r.still('class="pic-still"', ' aria-hidden="true" focusable="false"'))
              end
      player = ""
      if live && r.live?
        player = %( data-reel="#{r.key}")
        player += %( data-every="#{exact(r.every)}") if r.moving?
        player += %( data-set="#{AsobiSite.encode_set(set)}") if set
        @screen ||= r.effects?
        @set_by_hand ||= r.set_by_hand?
      end
      kind = AsobiSite.light?(bg) ? "paper" : "screen"
      pic = %(<div class="pic" role="img" aria-label="#{h(ui(:picture_of, label))}" style="background:#{h(bg)};--r:#{ratio}"#{player}>#{still}</div>)
      %(<div class="shot #{kind} #{css}" style="--r:#{ratio}">#{pic}#{readout ? readout_for(r) : ""}</div>)
    end

    # Inline SVG that shows the site's own pictures by their address, not with the
    # whole file inside (as asobi writes it): a page can have many.
    def from_assets(svg)
      return svg unless svg.include?("<image ")

      AsobiSite.images.each_value.reduce(svg) { |text, file| text.gsub(file.data_uri) { "#{root}#{file.src}" } }
    end

    # Does this page show a picture with screen effects (so it loads screen.js)?
    def screen? = @screen || false

    # Does it show one with sliders or switches (so it loads sketch-engine.js)?
    def set_by_hand? = @set_by_hand || false

    # The truth about what is playing, in the margin, like a sketch's own
    # HUD: "▶ 2.4s · every 4s" for a motion (its time in the loop, which
    # site.js counts on the page's clock; a loop over LOOP_SHOWN seconds
    # shows only the time), "effects" for a still picture with screen
    # effects, "reacts" or "still" for the others, with the size.
    def readout_for(result)
      reel = result.reel
      size = "#{reel["view"][2].round}×#{reel["view"][3].round}"
      unless result.moving?
        return %(<p class="readout" aria-hidden="true"><span class="ro-dot"></span>#{ui(:effects)} · #{size}</p>) if result.effects? && !result.reacts?

        word = result.reacts? ? ui(:reacts) : ui(:still)
        return %(<p class="readout" aria-hidden="true"><span class="ro-dot still"></span>#{word} · #{size}</p>)
      end

      time = %(▶ <span data-t>0.0</span>s)
      loop = result.every <= LOOP_SHOWN ? " · #{ui(:every, seconds(result.every))}" : ""
      %(<p class="readout" aria-hidden="true"><span class="ro-dot"></span>#{time}#{loop}</p>)
    end

    def seconds(value)
      value = value.round(1)
      value == value.round ? value.round.to_s : value.to_s
    end

    # A number of seconds for site.js to count with (more exact than seconds).
    def exact(value)
      value = value.to_f.round(6)
      value == value.round ? value.round.to_s : value.to_s
    end

    def word_list = @word_list ||= content.words.map { _1["word"] }.grep(/\A[a-z_][a-z0-9_]*[?!]?\z/)

    # A code block with Ruby tinting. The text inside is the code itself.
    def code_block(code, fresh: [], css: "code")
      %(<pre class="#{css}"><code>#{AsobiSite.highlight(code, word_list, fresh:)}</code></pre>)
    end

    # The code line by line, so a long line goes on further in than it starts.
    # The lines in +new+ are marked.
    def code_lines(code, new: [])
      code.lines.map do |line|
        %(<span class="ln#{" new" if new.include?(line) && !line.strip.empty?}" style="--in:#{line[/\A */].size}">#{AsobiSite.highlight(line, word_list)}</span>)
      end.join
    end

    # Code laid over a picture line by line, like the live view's `c` key.
    def subtitles(code, css: "subs")
      lines = code.chomp.split("\n", -1).map do |line|
        line.strip.empty? ? %(<span class="sub blank"> </span>) : %(<span class="sub">#{AsobiSite.highlight(line, word_list)}</span>)
      end
      %(<pre class="#{css}"><code>#{lines.join("\n")}</code></pre>)
    end

    def example_by_id(id) = content.examples.find { _1["id"] == id }

    # What the home stage plays: the hero first, then the stage: pieces.
    def stage_pieces
      hero = { "id" => "asobi", "title" => content.home["tagline"], "code" => default_play_code }
      [hero] + content.home["stage"].map { |id| ex = example_by_id(id); ex.merge("code" => AsobiSite.display_code(ex["code"])) }
    end

    # What home.js needs for each piece of the stage (its reel comes from
    # reels/<key>.js).
    def stage_data
      stage_pieces.map do |piece|
        r = result_for(piece["code"])
        @screen ||= r.effects? # the stage's player draws them (screen.js)
        { "id" => piece["id"], "key" => r.key, "file" => "#{piece["id"]}.rb", "background" => r.background, "title" => t(piece["title"]),
          "play" => play_href(piece["code"]), "code" => piece["code"] }
      end
    end

    def gallery_glimpse
      ids = content.home["gallery"] || content.examples.first(3).map { _1["id"] }
      ids.map { example_by_id(_1) }
    end

    def group_title(group) = ui(:groups)[group]

    # Code + its picture + "open in playground".
    def example(code, label, caption: nil)
      partial("_example", code:, label:, caption:)
    end

    # One piece of the examples page: its picture with the code laid over it,
    # its title (+heading+), +label+ (HTML: an official piece's number and
    # file, or who made a piece someone sent), its text, and the Code and
    # playground buttons.
    # +page+: the piece's own page, which its title links to.
    def gallery_piece(piece, label, heading: "h2", page: nil)
      partial("_piece", piece:, code: AsobiSite.display_code(piece["code"]), label:, heading:, page:)
    end

    # "by Name ↗" under a piece someone sent: the name links to their page
    # (ugc nofollow: the site does not vouch for it), or stays plain text.
    def community_credit(piece)
      name = h(piece["author"])
      if piece["author_url"]
        name = %(<a href="#{h(piece["author_url"])}" target="_blank" rel="ugc nofollow noopener">#{name}<span aria-hidden="true"> ↗</span></a>)
      end
      ui(:community_by, name)
    end

    def default_play_code = AsobiSite.display_code(content.home["hero_code"])

    # Where the stage window page is, from this page: it sits at the site's
    # root, clean ("stage") unless the build is for opening files from the disk.
    def stage_href
      "#{root}#{@builder.file_links? ? "stage.html" : "stage"}#{"?lang=ja" if @lang == :ja}"
    end

    # X's page for writing a post (its web intent). The playground's
    # Share → Post on X opens it with ?text=…&url=…&hashtags=… (the
    # sketch's link and SHARE_HASHTAGS: AsobiCodeURL.postOnX in code-url.js).
    X_POST_URL = "https://x.com/intent/tweet"

    def play_config
      ui_keys = %i[loading_ruby ruby_ready running ruby_failed effects_failed crashed blocked copied copy_failed
                   share_text art_code_copied art_code_copy_failed art_code_note reset_confirm
                   save_svg save_html saved_svg saved_html wait_to_save save_failed every still reacts saving_svg
                   song_ready song_too_big photo_ready photo_reading]
      engine_config(ui_keys).merge(
        "stage" => stage_href,
        "view" => href("view"), # the page Share's links open
        "reels" => "#{root}reels/",
        "defaultCode" => default_play_code,
        "defaultKey" => result_for(default_play_code).key,
        "songEmbedLimit" => Asobi::Song::EMBED_LIMIT, # the biggest song a saved asobi.html takes inside it
        # Share → Post on X and Send to Made with asobi (the issue form)
        "postOnX" => X_POST_URL,
        "hashtags" => SHARE_HASHTAGS,
        "submitArt" => SUBMIT_ART_URL
      )
    end

    # The page a shared link opens (view.js).
    def view_config
      engine_config(%i[loading_ruby running ruby_failed blocked view_crashed]).merge("playground" => href("playground"))
    end

    # What the button that chooses a file takes. (By MIME type, too: then a
    # phone turns its own kind of photo into a JPG.)
    def chosen_kinds
      (Asobi::ImageFile::KINDS.to_a.flatten + Asobi::Song::KINDS.keys + ["audio/*"]).uniq.join(",")
    end

    # What a page needs to run a sketch (sketch-engine.js) and to take the
    # files it names (files.js), with these UI texts.
    def engine_config(ui_keys)
      photo_too_big = format(Asobi::Messages::TEXTS.dig(:image_too_big, @lang), file: '"%s"', size: "%s MB")
      {
        "lang" => @lang.to_s,
        "ui" => (ui_keys + %i[file_kind file_unread]).to_h { [_1.to_s, ui(_1)] }
                                                     .merge("too_slow" => ui(:too_slow, PLAY_TIMEOUT),
                                                            "too_slow_whole" => ui(:too_slow, PLAY_WHOLE_TIMEOUT),
                                                            "photo_too_big" => photo_too_big),
        "songKinds" => Asobi::Song::KINDS, # ending => MIME type
        "photoKinds" => Asobi::ImageFile::KINDS,
        "photoLimit" => Asobi::ImageFile::LIMIT,
        "photos" => AsobiSite.images.keys, # image knows these without a file
        "timeout" => PLAY_TIMEOUT * 1000,
        "finishTimeout" => PLAY_WHOLE_TIMEOUT * 1000,
        "assets" => "#{root}assets/",
        "parts" => "#{root}assets/#{@builder.parts_version}/",
        "rubyWasm" => RUBY_WASM,
        "words" => word_list
      }
    end

    def script_json(data) = Asobi::Reel.script_json(data)
  end

  # The page of one piece of the gallery, examples/<id>: its picture, its code,
  # the one thing to change first, and pieces made in a similar way.
  class WorkView < PageView
    LEAD = { en: 120, ja: 70 }.freeze # characters of its text in the description for search

    attr_reader :work

    def initialize(builder, work, lang)
      super(builder, AsobiSite.work_page(work["id"]), lang)
      @work = work
    end

    def render = partial("layout", body: partial("work"))

    def nav_page = "examples"
    def page_class = "page-work"
    def markdown_href = "#{up}examples.md"
    def og_type = "article"
    def og_image = @builder.card_url(work["id"]) || super
    def og_image_alt = @builder.card_url(work["id"]) ? name : super
    def name = plain_text(t(work["title"]))
    def title = format(ui(:work_title), name)
    def number = content.examples.index(work) + 1
    def code = AsobiSite.display_code(work["code"])
    def near = work["near"].map { example_by_id(_1) }

    # Is its picture much wider than high? Then its frame is, too.
    def wide?
      _, _, w, h = result_for(code).reel["view"]
      w > h * 1.5
    end

    def meta_description
      format(ui(:work_description), lead, work["code"].lines.count { !_1.strip.empty? }).strip
    end

    # The first sentences of its text, as many as fit.
    def lead
      sentences = plain_text(t(work["text"])).split(/(?<=[.。])\s*/)
      sentences.drop(1).reduce(sentences.first.to_s) do |said, more|
        longer = "#{said}#{" " if @lang == :en}#{more}"
        longer.size > LEAD.fetch(@lang) ? (break said) : longer
      end
    end

    def trail(canonical) = [[ui(:examples), AsobiSite.page_url("examples", @lang)], [name, canonical]]

    def page_schema(canonical)
      { "@type" => "WebPage", "name" => title, "description" => meta_description, "url" => canonical, "inLanguage" => @lang.to_s,
        "primaryImageOfPage" => { "@type" => "ImageObject", "url" => og_image },
        "mainEntity" => {
          "@type" => "SoftwareSourceCode", "name" => name, "text" => code, "programmingLanguage" => "Ruby", "image" => og_image,
          "codeRepository" => GITHUB_URL, "license" => "https://opensource.org/licenses/MIT", "author" => AUTHOR,
          "isPartOf" => { "@id" => "#{SITE_URL}/#software" }
        } }
    end
  end

  # A page of integrations/: a picture that moves with something outside of asobi, and the steps to
  # get there. Its words are one file of site/data (+file+, which is also the name of its card).
  class IntegrationView < PageView
    def nav_page = "guide"
    def og_type = "article"
    def og_image = @builder.card_url(file) || super
    def og_image_alt = plain_text(t(words["title"]))
    def title = format(ui(:sp_title), t(words["title"]))
    def meta_description = t(words["description"])
    def trail(canonical) = [[ui(:guide), AsobiSite.page_url("guide", @lang)], [plain_text(t(words["title"])), canonical]]

    # One of AsobiSite::PROGRAMS to paste, under the name of where it goes.
    def program_box(name)
      id = "#{name}-code"
      %(<div class="cmd program"><p><b>#{PROGRAMS.fetch(name)}</b>#{copy_button(id)}</p>) +
        %(<pre><code id="#{id}">#{joined(code_lines(AsobiSite.program(name)))}</code></pre></div>)
    end

    def joined(html) = html

    def page_schema(canonical)
      { "@type" => "TechArticle", "headline" => title, "description" => meta_description, "url" => canonical, "inLanguage" => @lang.to_s,
        "image" => og_image, "proficiencyLevel" => "Beginner", "dependencies" => needs,
        "about" => { "@id" => "#{SITE_URL}/#software" }, "author" => AUTHOR }
    end
  end

  # integrations/sonic-pi: its picture is tried here with three pads (site/assets/sonic-pi.js).
  class SonicPiView < IntegrationView
    def file = "sonic_pi"
    def words = AsobiSite.sonic_pi_words
    def page_class = "page-sonic-pi"
    def needs = "Ruby >= 3.2, Sonic Pi"

    # The names of the drums in both programs, each in its own colour.
    def joined(html) = html.gsub(%r{<span class="t-s">(&quot;/(kick|snare|hat)&quot;)</span>}) { %(<b class="ad #{$2}">#{$1}</b>) }
  end

  # integrations/midi: with a controller connected, its picture answers to it here, too.
  class MidiView < IntegrationView
    def file = "midi"
    def words = AsobiSite.midi_words
    def page_class = "page-midi"
    def needs = "Ruby >= 3.2"
  end

  # A tutorial (site/data/learn/SLUG), from its Markdown. The picture of every
  # program is live, right here on the page.
  class ArticleView < PageView
    attr_reader :article

    def initialize(builder, article, lang)
      super(builder, article.page, lang)
      @article = article
    end

    def render = partial("layout", body: partial("article"))
    def nav_page = "guide"
    def page_class = "page-learn"
    def og_type = "article"
    def og_image = @builder.card_url("learn-#{article.slug}") || super
    def og_image_alt = heading
    def heading = article.title(@lang)
    def title = format(ui(:sp_title), heading)
    def meta_description = article.description(@lang)
    def trail(canonical) = [[ui(:guide), AsobiSite.page_url("guide", @lang)], [heading, canonical]]

    def page_schema(canonical)
      { "@type" => "TechArticle", "headline" => title, "description" => meta_description, "url" => canonical, "inLanguage" => @lang.to_s,
        "image" => og_image, "proficiencyLevel" => "Beginner", "dependencies" => "Ruby >= 3.2",
        "about" => { "@id" => "#{SITE_URL}/#software" }, "author" => AUTHOR }
    end

    # The first paragraph, which goes above the picture at the top; and the rest.
    def lead = article.blocks(@lang).first
    def rest = article.blocks(@lang).drop(1)

    def blocks(list)
      before = nil # the program above, to mark what is new in this one
      list.map do |block|
        html = block.kind == :code ? code_html(block, before) : send(:"#{block.kind}_html", block)
        before = block.code if block.kind == :code && block.program?
        html
      end.join("\n")
    end

    # "## 3. Mirror it": its number stands apart, and #step-3 leads here in both languages.
    def heading_html(block)
      number, text = block.text.match(/\A(\d+)\. (.+)\z/)&.captures
      tag = "h#{block.level}"
      return "<#{tag}>#{words(block.text)}</#{tag}>" unless number

      %(<#{tag} id="step-#{number}"><span class="n">#{number}</span> #{words(text)}</#{tag}>)
    end

    def text_html(block)
      %(<p#{' class="try"' if block.text.match?(/\A\*\*(?:Try it|変えてみる)/)}>#{words(block.text)}</p>)
    end

    def list_html(block)
      tag = block.ordered ? "ol" : "ul"
      "<#{tag}>#{block.items.map { |text, more| "<li>#{words(text)}#{blocks(more)}</li>" }.join("\n")}</#{tag}>"
    end

    def table_html(block)
      head, *body = block.rows
      row = ->(cells, tag) { "<tr>#{cells.map { "<#{tag}>#{words(_1)}</#{tag}>" }.join}</tr>" }
      %(<div class="wide"><table><thead>#{row[head, "th"]}</thead><tbody>#{body.map { row[_1, "td"] }.join("\n")}</tbody></table></div>)
    end

    def code_html(block, before)
      return %(<pre class="code"><code>#{h(block.code)}</code></pre>) unless block.lang == "ruby"

      old = before && block.program? ? before.lines : block.code.lines
      html = %(<pre class="code"><code>#{code_lines(block.code, new: block.code.lines - old)}</code></pre>)
      html += %(\n<a class="to-play" #{opens(block.code)}>#{ui(:open_in_playground)}</a>) if block.opens?
      html
    end

    def picture_html(block)
      caption = block.caption ? "<figcaption>#{words(block.caption)}</figcaption>" : ""
      return "<figure>#{picture(block.code, block.text, readout: false, file: true)}#{caption}</figure>" if block.code

      width, height = article.size(block.file)
      %(<figure><img src="#{root}pictures/#{article.slug}/#{h(block.file)}" alt="#{h(block.text)}" width="#{width}" height="#{height}" loading="lazy">#{caption}</figure>)
    end

    # `code`, **strong**, *em* and [links](page#anchor) as HTML.
    def words(text)
      html = +""
      while (m = text.match(Article::INLINE))
        code, strong, em, label, to = m.captures
        html << h(m.pre_match)
        html << if code then "<code>#{h(code)}</code>"
                elsif strong then "<strong>#{words(strong)}</strong>"
                elsif em then "<em>#{words(em)}</em>"
                else %(<a href="#{h(address(to))}">#{words(label)}</a>)
                end
        text = m.post_match
      end
      html << h(text)
    end

    def address(to)
      return to if to.start_with?("https://")

      page, fragment = to.split("#", 2)
      work = page.start_with?("examples/") && content.examples.any? { AsobiSite.work_page(_1["id"]) == page }
      raise BuildError, "#{article.page}: a link goes to #{to}, which is not a page" unless work || @builder.pages.include?(page)

      href(page, fragment)
    end
  end

  def self.main(argv)
    options = { out: File.join(ROOT, "_site"), data: File.join(SITE, "data") }
    OptionParser.new do |o|
      o.banner = "usage: ruby -Ilib site/build.rb [--out DIR] [--data DIR] [--file-links]"
      o.on("--out DIR", "where to write the site (default: _site)") { options[:out] = _1 }
      o.on("--data DIR", "where the YAML lives (default: site/data)") { options[:data] = _1 }
      o.on("--file-links", "keep .html in the site's own links, for opening _site/ straight from the disk") { options[:file_links] = true }
    end.parse!(argv)
    Builder.new(**options).build
    0
  rescue BuildError => e
    warn "site build failed:\n#{e.message}"
    1
  end
end

exit(AsobiSite.main(ARGV)) if $PROGRAM_NAME == __FILE__
