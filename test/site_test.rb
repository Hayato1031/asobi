# frozen_string_literal: true

require_relative "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require "yaml"
require "digest"
require "open3"
require "rbconfig"
require "uri"
require_relative "../site/build"
require "asobi/live"

# The website builder (site/build.rb), built from the small fixture data in
# test/site/fixtures (the same schema as site/data).
class SiteTest < Minitest::Test
  FIXTURES = File.expand_path("site/fixtures", __dir__)
  PAGES = %w[index guide reference examples playground integrations/sonic-pi integrations/midi learn/first-flower].freeze
  WORK_PAGES = %w[examples/flower examples/words].freeze # a page for each piece of the fixtures

  # One build of the fixtures, shared by the read-only tests.
  def self.built
    @built ||= begin
      out = Dir.mktmpdir("asobi-site-test")
      Minitest.after_run { FileUtils.remove_entry(out) if File.exist?(out) }
      AsobiSite::Builder.new(data: FIXTURES, out:, log: nil).build
      out
    end
  end

  def setup
    super
    ENV["ASOBI_LIVE"] = "0"
    # The fixtures hold a piece someone sent, whose picture the build checks
    # with node (site/community_check.cjs).
    skip "node is not installed (the fixtures' community piece is checked with it)" unless AsobiSite.node
    @out = self.class.built
  end

  def read(rel) = File.read(File.join(@out, rel), encoding: "UTF-8")
  def html_files = Dir.glob(File.join(@out, "**", "*.html"))

  # A copy of the fixtures to break on purpose; answers the build's error.
  def build_error
    Dir.mktmpdir do |dir|
      data = File.join(dir, "data")
      FileUtils.cp_r(FIXTURES, data)
      yield data
      error = assert_raises(AsobiSite::BuildError) do
        AsobiSite::Builder.new(data:, out: File.join(dir, "out"), log: nil).build
      end
      error.message
    end
  end

  def edit(path)
    File.write(path, yield(File.read(path, encoding: "UTF-8")))
  end

  # ---- pages -----------------------------------------------------------------

  def test_every_page_in_both_languages
    PAGES.each do |page|
      en = read("#{page}.html")
      ja = read("ja/#{page}.html")
      assert_includes en, '<html lang="en"', page
      assert_includes ja, '<html lang="ja"', page
    end
    assert_includes read("guide.html"), "Make a shape"
    assert_includes read("ja/guide.html"), "形を作る"
    assert_includes read("ja/reference.html"), "塗りつぶした丸。"
  end

  def test_language_switch_shows_both_languages_and_opens_the_matching_page
    PAGES.each do |page|
      [%w[en ja], %w[ja en]].each do |current, other|
        file = current == "en" ? "#{page}.html" : "ja/#{page}.html"
        folder = "../" * page.count("/") + (current == "en" ? "ja/" : "../")
        destination = page == "index" ? folder : "#{folder}#{page}"
        switch = read(file)[%r{<nav\b[^>]*class="lang"[^>]*>.*?</nav>}m]
        assert switch, "#{file}: missing language switch"
        assert_match(/<nav\b[^>]*aria-label="[^"]+"/, switch)
        assert_equal %w[JA EN], switch.scan(/>(JA|EN)</).flatten, file

        active = switch[/<span\b[^>]*aria-current="true"[^>]*>/]
        assert active, "#{file}: missing current language"
        assert_includes active, %(lang="#{current}"), file
        names = { "ja" => "日本語", "en" => "English" }
        assert_includes switch, ">#{names.fetch(current)}</span>", file
        links = switch.scan(%r{<a\b([^>]*)>(JA|EN)</a>})
        assert_equal [other.upcase], links.map(&:last), file
        attrs = links.first.first
        assert_includes attrs, %( lang="#{other}"), file
        assert_includes attrs, %(aria-label="#{names.fetch(other)}"), file
        assert_includes attrs, %(hreflang="#{other}"), file
        assert_includes attrs, %(href="#{destination}"), file
        assert_includes attrs, "data-keep-hash", file
        refute_includes attrs, "aria-current", file
      end
    end
  end

  def test_sitemap_lists_the_canonical_pages_of_both_languages
    sitemap_urls = read("sitemap.xml").scan(%r{<loc>(.*?)</loc>}).flatten
    canonical_urls = []
    (PAGES + WORK_PAGES).each do |page|
      %w[en ja].each do |lang|
        directory = lang == "en" ? "" : "ja/"
        url = "https://asobi.myura.me/#{directory}#{page unless page == "index"}"
        html = read("#{directory}#{page}.html")
        assert_includes html, %(<link rel="canonical" href="#{url}">)
        assert_includes html, %(<link rel="alternate" hreflang="#{lang}" href="#{url}">)
        canonical_urls << url
      end
    end
    assert_equal canonical_urls.sort, sitemap_urls.sort
    assert_includes read("robots.txt").lines.map(&:chomp), "Sitemap: https://asobi.myura.me/sitemap.xml"
  end

  def test_footers_show_the_version_and_license_in_each_language
    PAGES.each do |page|
      { "#{page}.html" => [/MIT license/i, /browser.*Share.*Copy link/i, %(<a href="https://myura.me/en/contact/">Contact</a>)],
        "ja/#{page}.html" => [/MIT\s*ライセンス/, /ブラウザ.*共有.*リンクをコピー/, %(<a href="https://myura.me/contact/">お問い合わせ</a>)] }.each do |file, (license, sharing_note, contact_link)|
        footer = read(file)[%r{<footer\b[^>]*>.*?</footer>}m]
        assert footer, "#{file}: missing footer"
        assert_includes footer, Asobi::VERSION, file
        assert_includes footer, contact_link, file
        sponsor_label = file.start_with?("ja/") ? "GitHub Sponsors で asobi の開発を応援する" : "Sponsor asobi on GitHub"
        assert_includes footer, %(<a href="https://github.com/sponsors/Hayato1031" aria-label="#{sponsor_label}">♡&nbsp;Sponsor</a>), file
        assert_match license, footer, file
        refute_match(/ruby\.wasm|jsdelivr/i, footer, file)
        if page == "playground"
          assert_match sharing_note, footer, file
        else
          refute_match sharing_note, footer, file
        end
      end
    end
    assert_includes read("index.html")[%r{<section\b[^>]*id="contribute"[^>]*>.*?</section>}m],
                    %(<a href="https://myura.me/en/contact/">Contact form</a>)
    assert_includes read("ja/index.html")[%r{<section\b[^>]*id="contribute"[^>]*>.*?</section>}m],
                    %(<a href="https://myura.me/contact/">お問い合わせフォーム</a>)
  end

  # The way to GitHub: on every page, a plain link that works without the
  # number of stars (site.js shows the number when /stars answers).
  def test_every_page_has_the_github_button_and_no_number_of_its_own
    PAGES.each do |page|
      { "#{page}.html" => "stars", "ja/#{page}.html" => "スター" }.each do |file, stars|
        header = read(file)[%r{<header class="top">.*?</header>}m]
        button = header[%r{<a class="github" href="https://github\.com/Hayato1031/asobi">.*?</a>}m]
        assert button, "#{file}: the GitHub button"
        assert_includes button, %(<span class="github-name">GitHub</span>), file
        assert_match(%r{<span class="stars" data-stars hidden><span aria-hidden="true">★</span> <b></b><span class="visually-hidden"> #{stars}</span></span>}, button, file)
      end
    end
  end

  # A small screen folds the pages and the language into a menu: its button
  # comes right before it, so Tab goes from the button into the menu.
  def test_every_page_has_the_menu_of_a_small_screen
    PAGES.each do |page|
      { "#{page}.html" => "Menu", "ja/#{page}.html" => "メニュー" }.each do |file, name|
        header = read(file)[%r{<header class="top">.*?</header>}m]
        assert_match(%r{<button type="button" class="menu-btn" aria-expanded="false" aria-controls="menu"><span class="visually-hidden">#{name}</span>.*?</button>\s*<div class="menu" id="menu">}, header, file)
        menu = header[%r{<div class="menu" id="menu">.*?</div>}m]
        assert_includes menu, 'class="nav"', file
        assert_includes menu, 'class="lang"', file
        refute_includes menu, 'class="github"', "#{file}: GitHub stays on the bar"
      end
    end
  end

  # The first screen stays short: what the page says elsewhere (the version and
  # RubyGems at its foot, the film right below, GitHub on the bar) is not there.
  def test_the_first_screen_says_little
    %w[index.html ja/index.html].each do |file|
      page = read(file)
      copy = page[%r{<div class="stage-copy">.*?</div>\s*<div class="stage-pic">}m]
      assert_includes copy, "gem install asobi", file
      links = copy.scan(/<a [^>]*>/).grep_v(/reference/)
      assert_equal 2, links.size, "#{file}: play and get started, no more: #{links}"
      refute_match(/v\d+\.\d+\.\d+|github\.com|rubygems\.org/, copy, file)
      assert_match(%r{<p class="stage-meta" aria-hidden="true"><span class="sm-index">1/\d+</span> · <span class="sm-file">asobi\.rb</span></p>}, page, file)
      footer = page[%r{<footer.*?</footer>}m]
      assert_includes footer, "https://rubygems.org/gems/asobi", file
      assert_includes footer, "v#{Asobi::VERSION}", file
    end
  end

  # The numbers are counted from the files, on the page and in its Markdown twin.
  def test_the_gallery_leads_to_every_sketch_on_github
    dir = File.expand_path("../examples", __dir__)
    count = ->(*path) { Dir.glob(File.join(dir, *path, "*.rb")).size }
    showcase, reactions, all = count["showcase"], count["reactions"], count["**"]
    more = showcase + reactions
    assert_equal({ showcase:, reactions:, more:, all: }, AsobiSite.sketches)
    { "" => ["#{more} more on GitHub", "See all #{all} sketches", "#{showcase} bigger pieces in", "#{reactions} in"],
      "ja/" => ["GitHub に、あと#{more}作あります", "全#{all}作を見る", "が#{showcase}作", "が#{reactions}作"] }.each do |lang, (title, button, *texts)|
      html = read("#{lang}examples.html")
      section = html[%r{<section class="more-examples" id="more-examples".*?</section>}m]
      assert_includes html, %(<p class="all-examples"><a href="#more-examples">), lang
      assert_operator html.index(section), :<, html.index('id="community"'), "before the pieces people sent"
      assert_includes section, %(<h2 id="more-examples-title">#{title}</h2>)
      assert_includes section, %(<a class="btn" href="https://github.com/Hayato1031/asobi/tree/main/examples">#{button}</a>)
      %w[showcase reactions].each { assert_includes section, %(<a href="https://github.com/Hayato1031/asobi/tree/main/examples/#{_1}">#{_1}</a>) }
      texts.each { assert_includes section, _1 }
      twin = read("#{lang}examples.md")
      [title, button, *texts].each { assert_includes twin, _1 }
    end
  end

  # The same words on the home page, in its Markdown twin and in the README.
  def test_the_invitation_to_tell_how_asobi_was_used
    { en: ["index", "README.md", "No prior permission is needed"], ja: ["ja/index", "README.ja.md", "事前の許可は不要"] }.each do |lang, (page, readme, free)|
      made = AsobiSite.made_text(lang)
      assert_includes made, free
      assert_includes made, "](#{AsobiSite::CONTACT_URLS.fetch(lang)})"
      section = read("#{page}.html")[%r{<section\b[^>]*id="made"[^>]*>.*?</section>}m]
      assert_includes section, %(<a href="#{AsobiSite::CONTACT_URLS.fetch(lang)}">)
      assert_includes section, free
      refute_includes section, "](", "the link is a link"
      assert_includes read("#{page}.md"), made
      assert_includes File.read(File.expand_path("../#{readme}", __dir__), encoding: "UTF-8"), made
    end
  end

  def test_every_internal_link_and_anchor_resolves
    checked = 0
    html_files.each do |file|
      text = File.read(file, encoding: "UTF-8")
      text.scan(/(?:href|src)="([^"]*)"/).flatten.each do |url|
        url = CGI.unescapeHTML(url)
        next if url.match?(%r{\A(?:https?:|mailto:|data:)})

        path, fragment = url.split("#", 2)
        path = path.split("?", 2).first.to_s # the site's own CSS and JS carry ?v=<version>
        target = path.empty? ? file : File.expand_path(path, File.dirname(file))
        # Clean links: "./", "ja/" and "../" are a folder's index.html, "playground" is playground.html.
        # /examples is examples.html, though there is a folder examples/ too.
        target = File.join(target, "index.html") if File.directory?(target) && !File.file?("#{target}.html")
        target += ".html" if !File.file?(target) && File.extname(target).empty? && File.file?("#{target}.html")
        assert File.file?(target), "#{file.delete_prefix(@out)} links to #{url}, which does not exist"
        if fragment && !fragment.start_with?("code=") && target.end_with?(".html")
          assert_includes File.read(target), %(id="#{fragment}"), "#{file.delete_prefix(@out)}: no anchor ##{fragment} in #{path}"
        end
        checked += 1
      end
      text.scan(/data-reel="([^"]+)"/).flatten.each do |key|
        assert File.file?(File.join(@out, "reels", "#{key}.js")), "missing reel #{key}"
      end
    end
    assert_operator checked, :>, 100
  end

  # The site's own page links: relative, no scheme, not an asset or a script.
  def own_page_hrefs(dir)
    Dir.glob(File.join(dir, "**", "*.html")).flat_map do |file|
      File.read(file, encoding: "UTF-8").scan(/\shref="([^"]*)"/).flatten.reject { _1.match?(%r{\A(?:[a-z]+:|//)}) }
    end
  end

  def test_default_build_links_to_clean_urls
    hrefs = own_page_hrefs(@out)
    assert_operator hrefs.size, :>, 100
    assert_empty hrefs.grep(/\.html(?:#|\z)/).uniq.first(5)
    assert_empty hrefs.grep(/index(?:#|\z)/).uniq.first(5)
    assert_includes read("index.html"), 'href="playground"'
    assert_includes read("index.html"), 'href="ja/"'
    assert_includes read("ja/index.html"), 'href="../"'
    assert_includes read("ja/playground.html"), 'href="../playground"'
  end

  def test_file_links_build_keeps_html_for_opening_from_the_disk
    Dir.mktmpdir("asobi-site-files") do |out|
      AsobiSite::Builder.new(data: FIXTURES, out:, log: nil, file_links: true).build
      hrefs = own_page_hrefs(out)
      assert_includes hrefs, "playground.html"
      assert_includes hrefs, "index.html"
      assert_includes hrefs, "ja/index.html"
      assert_includes hrefs, "../playground.html"
      refute_includes hrefs, "./"
      assert_includes hrefs.grep(/\Areference\.html#/).first.to_s, "reference.html#"
      # The CSS and JS are in the same folder as in the site itself.
      css = part("site.css", out).delete_prefix("#{out}/")
      assert_includes hrefs, "../#{css}"
      assert_equal read("ja/index.html")[%r{assets/\h{12}/site\.css}], css, "the same bytes, the same version"
    end
  end

  def test_only_external_resource_is_ruby_wasm_from_jsdelivr
    externals = (html_files + Dir.glob(part("*.{js,css}")) + [File.join(@out, "assets", "again.js")]).flat_map do |f|
      source = File.read(f, encoding: "UTF-8")
      # Navigation, social previews, and search metadata contain URLs but do not load resources.
      if f.end_with?(".html")
        source.scan(/<meta\s+(?:property="og:image"|name="twitter:image")\s+content="([^"]+)"/).flatten.each do |img_url|
          assert img_url.start_with?(AsobiSite::SITE_URL), "#{f}: external preview image #{img_url}"
        end
        source = source.gsub(%r{(<a\b[^>]*?\s)href="https?://[^"]*"}, '\1')
        source = source.gsub(/<link rel="(?:alternate|canonical)"[^>]*>/, "")
        source = source.gsub(/<meta\s+(?:property="og:|name="twitter:)[^>]*>/, "")
        source = source.gsub(%r{<script\s+type="application/ld\+json">.*?</script>}m, "")
        # A command to paste into a terminal is text.
        source = source.gsub(%r{<div class="cmd"><pre>.*?</pre>}m, "")
        # So is the address of a picture on the reader's own computer.
        source = source.gsub(%r{<code>http://(?:127\.0\.0\.1|localhost)[^<]*</code>}, "")
        # The playground's Share menu: the places its links open in a new tab.
        source = source.gsub(/"(?:postOnX|submitArt)":"https:[^"]*"/, "")
        # Where steps.js may count: the site itself.
        source = source.gsub(%( data-site="#{AsobiSite::SITE_URL}"), "")
      end
      source.scan(%r{https?://[^\s"'<>)\\]+})
    end.uniq
    externals.reject! { _1.start_with?("http://www.w3.org/") } # the SVG namespace, not a download
    assert externals.all? { _1.start_with?("https://cdn.jsdelivr.net/npm/@ruby/") }, externals.inspect
    %w[playground.html ja/playground.html].each do |file|
      assert_includes read(file), "@ruby/4.0-wasm-wasi@#{AsobiSite::RUBY_WASM_VERSION}", file
    end
  end

  # ---- pictures --------------------------------------------------------------

  # Ruby writes every picture at 0 seconds as inline SVG (on the reel's
  # background), so it shows at once, without JavaScript too.
  def test_a_still_example_is_inline_svg
    ref = read("reference.html")
    pic = ref[/<div class="pic"[^>]*aria-label="Picture: A still picture\."[^>]*>.*?<\/svg><\/div>/m]
    assert pic, "the circle example's picture"
    refute_includes pic, "data-reel"
    assert_includes pic, 'role="img"'
    assert_match(%r{<svg class="pic-still" viewBox="[^"]+"[^>]*><rect [^>]*fill="rgba\(255,255,255,1\)"/><circle r="12"/></svg>}, pic)
    { "reference.html" => ["Picture: A still picture.", "still"], "ja/reference.html" => ["絵：止まった絵。", "静止画"] }.each do |page, (label, word)|
      shot = read(page)[/aria-label="#{Regexp.escape(label)}".*?<p class="readout"[^>]*>.*?<\/p>/m]
      assert_includes shot, %(<span class="ro-dot still"></span>#{word} · 28×28</p>), page
    end
  end

  # A motion is a Canvas reel the player draws over its picture at 0 s, on
  # the page's clock; its readout counts the seconds in its loop.
  def test_a_moving_example_ships_a_canvas_reel_and_counts_its_seconds
    ref = read("reference.html")
    key = ref[/aria-label="Picture: It moves\."[^>]*data-reel="(r\h{8})" data-every="2">/, 1]
    assert key, "the spin example is marked as moving, with its loop"
    js = File.read(File.join(@out, "reels", "#{key}.js"))
    assert js.start_with?("asobiReel(\"#{key}\", ")
    reel = JSON.parse(js[/\A[^,]+, (.*)\);\n\z/m, 1])
    assert_equal "canvas", reel["asobi"]
    refute reel.key?("frames"), "words only: no frames"
    assert_includes JSON.generate(reel["scene"]), %("every":2)
    assert_nil reel["error"]
    assert_equal AsobiSite.code_key(%(show star.colored(:crimson).spin(every: 2)\n)), key
    # its picture at 0 s: the star as Ruby draws it, not turned yet
    assert_match(%r{data-reel="#{key}"[^>]*><svg class="pic-still"[^>]*><rect [^>]*/><g fill="crimson"><path d="M 0 -10 L }, ref)
    { "reference.html" => "every 2s", "ja/reference.html" => "2秒で1周" }.each do |page, loop|
      shot = read(page)[/data-reel="#{key}".*?<p class="readout"[^>]*>.*?<\/p>/m]
      assert_includes shot, %(<span class="ro-dot"></span>▶ <span data-t>0.0</span>s · #{loop}</p>), page
      refute_match(/data-(?:count|fps|fc)/, read(page), page)
    end
  end

  # "Edit this sketch" on the stage: on the first piece before any script runs,
  # and home.js moves it with the picture. "Play" keeps the beginner's flower.
  def test_the_stage_links_to_the_piece_on_screen_in_the_playground
    { "index.html" => "Edit this sketch", "ja/index.html" => "この作品を編集" }.each do |file, label|
      page = read(file)
      stage = JSON.parse(page[%r{<script type="application/json" id="stage-data">(.*?)</script>}m, 1])
      refute_empty stage, file
      assert_includes page, %(<a class="stage-edit" href="#{stage.first["play"]}">#{label}</a>), file
      stage.each do |piece|
        code = AsobiSite.decode_code(piece["play"][/\Aplayground#code=(.+)\z/, 1])
        shown = page[%r{<template data-subs="#{piece["id"]}">(.*?)</template>}m, 1].gsub(/<[^>]+>/, "")
        assert_equal CGI.unescapeHTML(shown).split, code.split, "#{file}: #{piece["id"]}'s link holds the code on screen"
      end
      assert_includes page, %(<a class="btn primary" href="playground">), file
    end
    js = read_part("home.js")
    assert_match(/function showMeta\(piece\) \{[^}]*edit\.href = piece\.play;/, js)
    assert_includes js, 'if (edit.matches(":active"))'
  end

  def test_home_invites_to_sponsor_once_after_the_ways_to_help
    { "index.html" => ["Enjoy playing with asobi? ", "Sponsor its development"],
      "ja/index.html" => ["asobi で遊ぶのが楽しかったら、", "開発を応援する"] }.each do |file, (text, link)|
      help = read(file)[%r{<section\b[^>]*id="contribute"[^>]*>.*?</section>}m]
      line = %(<p class="sponsor-line"><span aria-hidden="true">♡</span> #{text}<wbr><a href="https://github.com/sponsors/Hayato1031">#{link}</a></p>)
      assert help.rstrip.end_with?("#{line}\n</section>"), "#{file}: the last line of the ways to help"
    end
  end

  def test_home_hero_plays_and_has_the_install_line
    home = read("index.html")
    # The stage lists the pieces it plays; each is a real reel shipped beside the page.
    stage = JSON.parse(home[%r{<script type="application/json" id="stage-data">(.*?)</script>}m, 1])
    refute_empty stage
    stage.each do |piece|
      assert_match(/\Ar\h{8}\z/, piece["key"])
      assert File.exist?(File.join(@out, "reels", "#{piece["key"]}.js")), "reel for #{piece["id"]} is shipped"
    end
    assert_match(/<section class="stage"[^>]*>.*?<svg class="pic-still"/m, home, "the first frame is there before any script runs")
    refute stage.first.key?("frames")
    assert_includes home, "gem install asobi"
    assert_includes home, 'href="playground"'
    refute_includes home, 'class="press"' # no press list unless home.yml has one
    refute_includes home, 'id="film"' # no films unless home.yml has some
  end

  # An example that asks for SVG (renderer: :svg) keeps its SVG reel: its
  # loop is its frames at its fps, its picture at 0 s is its first frame,
  # and the player counts it from its own start.
  def test_an_svg_example_keeps_its_frames
    ref = read("reference.html")
    key = ref[/aria-label="Picture: The same, as SVG frames\."[^>]*data-reel="(r\h{8})" data-every="2">/, 1]
    assert key, "the SVG example is marked as moving, with its loop"
    reel = JSON.parse(read("reels/#{key}.js")[/\A[^,]+, (.*)\);\n\z/m, 1])
    refute reel.key?("asobi")
    assert_equal 60, reel["frames"].size
    assert_equal 30, reel["fps"]
    assert_includes ref, %(data-every="2"><svg class="pic-still" viewBox="#{reel["view"].join(" ")}")
    assert_includes ref, %(fill="white"/>#{reel["frames"][0]}</svg></div>)
    assert_includes read("ja/reference.html"), %(▶ <span data-t>0.0</span>s · 2秒で1周</p>)
  end

  # A picture that reacts (a slider; a click, with the song) or has screen
  # effects gets a player too, with no loop to count; its readout says what
  # it is. "effects", not "still": the effects move.
  def test_reacting_and_effect_pictures_get_a_player_and_say_what_they_are
    cases = { "A screen effect." => ["画面効果。", "effects", "効果", ""],
              "A slider turns it." => ["つまみで動きます。", "reacts", "反応する", " still"],
              "Click it while the song plays." => ["曲を聴きながらクリック。", "reacts", "反応する", " still"] }
    cases.each do |en, (ja, en_word, ja_word, dot)|
      { "reference.html" => ["Picture: #{en}", en_word], "ja/reference.html" => ["絵：#{ja}", ja_word] }.each do |page, (label, word)|
        shot = read(page)[/aria-label="#{Regexp.escape(label)}"[^>]*>.*?<p class="readout"[^>]*>.*?<\/p>/m]
        assert shot, "#{page}: #{label}"
        assert_match(/\A[^>]*data-reel="r\h{8}">/, shot, "#{page}: #{label} gets a player, with no loop to count")
        assert_match(%r{<span class="ro-dot#{dot}"></span>#{word} · \d+×\d+</p>\z}, shot, "#{page}: #{label}")
      end
    end
    reel = JSON.parse(read("reels/#{AsobiSite.code_key(%(show circle(12).colored(:cyan), on: :black, crt: true\n))}.js")[/\A[^,]+, (.*)\);\n\z/m, 1])
    assert_equal({ "crt" => 0.5 }, reel["screen"])
  end

  # Every page loads check.js and paint.js before player.js, which checks
  # and paints Canvas reels with them; screen.js (the screen effects) only
  # a page with such a picture, after player.js. The players show sliders
  # (no buttons) when PAGE_KNOBS says so.
  def test_pages_load_the_canvas_scripts_in_order_and_screen_js_only_where_needed
    PAGES.flat_map { ["#{_1}.html", "ja/#{_1}.html"] }.each do |rel|
      html = read(rel)
      at = ->(name) { html.index(%r{<script src="(?:\.\./)*assets/\h{12}/#{Regexp.escape(name)}" defer></script>}) }
      assert at.("check.js") && at.("paint.js") && at.("player.js") && at.("site.js"), rel
      assert at.("check.js") < at.("paint.js") && at.("paint.js") < at.("player.js") && at.("player.js") < at.("site.js"), rel
      if rel.end_with?("reference.html", "sonic-pi.html", "midi.html")
        assert at.("screen.js"), "#{rel}: the crt example, the snare's glitch and the pad's need screen.js"
        assert at.("player.js") < at.("screen.js") && at.("screen.js") < at.("site.js"), rel
      else
        refute_includes html, "screen.js", rel
      end
      assert_equal AsobiSite::PAGE_KNOBS, html[/<html\b[^>]*>/].include?(" data-knobs"), rel
    end
    assert File.exist?(part("screen.js"))
  end

  # site.js with a pretend page, player and painter: how the pages mount a player,
  # and look into a picture (sketch-engine.js, which a page loads before site.js).
  SITE_JS_MOUNT = <<~'JS'
    const fs = require("fs");
    const [file, lang, knobs, engine] = process.argv.slice(1);
    const attrs = { "data-root": lang === "ja" ? "../" : "" };
    if (knobs === "1") attrs["data-knobs"] = "";
    const mounted = [];
    globalThis.window = globalThis;
    globalThis.document = {
      documentElement: { lang, getAttribute: (n) => (n in attrs ? attrs[n] : null), hasAttribute: (n) => n in attrs },
      readyState: "complete", querySelector: () => null, querySelectorAll: () => [],
      addEventListener() {}, createElement: () => ({}), head: { appendChild() {} }
    };
    globalThis.location = { protocol: "https:", hash: "", href: "https://asobi.myura.me/" };
    if (typeof navigator === "undefined") globalThis.navigator = {};
    globalThis.addEventListener = () => {};
    globalThis.matchMedia = () => ({ matches: false });
    globalThis.AsobiPlayer = { mount: (host, options) => { mounted.push(options); return { update() {}, destroy() {} }; } };
    globalThis.AsobiPaint = { prepare: (reel, image) => ({ image, reacts: [] }) };
    [engine, file].forEach((name) => (0, eval)(fs.readFileSync(name, "utf8")));
    const S = window.AsobiSite;
    const reel = { asobi: "canvas", song: { id: "3ff79180f05b", src: "assets/beat.wav", volume: 0.5 } };
    window.asobiReel("r00000000", reel);
    let got = null;
    S.loadReel("r00000000", (r) => { got = r; });
    S.mount({}); S.mount({});
    const o = mounted[0];
    const forms = ["assets/beat.wav", "/song/3ff79180f05b", "user/0123456789ab", "data:audio/wav;base64,AAAA",
                   "assets/../beat.wav", "assets/sub/beat.wav", "https://example.com/beat.wav", "../assets/beat.wav", "assets/", null];
    console.log(JSON.stringify({
      names: Object.keys(o).sort(), controls: o.controls, keys: o.keys, language: o.language, knobs: o.knobs,
      sameSong: mounted.length === 2 && mounted[1].song === o.song, urls: forms.map((s) => o.song(s)),
      images: [o, AsobiSketch.picture(reel)].map(({ image }) => ["assets/marbles.jpg", ...forms.slice(1)].map((s) => image(s))),
      untouched: got === reel && got.song.src === "assets/beat.wav",
      clock: S.clock() >= 0, loops: [S.inLoop(2.45, 4), S.inLoop(6.4, 4), S.inLoop(75.25, 0), S.inLoop(0, 2), S.inLoop(-0.004, 4)]
    }));
  JS

  # The pages never rewrite a reel's song or its pictures (check.js refuses
  # other forms): the player gets a function for each that turns only
  # "assets/<name>" into a URL from the page's root, so the site's song and
  # its pictures come to / and /ja/ alike. No buttons, no keys; the sliders
  # with data-knobs.
  def test_pages_mount_players_with_the_song_and_the_pictures_through_the_page
    site_js = part("site.js")
    { %w[ja 1] => "../assets/", %w[en 0] => "assets/" }.each do |(lang, knobs), assets|
      out, err, status = capture3_utf8(node, "-e", SITE_JS_MOUNT, site_js, lang, knobs, part("sketch-engine.js"))
      assert status.success?, err
      got = JSON.parse(out)
      assert_equal (knobs == "1" ? %w[controls image keys knobs language song] : %w[controls image keys language song]), got["names"], lang
      assert_equal [false, false, lang], got.values_at("controls", "keys", "language")
      knobs == "1" ? assert_equal(true, got["knobs"]) : assert_nil(got["knobs"])
      assert got["sameSong"], "one function for every player"
      assert_equal ["#{assets}beat.wav"] + [nil] * 9, got["urls"], lang
      assert_equal [["#{assets}marbles.jpg"] + [nil] * 9] * 2, got["images"], "#{lang}: for a player, and to look into a picture"
      assert got["untouched"], "the reel keeps its src"
      assert got["clock"]
      assert_equal %w[2.4 2.4 75.2 0.0 0.0], got["loops"]
    end
    home_js = read_part("home.js")
    assert_includes home_js, "S.mount(host)", "the stage mounts its player the same way, on the page's clock"
    [site_js, part("home.js")].each do |file|
      js = File.read(file, encoding: "UTF-8")
      refute_match(/AsobiPlayer\.mount\(host, \{/, js, file)
      refute_match(/\breel\.frames\b|data-count|\.fps\b/, js, file)
    end
  end

  # The site's build makes Canvas reels with the library's own default and
  # leaves it as it found it.
  def test_the_build_leaves_the_default_renderer_alone
    assert_equal :canvas, Asobi::Reel.default_renderer
  end

  # ---- links between the parts --------------------------------------------------

  def test_backticked_words_link_to_the_reference
    assert_includes read("reference.html"), %(<a href="#ring"><code>ring</code></a>)
    assert_includes read("reference.html"), %(<a href="#star">) if read("reference.html").include?('id="star"')
    guide = read("guide.html")
    assert_includes guide, %(<a href="reference#circle"><code>circle</code></a>)
    assert_includes guide, "<code>nothing_linked</code>"
    refute_includes guide, "reference#nothing_linked"
    assert_includes read("reference.html"), 'id="op-plus"'
  end

  # A keyword of show (crt:, glitch: ...) is a word of its own in the
  # reference, at a readable anchor: its name without the colon. Two words
  # never share an anchor.
  def test_a_keyword_word_has_a_readable_anchor_of_its_own
    assert_equal "crt", AsobiSite.anchor("crt:")
    assert_equal "pixelated", AsobiSite.anchor("pixelated:")
    assert_equal "spin", AsobiSite.anchor("spin")
    assert_equal "op-plus", AsobiSite.anchor("+")
    assert_equal "op-crt-q", AsobiSite.anchor("crt?")
    message = build_error do |data|
      edit(File.join(data, "words.yml")) do
        _1 + %(\n- word: "spin:"\n  group: show\n  signature: "show(picture, spin: true)"\n  summary: { en: "Not a word.", ja: "ない語。" }\n)
      end
    end
    assert_includes message, %(words.yml: "spin" and "spin:" share the anchor #spin; rename one)
  end

  def test_playground_word_list_opens_reference_entries
    play = read("ja/playground.html")
    assert_includes play, %(href="reference#circle" target="_blank")
    assert_includes play, %(href="reference#op-plus")
  end

  def test_every_example_opens_in_the_playground_with_its_code
    ex = read("examples.html")
    links = ex.scan(/href="playground#code=([A-Za-z0-9_-]+)"/).flatten
    assert_equal 3, links.size # the two official pieces, then the one someone sent (community.yml)
    codes = links.map { AsobiSite.decode_code(_1) }
    assert_includes codes[1], %(show text("あそび & <b>", size: 20), on: :ivory)
    assert_includes codes.last, "show star(radius: 20)"
    assert codes.all? { _1.start_with?(%(require "asobi"\n)) }
    # and the playground can find the picture made at build time
    codes.each { assert File.file?(File.join(@out, "reels", "#{AsobiSite.code_key(_1)}.js")) }
  end

  # ---- a page for each piece of the gallery (WorkView) ---------------------------

  def test_a_piece_has_a_page_with_its_picture_its_code_and_a_change_to_try
    { "" => ["Flower", "Edit this sketch", "asobi 0.1 or newer", "More petals", "Made in a similar way", "Words &amp; &lt;symbols&gt;"],
      "ja/" => ["花", "この作品を編集", "asobi 0.1 から", "花びらを増やす", "似た作り方の作品", "文字と記号"] }.each do |lang, (name, edit, since, change, similar, other)|
      page = read("#{lang}examples/flower.html")
      assert_includes page, "<h1>#{name}</h1>"
      [edit, since, change, similar, other].each { assert_includes page, _1, lang }
      assert_includes page, %(<a href="../examples/words">)
      links = page.scan(/href="[^"]*playground#code=([A-Za-z0-9_-]+)"/).flatten.map { AsobiSite.decode_code(_1) }
      assert_equal 2, links.size, "the piece, and the piece changed"
      assert_includes links.first, "petal.repeat(8)"
      assert_includes links.last, "petal.repeat(24)"
      links.each { assert File.file?(File.join(@out, "reels", "#{AsobiSite.code_key(_1)}.js")), "drawn by the build" }
      code = page[%r{<div class="work-code">.*?</pre>}m].gsub(/<[^>]+>/, "")
      assert_equal links.first.strip, CGI.unescapeHTML(code).strip, "all of the code, as it is"
      assert_match(%r{<a href="[^"]*examples" aria-current="page">}, page, "the menu says where this is")
    end
    plain = read("examples/words.html")
    refute_includes plain, "work-try", "nothing to try, no section"
    refute_includes plain, "work-near"
  end

  def test_the_gallery_and_the_home_page_lead_to_the_pieces_own_pages
    ["", "ja/"].each do |lang|
      gallery = read("#{lang}examples.html")
      assert_match(%r{<h2[^>]*><a href="examples/flower">}, gallery)
      assert_includes gallery, 'id="flower"', "links to /examples#flower still work"
      assert_includes read("#{lang}index.html"), %(<a class="card" href="examples/flower">)
      assert_includes read("#{lang}examples.md"), "https://asobi.myura.me/#{lang}examples/flower\n"
    end
  end

  def test_a_link_to_a_piece_says_its_name_and_shows_its_own_picture
    { "" => ["Flower", "Ruby Creative Coding"], "ja/" => ["花", "Ruby クリエイティブコーディング"] }.each do |lang, (name, what)|
      page = read("#{lang}examples/flower.html")
      title = %(Example &quot;#{name}&quot; - #{what} | asobi) # what: said as on the home page
      assert_match(/<title>[^<]*#{what}[^<]*<\/title>/, read("#{lang}index.html"))
      card = "https://asobi.myura.me/cards/flower.png"
      assert_includes page, "<title>#{title}</title>"
      assert_includes page, %(<meta property="og:title" content="#{title}">)
      assert_includes page, %(<meta property="og:image" content="#{card}">)
      assert_includes page, %(<meta name="twitter:image" content="#{card}">)
      assert_includes page, %(<meta property="og:image:alt" content="#{name}">)
      graph = JSON.parse(page[%r{<script type="application/ld\+json">(.*?)</script>}m, 1]).fetch("@graph")
      about = graph.find { _1["@type"] == "WebPage" }
      assert_equal card, about.dig("primaryImageOfPage", "url")
      assert_includes about.dig("mainEntity", "text"), "petal.repeat(8)"
      steps = graph.find { _1["@type"] == "BreadcrumbList" }["itemListElement"].map { _1["item"] }
      assert_equal %w[examples examples/flower].map { "https://asobi.myura.me/#{lang}#{_1}" }, steps.last(2)
    end
    assert File.file?(File.join(@out, "cards", "flower.png"))
    # no picture drawn for it: the site's own
    assert_includes read("examples/words.html"), %(<meta property="og:image" content="https://asobi.myura.me/assets/og-image.png">)
  end

  def gallery = AsobiSite::Content.new(File.expand_path("../site/data", __dir__)).examples

  # cards.json says which code each picture was drawn from (tools/cards.rb).
  def test_every_piece_has_a_picture_for_links_drawn_from_its_code_as_it_is_now
    drawn = JSON.parse(File.read(File.join(AsobiSite::CARDS, "cards.json")))
    now = gallery.to_h { [_1["id"], Digest::SHA256.hexdigest(AsobiSite.display_code(_1["code"]))] }
    now["sonic_pi"] = Digest::SHA256.hexdigest(AsobiSite.drums[:art])
    now["midi"] = Digest::SHA256.hexdigest(AsobiSite.ribbon)
    tutorials.each { |article| now["learn-#{article.slug}"] = Digest::SHA256.hexdigest(article.top) }
    old = now.reject { |id, sha| drawn[id] == sha }.keys
    assert_empty old, "pictures to draw again: run rake site:cards"
    assert_equal now.keys.sort, Dir.glob(File.join(AsobiSite::CARDS, "*.png")).map { File.basename(_1, ".png") }.sort
    now.each_key do |id|
      head = File.binread(File.join(AsobiSite::CARDS, "#{id}.png"), 24)
      assert_equal [1200, 630], head.unpack("x16N2"), id
    end
  end

  # ---- the tutorials (site/article.rb, site/data/learn) -----------------------

  def tutorials = AsobiSite::Article.all(File.expand_path("../site/data/learn", __dir__))

  def test_a_tutorials_markdown_becomes_a_page
    page = read("learn/first-flower.html")
    text = page[%r{<article class="work-page learn">.*?</article>}m]
    assert_includes page, "<title>Tutorial: A first flower - Ruby Creative Coding | asobi</title>"
    assert_includes page, '<meta name="description" content="One petal, and then a flower that turns.">'
    assert_includes text, "<h1><span>Tutorial:</span> <span>A first flower</span></h1>"
    assert_includes text, '<p>Draw with <strong>asobi</strong>. It is a <a href="https://rubygems.org/gems/asobi">gem</a>.</p>'
    assert_includes text, %(<ul><li><em>First</em> point</li>\n<li>Second point, with <a href="../reference#circle"><code>circle</code></a>) +
                          %(<ol><li>one</li>\n<li>two</li></ol>\n<p>More about the second.</p></li>\n<li>Third point</li></ul>)
    assert_includes text, '<h2 id="step-1"><span class="n">1</span> One petal</h2>'
    assert_includes text, "<p>A line &amp; another line of the same paragraph.</p>"
    assert_includes text, '<p class="try"><strong>Try it:</strong> Change <code>40</code>.</p>'
    assert_includes text, "<h3>On your own computer</h3>"
    assert_includes text, '<a href="../guide#install">how to install</a> and <a href="../examples/flower">the flower</a>'
    assert_includes text, "<code>No &lt;song&gt; here\n</code>"
    assert_includes text, '<img src="../pictures/first-flower/dot.webp" alt="A dot" width="32" height="20" loading="lazy"><figcaption>Just a dot.</figcaption>'
    assert File.file?(File.join(@out, "pictures", "first-flower", "dot.webp"))
    assert_includes text, "<thead><tr><th>Way</th><th><code>code</code></th></tr></thead><tbody><tr><td>One</td><td><code>a</code></td></tr>"

    ja = read("ja/learn/first-flower.html")
    assert_includes ja, "<h1><span>チュートリアル：</span><span>はじめての花</span></h1>"
    assert_includes ja, '<h2 id="step-2"><span class="n">2</span> 花</h2>'
    assert_includes ja, '<p class="try"><strong>変えてみる：</strong>'
    assert_includes ja, '<img src="../../pictures/first-flower/dot.webp"'
  end

  # The pictures are the programs', live; the lines a program adds are marked;
  # and only what runs in a browser has a link to the playground.
  def test_a_tutorials_programs
    text = read("learn/first-flower.html")[%r{<article class="work-page learn">.*?</article>}m]
    petal, flower, * = codes = AsobiSite::Article.new(File.join(FIXTURES, "learn", "first-flower")).programs
    assert_equal 3, codes.size, "the one that needs a song file is not run"
    assert_equal ["petal(40, 16)"] * 3, codes.map { _1[/petal\(40, 16\)/] }
    links = text.scan(%r{<a class="to-play" href="\.\./playground#code=([^"]+)">}).flatten.map { AsobiSite.decode_code(_1) }
    assert_equal [petal, flower], links
    live = "r#{AsobiSite.code_key(flower).delete_prefix("r")}"
    assert_equal 2, text.scan(%(data-reel="#{live}")).size, "at the top, and under its program"
    assert_equal ["Picture: Tutorial: A first flower", "Picture: One petal", "Picture: Eight petals"], text.scan(/aria-label="([^"]+)"/).flatten
    assert_includes text, "<figcaption>They turn, <code>spin</code>.</figcaption>"
    codes.each { assert File.file?(File.join(@out, "reels", "#{AsobiSite.code_key(_1)}.js")) }
    stills = text.scan(/<img class="pic-still" src="\.\.\/(reels\/[^"]+\.svg)" alt="" loading="lazy">/).flatten
    assert_equal [petal, flower].map { "reels/#{AsobiSite.code_key(_1)}.svg" }, stills, "the one at the top is in the page"
    stills.each { assert_match(%r{\A<svg xmlns="http://www.w3.org/2000/svg" viewBox="[^"]+"[^>]*><rect [^>]+/><.*</svg>\z}m, read(_1)) }

    marked = text.scan(%r{<pre class="code"><code>(.*?)</code></pre>}m).flatten.map do |code|
      code.scan(%r{<span class="ln new"[^>]*>(.*?)</span>(?=<span class="ln|\z)}m).flatten.map { _1.gsub(/<[^>]+>/, "").strip }
    end
    assert_equal [[], ["flower = leaf.repeat(8).in_fan", "show flower.spin"], []], marked.first(3)
  end

  def test_the_ways_to_a_tutorial
    { "" => "A first flower", "ja/" => "はじめての花" }.each do |lang, name|
      guide = read("#{lang}guide.html")
      assert_includes guide, '<li><a href="#tutorials">'
      list = guide[%r{<section class="chapter" id="tutorials".*?</section>}m]
      assert_equal %w[learn/first-flower integrations/sonic-pi integrations/midi], list.scan(/<a href="([^"]+)"/).flatten
      assert_includes list, "<b>#{name}</b>"
      own = read("#{lang}learn/first-flower.html")[%r{<section class="work-page learn-more".*?</section>}m]
      assert_equal %w[../integrations/sonic-pi ../integrations/midi], own.scan(/<a href="([^"]+)"/).flatten, "the others, not itself"
      graph = JSON.parse(read("#{lang}learn/first-flower.html")[%r{<script type="application/ld\+json">(.*?)</script>}m, 1]).fetch("@graph")
      steps = graph.find { _1["@type"] == "BreadcrumbList" }["itemListElement"].map { _1["item"] }
      assert_equal ["", "guide", "learn/first-flower"].map { "https://asobi.myura.me/#{lang}#{_1}" }, steps
    end
    assert_includes read("llms.txt"), "[Tutorial: A first flower](https://asobi.myura.me/learn/first-flower) · [Markdown](https://asobi.myura.me/learn/first-flower.md): One petal"
  end

  def test_a_tutorials_markdown_twin_reads_alone
    md = read("ja/learn/first-flower.md")
    assert_match(%r{\A<!-- Canonical: https://asobi.myura.me/ja/learn/first-flower -->\n\n# チュートリアル：はじめての花\n\n}, md)
    assert_includes md, "(https://asobi.myura.me/ja/guide#install) and [the flower](https://asobi.myura.me/ja/examples/flower)"
    assert_includes md, "[`circle`](https://asobi.myura.me/ja/reference#circle)"
    assert_includes md, "![A dot](https://asobi.myura.me/pictures/first-flower/dot.webp)\nJust a dot."
    refute_match(/\(art\)|```ruby \w/, md)
    assert_equal 5, md.scan("```ruby\n").size
  end

  def test_mistakes_in_a_tutorial_stop_the_build
    { ->(d) { File.delete("#{d}/ja.md") } => "site/data/learn/first-flower/ja.md is missing (a tutorial is in both languages)",
      ->(d) { edit("#{d}/ja.md") { _1.sub("repeat(8)", "repeat(9)") } } => "the programs of en.md and ja.md are not the same",
      ->(d) { %w[en ja].each { |l| edit("#{d}/#{l}.md") { _1.sub("```ruby top", "```ruby") } } } => "one program should be marked top (```ruby top), 0 are",
      ->(d) { File.delete("#{d}/dot.webp") } => "no such picture: dot.webp",
      ->(d) { FileUtils.touch("#{d}/old.webp") } => "no text shows old.webp",
      ->(d) { edit("#{d}/en.md") { _1.sub("description:", "about:") } } => "should have a title and a description",
      ->(d) { edit("#{d}/en.md") { _1.sub("## The end", "#### The end") } } => "en.md: this is not Markdown the tutorials know: \"#### The end\"",
      ->(d) { edit("#{d}/en.md") { _1.sub("Bye.", "<b>Bye.</b>") } } => "this is not Markdown the tutorials know",
      ->(d) { edit("#{d}/en.md") { _1.sub("```text", "```") } } => "``` should say what the code is",
      ->(d) { edit("#{d}/en.md") { _1.sub("| One | `a` |", "| One |") } } => "a table needs",
      ->(d) { edit("#{d}/en.md") { _1.sub("guide#install", "nowhere#install") } } => "learn/first-flower: a link goes to nowhere#install, which is not a page",
      ->(d) { %w[en ja].each { |l| edit("#{d}/#{l}.md") { _1.sub("show flower.spin", "show flower.spinn") } } } => "learn/first-flower, program 2",
      ->(d) { File.write("#{d}/dot.webp", "GIF89a") } => "dot.webp should be a plain lossy WebP",
      ->(d) { File.rename(d, "#{d}_2") } => "the folder's name should be like generative-art" }.each do |change, words|
      assert_includes build_error { |data| change.(File.join(data, "learn", "first-flower")) }, words
    end
  end

  # The site's own tutorials: every link in them leads somewhere, to the part it names, too.
  def test_the_links_of_the_real_tutorials
    content = AsobiSite::Content.new(File.expand_path("../site/data", __dir__))
    anchors = { "guide" => content.guide.map { _1["id"] }, "reference" => content.words.map { AsobiSite.anchor(_1["word"]) } }
    pages = AsobiSite::PAGES.keys + content.articles.map(&:page) + content.examples.map { AsobiSite.work_page(_1["id"]) }
    assert_equal %w[generative-art live-coding music-visualizer ruby-objects-to-art svg-animation], tutorials.map(&:slug)
    tutorials.each do |article|
      AsobiSite::LANGUAGES.each_key do |lang|
        text = File.read(File.join(article.dir, "#{lang}.md"), encoding: "UTF-8")
        refute_match(%r{https://asobi\.myura\.me}, text, "a page of the site by its name, so that it stays in its language")
        text.scan(/(?<!!)\[(?:`[^`]*`|[^\]`\n])+\]\((?!https:)([^)#\s]+)(?:#([^)\s]+))?\)/) do |page, part|
          assert_includes pages, page, "#{article.slug}/#{lang}.md"
          assert_includes anchors.fetch(page), part, "#{article.slug}/#{lang}.md" if part
        end
      end
    end
  end

  # ---- the Sonic Pi page ------------------------------------------------------

  # Both programs come from examples/reactions/drums.rb, whole and with nothing else.
  def test_the_sonic_pi_page_shows_the_two_programs_of_the_example
    art, sound = AsobiSite.drums.values_at(:art, :sound)
    assert art.start_with?(%(require "asobi"\n\nkick  = on_osc("/kick")\n)), art
    refute_includes art, "#   "
    assert sound.start_with?(%(use_bpm 120\nuse_osc "127.0.0.1", 4568\n\nlive_loop :kick do\n  sample :bd_haus\n)), sound
    assert_equal 3, sound.scan(/^live_loop .*?^end$/m).size
    refute_match(/^#/, sound)
    assert_equal Asobi::Live::DEFAULT_OSC_PORT.to_s, sound[/use_osc "127\.0\.0\.1", (\d+)/, 1]
    sent = sound.scan(/^  osc "([^"]+)"/).flatten.sort
    assert_equal sent, art.scan(/on_osc\("([^"]+)"\)/).flatten.sort, "the same names on both sides"
    ["", "ja/"].each do |lang|
      page = read("#{lang}integrations/sonic-pi.html")
      { "art-code" => art, "sound-code" => sound }.each do |id, code|
        shown = page[%r{<code id="#{id}">(.*?)</code>}m, 1]
        assert_equal code, CGI.unescapeHTML(shown.gsub(/<[^>]+>/, "")), id
        assert_includes page, %(data-copy="#{id}")
        sent.each { assert_includes shown, %(<b class="ad #{_1.delete("/")}">&quot;#{_1}&quot;</b>) }
      end
      assert_equal sent, page.scan(/<button type="button" class="pad \w+" data-osc="([^"]+)">/).flatten.sort, "a pad for each"
      key = AsobiSite.code_key(art)
      assert_includes page, %(data-reel="#{key}")
      reel = JSON.parse(read("reels/#{key}.js")[/asobiReel\("\w+", (.*)\);/m, 1])
      assert_equal sent, reel.dig("values", "osc").sort, "the page's picture listens to the same names"
      md = read("#{lang}integrations/sonic-pi.md")
      [art, sound].each { assert_includes md, "```ruby\n#{_1}```" }
      assert_includes md, "](https://asobi.myura.me/#{lang}guide#controls)", "whole addresses, for reading it elsewhere"
    end
  end

  # The page's own beat plays what the Sonic Pi code plays: the same drums in the same half beats.
  def test_the_pads_beat_is_the_sonic_pi_codes_beat
    js = read_part("sonic-pi.js")
    beat = JSON.parse(js[/BEAT = (\[\[.*?\]\])/, 1])
    half = Float(js[/HALF = ([\d.]+)/, 1])
    bpm = Float(AsobiSite.drums[:sound][/use_bpm (\d+)/, 1])
    assert_in_delta 60 / bpm / 2, half, 1e-9
    played = Array.new(beat.size) { [] }
    AsobiSite.drums[:sound].scan(/^live_loop .*?^end$/m) do |loop_code|
      at = 0.0
      while at < beat.size / 2.0
        loop_code.each_line do |line|
          at += Float($1) if line =~ /sleep ([\d.]+)/
          played[(at * 2).round] << $1 if line =~ /osc "([^"]+)"/ && at < beat.size / 2.0
        end
      end
    end
    assert_equal beat.map(&:sort), played.map(&:sort)
  end

  # With a pretend page, clock and sound (test/web/sonic-pi-check.js), in milliseconds.
  def test_the_pads_and_the_beat_are_seen_when_they_are_heard
    out, err, status = capture3_utf8(node, File.expand_path("web/sonic-pi-check.js", __dir__), part("sonic-pi.js"))
    assert status.success?, err
    got = JSON.parse(out)
    assert_equal [["heard", "/kick", 100], ["seen", "/kick", 100]], got["first"], "the first press waits for the sound to start"
    %w[mouse finger key releasedElsewhere keyAfterThat fingerAfterThat].each { assert_equal 1, got[_1], "#{_1}: one press, one hit" }

    bar = [[0, "/kick"], [0, "/hat"], [250, "/hat"], [500, "/kick"], [500, "/snare"], [500, "/hat"], [750, "/hat"]]
    { "runs" => 150, "never" => 450, "none" => 50 }.each do |sound, from|
      beat = got["beat_#{sound}"]
      expected = [0, 1000].flat_map { |later| bar.map { |at, drum| [drum, from + later + at] } }
      assert_equal expected, beat["seen"].first(14), "sound #{sound}"
      assert_equal (sound == "runs" ? expected : []), beat["heard"].first(14), "sound #{sound}"
      assert_equal "Stop", beat["label"]
      assert_equal ["Play", 0], got["stopped_#{sound}"], "sound #{sound}"
    end
    assert_equal 0, got["interrupted"]["heard"]
    assert_operator got["interrupted"]["seen"], :>=, 7, "the picture goes on without the sound"
    assert_operator got["back"]["heard"], :>=, 7
    assert_equal 2, got["quick"], "on, off and on again is one beat"
    assert_equal ["Play", 0], got["hidden"]
  end

  def test_the_sonic_pi_page_says_its_name_and_shows_its_own_picture
    { "" => "Tutorial: asobi × Sonic Pi - Ruby Creative Coding | asobi",
      "ja/" => "チュートリアル：asobi × Sonic Pi 連携 - Ruby クリエイティブコーディング | asobi" }.each do |lang, title|
      page = read("#{lang}integrations/sonic-pi.html")
      assert_includes page, "<title>#{title}</title>"
      assert_includes page, %(<meta property="og:image" content="https://asobi.myura.me/cards/sonic_pi.png">)
      assert_match(%r{<a href="[^"]*guide" aria-current="page">}, page, "the menu says where this is")
      steps = JSON.parse(page[%r{<script type="application/ld\+json">(.*?)</script>}m, 1]).fetch("@graph")
                  .find { _1["@type"] == "BreadcrumbList" }["itemListElement"].map { _1["item"] }
      assert_equal ["", "guide", "integrations/sonic-pi"].map { "https://asobi.myura.me/#{lang}#{_1}" }, steps
    end
    ["", "ja/"].each do |lang|
      assert_match(%r{<a class="btn step-link" href="integrations/sonic-pi">}, read("#{lang}guide.html"))
      assert_includes read("#{lang}guide.md"), "](https://asobi.myura.me/#{lang}integrations/sonic-pi)"
      assert_includes read("#{lang}examples.html"), %(<a href="integrations/sonic-pi">Sonic Pi</a>)
      assert_includes read("#{lang}examples.html"), %(<a href="integrations/midi">MIDI</a>)
    end
    message = build_error { |data| edit(File.join(data, "guide.yml")) { _1.sub("page: integrations/sonic-pi", "page: nowhere") } }
    assert_includes message, %(link: page: "nowhere" is not a page)
    assert File.file?(File.join(@out, "cards", "sonic_pi.png"))
    assert File.file?(File.join(@out, "assets", "sonic-pi-live.png"))
    assert_includes read("llms.txt"), "https://asobi.myura.me/integrations/sonic-pi.md"
  end

  # Every text in both languages, and the terminal's words as asobi says them.
  def test_the_sonic_pi_pages_words
    error = assert_raises(AsobiSite::BuildError) { AsobiSite.both_languages({ "a" => [{ "en" => "Hi" }] }, "words") }
    assert_equal "words, a, 1: should have both en: and ja:, each a text", error.message
    ja = AsobiSite.sonic_pi_words["help"]["cases"].flat_map { _1["tries"] }.map { _1[:ja] }.join
    en = AsobiSite.sonic_pi_words["help"]["cases"].flat_map { _1["tries"] }.map { _1[:en] }.join
    said = ->(key, lang, **with) { Asobi::Say.text(key, **with) }
    before = Asobi::Messages.instance_variable_get(:@language)
    { en:, ja: }.each do |lang, words|
      Asobi.language = lang
      assert_includes words, said.(:osc_ready, lang, port: 4568, used: "/kick")[/listening for OSC at 127\.0\.0\.1:4568|OSC を 127\.0\.0\.1:4568 で待っています/]
      busy = said.(:osc_busy, lang, port: 4568, other: 4569)
      assert_includes words, busy[/couldn't listen for OSC|OSC を待てませんでした/]
      assert_includes words, said.(:osc_unused, lang, address: "/Kick", used: "/kick")[/\/Kick arrived, but this sketch doesn't use it|\/Kick が届きましたが、このスケッチは使っていません/]
    end
  ensure
    Asobi::Messages.instance_variable_set(:@language, before)
  end

  # ---- how to install (site/data/install.yml), in the guide and on the Sonic Pi and MIDI pages ----

  def install_yaml = YAML.safe_load(File.read(AsobiSite::INSTALL_WORDS, encoding: "UTF-8"))

  # Every command as it is in the YAML, under its own copy button, for each system.
  def test_the_install_steps_show_every_command_as_it_is
    { "guide" => [nil], "integrations/sonic-pi" => [nil, "sonic_pi"], "integrations/midi" => [nil] }.each do |name, kinds|
      ["", "ja/"].each do |lang|
        page = read("#{lang}#{name}.html")
        md = read("#{lang}#{name}.md")
        ids = page.scan(/ id="([^"]+)"/).flatten
        assert_equal ids.uniq, ids, "#{lang}#{name}: ids"
        assert_empty page.scan(/ data-copy="([^"]+)"/).flatten - ids, "#{lang}#{name}: a copy button without its text"
        parts = page.scan(%r{<section data-system="(\w+)".*?</section>}m).flatten.zip(page.scan(%r{<section data-system=.*?</section>}m)).to_h
        assert_equal %w[mac windows linux], parts.keys
        install_yaml["systems"].each do |system|
          steps = system["steps"].select { kinds.include?(_1["only"]) }
          part = parts.fetch(system["id"])
          commands = steps.filter_map { |step| ["install-#{system["id"]}-#{step["id"]}", step["command"].chomp] if step["command"] }
          shown = part.scan(%r{<code id="([^"]+)">(.*?)</code></pre><button type="button" class="small" data-copy="([^"]+)"}m)
          assert_equal commands, shown.map { |id, code, _| [id, CGI.unescapeHTML(code.gsub(/<[^>]+>/, ""))] }, "#{lang}#{name}"
          shown.each { |id, _, copied| assert_equal id, copied }
          assert_equal steps.size, part.scan(/<li>/).size
          text = md[/^\#{3,4} #{system["name"]}\n(.*?)(?=^\#{2,4} |\z)/m, 1]
          assert_equal commands.map(&:last), text.scan(/^```sh\n(.*?)\n```$/m).flatten, "#{lang}#{name}.md"
          assert_equal (1..steps.size).map(&:to_s), text.scan(/^(\d+)\. \*\*/).flatten
          system["trouble"].each do |trouble|
            says = trouble["says"].is_a?(Hash) ? trouble["says"][lang.empty? ? "en" : "ja"] : trouble["says"]
            here = kinds.include?(trouble["only"])
            assert_equal here, part.include?("<dt><code>#{ERB::Util.h(says)}</code></dt>"), "#{lang}#{name}: #{says}"
            assert_equal here, text.include?("- `#{says}`"), "#{lang}#{name}.md: #{says}"
          end
        end
      end
    end
    assert_includes read("llms-full.txt"), "```sh\nwinget install RubyInstallerTeam.Ruby.4.0\n```"
    guide = YAML.safe_load(File.read(File.expand_path("../site/data/guide.yml", __dir__), encoding: "UTF-8"))
    assert guide.first["steps"].first["install"], "the guide starts with how to install"
  end

  # Homebrew's Ruby puts the commands of gems in Gem.user_dir from 4.1 on, and in Gem.bindir before:
  # the line for ~/.zprofile adds both.
  def test_the_mac_steps_put_both_places_of_gem_commands_on_the_path
    command = install_yaml["systems"].first["steps"].find { _1["id"] == "ruby" }["command"]
    line = command[/^echo '(export PATH=.*)' >> ~\/\.zprofile$/, 1]
    env = { "PATH" => [RbConfig::CONFIG["bindir"], ENV.fetch("PATH")].join(":") }
    out, err, status = capture3_utf8(env, "sh", "-c", %(#{line}\nprintf %s "$PATH"))
    assert status.success?, err
    assert_equal [File.join(Gem.user_dir, "bin"), Gem.bindir], out.split(":").first(2)
  end

  # Without JavaScript, too: radios, and a rule in the CSS for each system. The text has no links to
  # words of the reference (`ruby`, `sudo` ...).
  def test_the_install_steps_switch_with_radios
    page = read("guide.html")
    css = read_part("site.css")
    assert_equal %w[mac windows linux], page.scan(/<input type="radio" name="install-on" id="install-(\w+)"/).flatten
    assert_equal ["mac"], page.scan(/<input [^>]*id="install-(\w+)" checked>/).flatten
    AsobiSite::INSTALL_SYSTEMS.each do |system|
      assert_includes page, %(<label for="install-#{system}">)
      assert_includes css, %(.install:has(#install-#{system}:checked) > section:not([data-system="#{system}"]))
    end
    refute_match(/href="reference/, page[%r{<div class="install">.*?</section>\s*</div>}m])
  end

  # site.js starts with the visitor's own system; a phone, and a choice the browser kept, stay.
  INSTALL_ON = <<~'JS'
    const [file, ...cases] = process.argv.slice(1);
    const js = require("fs").readFileSync(file, "utf8");
    globalThis.window = globalThis;
    globalThis.location = { protocol: "https:", hash: "", href: "https://asobi.myura.me/guide" };
    globalThis.addEventListener = () => {};
    console.log(JSON.stringify(cases.map((c) => {
      const [platform, data, userAgent, chosen] = JSON.parse(c);
      const radios = {};
      for (const id of ["install-mac", "install-windows", "install-linux"]) radios[id] = { checked: false, defaultChecked: id === "install-mac" };
      radios[chosen].checked = true;
      Object.defineProperty(globalThis, "navigator", { value: { platform, userAgent, userAgentData: data ? { platform: data } : undefined }, configurable: true });
      globalThis.document = {
        documentElement: { lang: "en", getAttribute: () => null, hasAttribute: () => false }, readyState: "complete",
        querySelector: (s) => (s === ".install-on :checked" ? radios[chosen] : null), querySelectorAll: () => [],
        getElementById: (id) => ({ set checked(on) { for (const r in radios) radios[r].checked = on && r === id; } }), addEventListener() {}
      };
      (0, eval)(js);
      return Object.keys(radios).filter((id) => radios[id].checked).join();
    })));
  JS

  def test_the_install_steps_start_with_the_visitors_system
    cases = { ["Win32", "Windows", "", "install-mac"] => "install-windows", ["Win32", nil, "Firefox", "install-mac"] => "install-windows",
              ["Linux x86_64", nil, "X11; Linux", "install-mac"] => "install-linux", ["Linux armv81", nil, "Linux; Android 15", "install-mac"] => "install-mac",
              ["iPhone", nil, "iPhone", "install-mac"] => "install-mac", ["MacIntel", "macOS", "Macintosh", "install-mac"] => "install-mac",
              ["Win32", "Windows", "", "install-linux"] => "install-linux" }
    out, err, status = capture3_utf8(node, "-e", INSTALL_ON, part("site.js"), *cases.keys.map(&:to_json))
    assert status.success?, err
    assert_equal cases.values, JSON.parse(out)
  end

  # A mistake in the file stops the build, and says where it is.
  def test_the_install_words_say_what_is_wrong
    mistakes = {
      ->(w) { w["systems"][0]["steps"][1]["title"].delete("ja") } => "systems, 1, steps, 2, title: should have both en: and ja:, each a text",
      ->(w) { w["systems"][1]["steps"][2]["text"] = "Hi" } => %(windows, step 3, text: should be a text in both languages, got "Hi"),
      ->(w) { w["systems"][2]["steps"][0]["comand"] = "ls" } => %(linux, step 1: unknown key "comand"),
      ->(w) { w["systems"][0]["trouble"][0].delete("fix") } => %(mac, trouble 1: missing required key "fix"),
      ->(w) { w["systems"][0]["steps"][5]["only"] = "guide" } => %(mac, step 6, only: should be sonic_pi, got "guide"),
      ->(w) { w["systems"].pop } => "systems: should be mac, windows, linux, got mac, windows"
    }
    mistakes.each do |break_it, message|
      words = install_yaml.tap(&break_it)
      error = assert_raises(AsobiSite::BuildError) { AsobiSite.check_install(AsobiSite.both_languages(words, "site/data/install.yml")) }
      assert_equal "site/data/install.yml, #{message}", error.message
    end
    message = build_error { |data| edit(File.join(data, "guide.yml")) { _1.sub("install: true", "install: mac") } }
    assert_includes message, %(guide.yml, entry 4 (install), step 1: install should be true, got "mac")
  end

  # The page runs the sketch with ruby, which is on the PATH wherever its gems' commands are.
  def test_the_sonic_pi_page_runs_the_sketch_with_ruby
    ["", "ja/"].each do |lang|
      page = read("#{lang}integrations/sonic-pi.html")
      shown = page[%r{<code id="connect-run">(.*?)</code>}m, 1].gsub(/<[^>]+>/, "")
      assert_equal "cd ~/Desktop\nruby drums.rb", shown
      assert_includes page, %(data-copy="connect-run")
      assert_match(/<h2 id="ready-title">[^<]+<\/h2>\s*<p>[^<]*<a href="[^"]*integrations\/sonic-pi#connect">/, page, "a way past the steps")
      assert_includes read("#{lang}integrations/sonic-pi.md"), "```sh\n#{shown}\n```"
      refute_includes page, "asobi drums.rb"
    end
  end

  # The parts with steps to follow, in the order of the page: each step has its words in the page and
  # in the Markdown, its program under the name of its file, and says how it looks when it went well.
  PARTS = { "integrations/sonic-pi" => { "connect" => %w[save run play change], "tempo" => %w[stop save run play change],
                                         "back" => %w[stop save run play silent], "perform" => %w[full write change apply hide end] },
            "integrations/midi" => { "knobs" => %w[plug save run allow number write], "clock" => %w[mac windows send play] } }.freeze

  def test_the_steps_say_what_to_do_and_what_comes_of_it
    plain = ->(html) { CGI.unescapeHTML(html.gsub(/<[^>]+>/, "")) }
    unlinked = ->(text) { text.gsub(/\[([^\]]+)\]\([^)]+\)/, '\\1').delete("`") }
    PARTS.each do |name, parts|
      all = name.end_with?("midi") ? AsobiSite.midi_words : AsobiSite.sonic_pi_words
      assert_equal parts, parts.keys.to_h { |id| [id, all[id]["steps"].map { _1["id"] }] }
      { "" => :en, "ja/" => :ja }.each do |dir, lang|
        page, md = read("#{dir}#{name}.html"), read("#{dir}#{name}.md")
        assert_equal ["ready", *parts.keys, "own", "help"], page.scan(/<section class="sp-part" id="(\w+)"/).flatten
        parts.each_key do |id|
          part = page[%r{<section class="sp-part" id="#{id}".*?</section>}m]
          assert_includes md, "\n## #{all[id]["title"][lang]}\n"
          assert_equal all[id]["steps"].size, part.scan("<li>").size
          all[id]["steps"].each do |step|
            step.values_at("title", "text", "after", "done", "note").compact.each do |words|
              assert_includes plain.(part), unlinked.(words[lang])
              assert_includes unlinked.(md), unlinked.(words[lang])
            end
            (step["trouble"] || []).each do |trouble|
              says = trouble["says"].is_a?(Hash) ? trouble["says"][lang] : trouble["says"]
              assert_includes part, "<dt><code>#{ERB::Util.h(says)}</code></dt>"
              assert_includes md, "- `#{says}`"
            end
            assert_includes md, "```sh\n#{step["command"].chomp}\n```" if step["command"]
            next unless step["code"]

            code = AsobiSite.program(step["code"])
            assert_equal code, plain.(part[%r{<code id="#{step["code"]}-code">(.*?)</code>}m, 1])
            assert_includes part, "<b>#{AsobiSite::PROGRAMS[step["code"]]}</b>"
            assert_includes md, "```ruby\n#{code}```"
          end
        end
      end
      # A file is saved under the name it is run by.
      parts.each_key do |id|
        saved, run = %w[save run].map { |step| all[id]["steps"].find { _1["id"] == step } }
        assert_equal AsobiSite::PROGRAMS[saved["code"]], run["command"][/^ruby (.+)$/, 1] if run
      end
    end
  end

  def test_a_step_with_a_mistake_stops_the_build
    steps = AsobiSite.sonic_pi_words["connect"]["steps"]
    names = "art, sound, tempo_art, tempo_sound, back_art, back_sound, ribbon"
    { ["code", "drums"] => %(step 2, code: should be one of #{names}, got "drums"), ["doen", "x"] => %(step 2: unknown key "doen") }.each do |(key, value), message|
      broken = steps.map(&:dup).tap { _1[1][key] = value }
      assert_equal "here, #{message}", assert_raises(AsobiSite::BuildError) { AsobiSite.check_steps(broken, "here") }.message
    end
  end

  # What the two pages say that asobi says, it says.
  def test_the_pages_quote_asobi_as_it_speaks
    player = File.read(File.expand_path("../lib/asobi/web/player.js", __dir__), encoding: "UTF-8")
    notes = player.scan(/^ *midi: (\[".*"\])/).flatten.map { JSON.parse(_1) }
    quoted = { "integrations/midi" => { en: notes[0], ja: ["クリックで MIDI につなぎます", "MIDI は https の Chrome・Edge・Firefox で", "MIDI が止められています", "MIDI の機材がありません"] } }
    notes[1].zip(quoted["integrations/midi"][:ja]) { |whole, start| assert whole.start_with?(start), whole }
    before = Asobi::Messages.instance_variable_get(:@language)
    quoted["integrations/sonic-pi"] = %i[en ja].to_h do |lang|
      Asobi.language = lang
      first = %i[code_no_key code_changed].map { Asobi::Say.text(_1)[/\A.*?[.。]/] }
      old = Asobi::Messages.text(:value_time, word: "bpm", got: "x", name: "tempo", follow: "y")
      [lang, first << old[/\AHow long a motion takes is settled when Ruby makes the picture|\A動きの1回の長さは、絵を作るとき（Ruby の側）に決まるので/]]
    end
    quoted.each { |name, said| { "" => :en, "ja/" => :ja }.each { |dir, lang| said[lang].each { |words| assert_includes read("#{dir}#{name}.md"), words } } }
  ensure
    Asobi::Messages.instance_variable_set(:@language, before)
  end

  # ---- the MIDI page ----------------------------------------------------------

  # Its sketch is examples/reactions/ribbon.rb, but for the comment at its top.
  def test_the_midi_page_shows_the_ribbon
    whole = File.read(File.expand_path("../examples/reactions/ribbon.rb", __dir__), encoding: "UTF-8")
    ribbon = AsobiSite.ribbon
    assert ribbon.start_with?(%(require "asobi"\n\nbend   = by(:midi, cc: 21)\n)), ribbon
    assert whole.end_with?(ribbon.delete_prefix(%(require "asobi"\n\n)))
    { "" => "Tutorial: asobi × MIDI controllers and DAWs - Ruby Creative Coding | asobi",
      "ja/" => "チュートリアル：asobi × MIDI コントローラ・DAW - Ruby クリエイティブコーディング | asobi" }.each do |lang, title|
      page = read("#{lang}integrations/midi.html")
      key = AsobiSite.code_key(ribbon)
      assert_includes page, "<title>#{title}</title>"
      assert_includes page, %(data-reel="#{key}")
      assert_includes page, %(<meta property="og:image" content="https://asobi.myura.me/cards/midi.png">)
      assert_match(%r{<a href="[^"]*guide" aria-current="page">}, page, "the menu says where this is")
      steps = JSON.parse(page[%r{<script type="application/ld\+json">(.*?)</script>}m, 1]).fetch("@graph")
                  .find { _1["@type"] == "BreadcrumbList" }["itemListElement"].map { _1["item"] }
      assert_equal ["", "guide", "integrations/midi"].map { "https://asobi.myura.me/#{lang}#{_1}" }, steps
      reel = JSON.parse(read("reels/#{key}.js")[/asobiReel\("\w+", (.*)\);/m, 1])
      assert_equal %w[cc:21 cc:22 cc:23 note:36], reel.dig("values", "midi")
      assert_equal({ "bpm" => 120, "midi" => "clock" }, reel["tempo"])
      AsobiSite.midi_words["own"]["rows"].each { assert_includes read("#{lang}integrations/midi.md"), "| `#{_1["art"]}` |" }
    end
    %w[cards/midi.png assets/midi-live.png].each { assert File.file?(File.join(@out, _1)), _1 }
    assert_includes read("llms.txt"), "https://asobi.myura.me/integrations/midi.md"
  end

  def test_every_piece_of_the_gallery_says_what_its_page_needs
    pieces = gallery
    pieces.each do |piece|
      assert piece["since"], "#{piece["id"]}: since"
      assert piece["text"], "#{piece["id"]}: text"
      assert_equal 3, piece["near"].uniq.size, "#{piece["id"]}: near"
      assert piece["try"], "#{piece["id"]}: try"
    end
    named = pieces.flat_map { _1["near"] }
    assert_empty pieces.map { _1["id"] } - named, "every piece is near another one, so there is a way to it"
    %i[en ja].each do |lang|
      titles = pieces.map { _1["title"][lang] }
      assert_equal titles.uniq, titles, "two pages with one title"
    end
  end

  def test_a_wrong_change_neighbour_or_version_fails_the_build
    message = build_error do |data|
      edit(File.join(data, "examples.yml")) do
        _1.sub("from: repeat(8)", "from: repeat(9)").sub("near: [words]", "near: [flower, wrods]").sub('since: "0.1"', "since: 0.1")
      end
    end
    assert_includes message, "repeat(9)"
    assert_includes message, "is in the code 0 times; it should be there once"
    assert_includes message, "flower: near should name other pieces, got flower, wrods"
    assert_includes message, %(since should be a version like "0.3" (with the quotes))

    message = build_error { |data| edit(File.join(data, "examples.yml")) { _1.sub("to: repeat(24)", "to: repeet(24)") } }
    assert_includes message, "examples.yml, flower, try"
    assert_includes message, "repeet"
  end

  # ---- "Made with asobi": pieces people sent (community.yml) --------------------

  def community_section(html) = html[%r{<section class="band community" id="community".*?</section>}m]

  # A copy of the fixtures whose community.yml is +yaml+ (nil: no such
  # file), built into a scratch folder; yields the output folder.
  def build_community(yaml)
    Dir.mktmpdir do |dir|
      data = File.join(dir, "data")
      FileUtils.cp_r(FIXTURES, data)
      path = File.join(data, "community.yml")
      yaml ? File.write(path, yaml) : File.delete(path)
      out = File.join(dir, "out")
      AsobiSite::Builder.new(data:, out:, log: nil).build
      yield out
    end
  end

  def test_made_with_asobi_follows_the_gallery_in_both_languages
    { "" => ["Made with asobi", "Submit your art", "by ", "02 pieces", "(2 sketches)"],
      "ja/" => ["みんなの作品", "作品を送る", "作：", "全2作品", "（全2作品）"] }.each do |dir, (title, submit, by, count, in_title)|
      html = read("#{dir}examples.html")
      section = community_section(html)
      assert section, "#{dir}examples.html: the section"
      assert_operator html.index(%(<div class="gallery">)), :<, html.index(section), "under the official pieces"
      assert_includes html, %(<div class="wave-rule" aria-hidden="true"></div>\n<section class="band community")
      assert_includes section, %(<h2 id="community-title">#{title}</h2>)
      assert_includes section, %(<a class="btn" href="#{AsobiSite::SUBMIT_ART_URL}" target="_blank" rel="noopener">#{submit}</a>)
      # the same card as an official piece, its title one level down
      assert_includes section, %(<article class="piece" id="tiny_star" aria-labelledby="tiny_star-title">)
      assert_includes section, %(<h3 id="tiny_star-title">)
      assert_includes section, %(aria-controls="tiny_star-code" data-toggle-code)
      assert_includes section, %(class="to-play" href="playground#code=)
      # who made it, where an official piece has its number and file; their link is marked as theirs
      assert_includes section, %(<span class="label">#{by}<a href="https://example.com/test-person" target="_blank" ) +
                               %(rel="ugc nofollow noopener">Test Person &amp; &lt;Co&gt;<span aria-hidden="true"> ↗</span></a></span>)
      refute_includes section, "tiny_star.rb"
      # the count, the title and the description stay the official pieces'
      assert_includes html, %(<p class="label">#{count}</p>)
      assert_includes html[%r{<title>[^<]*</title>}], in_title
      # and the structured data never says the site's author made it
      ld = html[%r{<script type="application/ld\+json">(.*?)</script>}m, 1]
      %w[Test\ Person tiny_star example.com].each { refute_includes ld, _1 }

      md = read("#{dir}examples.md")
      assert_includes md, "## #{title}\n"
      assert_includes md, "#{submit}: #{AsobiSite::SUBMIT_ART_URL}"
      # someone else's text, with Markdown's marks escaped
      assert_includes md, "#{by}[Test Person \\& \\<Co\\>](https://example.com/test-person)"
    end
    llms_full = read("llms-full.txt")
    assert_includes llms_full, "## Made with asobi"
    assert_includes llms_full, "### A small star\nby [Test Person \\& \\<Co\\>](https://example.com/test-person)"
    assert_includes read("llms.txt"), "Examples (2 pieces)"
  end

  def test_a_community_piece_without_a_link_shows_the_plain_name
    fixture = File.read(File.join(FIXTURES, "community.yml"), encoding: "UTF-8")
    build_community(fixture.sub(/^  author_url:.*\n/, "")) do |out|
      section = community_section(File.read(File.join(out, "examples.html"), encoding: "UTF-8"))
      assert_includes section, %(<span class="label">by Test Person &amp; &lt;Co&gt;</span>)
      refute_includes section, "<a href=\"https://example.com"
      assert_includes File.read(File.join(out, "examples.md"), encoding: "UTF-8"), "\nby Test Person \\& \\<Co\\>\n"
    end
  end

  def test_with_no_community_pieces_the_section_only_invites
    [nil, "# none yet\n[]\n"].each do |yaml|
      build_community(yaml) do |out|
        %w[examples ja/examples].each do |page|
          section = community_section(File.read(File.join(out, "#{page}.html"), encoding: "UTF-8"))
          assert_includes section, %(href="#{AsobiSite::SUBMIT_ART_URL}"), "#{page}: the invitation"
          refute_includes section, "<article", "#{page}: no pieces"
          refute_includes section, %(class="gallery"), "#{page}: no empty frame"
          md = File.read(File.join(out, "#{page}.md"), encoding: "UTF-8")
          refute_includes md[/^## (?:Made with asobi|みんなの作品)\n.*/m], "###", "#{page}.md: no pieces"
        end
      end
    end
  end

  # Tripwire is a reading aid (the build never runs a piece at all, see
  # test/community_test.rb): it still names the plain dangers.
  def test_the_tripwire_names_plain_dangers_in_community_code
    Dir.mktmpdir do |scratch|
      marker = File.join(scratch, "ran")
      message = build_error do |data|
        edit(File.join(data, "community.yml")) do
          _1.sub("    show star", "    File.write(#{marker.dump}, \"x\")\n    system(\"true\")\n    show star")
        end
      end
      assert_includes message, "community.yml, entry 1 (tiny_star), line 2: community code may not use File " \
                               "(it reaches files, programs, the network or the machine)"
      assert_includes message, "community.yml, entry 1 (tiny_star), line 3: community code may not use system " \
                               "(it runs a program or opens a file)"
      refute File.exist?(marker), "nothing of the piece ran"
    end
  end

  def test_the_tripwire_reads_tokens_so_strings_and_comments_are_only_text
    code = <<~'RUBY'
      # system, File.write, eval, `ls` and $stdout
      words = ["system", 'open', %w[exec File], :"send"]
      note = <<~TEXT
        require "socket"; Kernel.exit
      TEXT
      =begin
      ENV["HOME"]
      =end
      show text("save the #{words.size} words: #{note.size}").colored(:gold), on: :black
    RUBY
    assert_empty AsobiSite::Tripwire.check(code)
  end

  def test_the_tripwire_names_each_way_out_once_at_its_first_line
    code = <<~'RUBY'
      x = `ls` + %x(pwd)
      $stdout.puts ENV["HOME"], "#{exit}"
      Object.include(Comparable)
      class ::String; end
      module Asobi::Art::Mine; end
      circle.save("circle.svg")
      send(:eval, "1")
      system "ls"
      system "pwd"
      ::AsobiSite::UI
      [circle, "x.svg"].inject(:save)
      show circle
    RUBY
    found = AsobiSite::Tripwire.check(code).map { |word, line, _| [word, line] }
    assert_equal [["`", 1], ["%x", 1], ["$stdout", 2], ["ENV", 2], ["exit", 2], [".include", 3], ["class ::String", 4],
                  ["module Asobi::Art::Mine", 5], ["save", 6], ["send", 7], [":eval", 7], ["system", 8], ["AsobiSite", 10],
                  [":save", 11]], found
    # a class of the sketch's own may include, and may say "class"; a local
    # variable may be called system; a symbol may have a name Ruby keeps
    # private (a slider called :open)
    assert_empty AsobiSite::Tripwire.check(<<~RUBY)
      class Planet < Struct.new(:size)
        include Asobi::Art
        def to_art = circle(size).colored(self.class.name.size.even? ? :gold : :teal)
      end
      open = by(:slider, :open)
      system = [Planet.new(9), Planet.new(4)].reduce { |system, planet| system + planet }
      show system.spin(every: 4).by(open), on: "black".then { _1 }
    RUBY
    # code Ruby cannot read is refused too: there is nothing to check
    unreadable = AsobiSite::Tripwire.check("show circle(\n  1 +\n")
    assert_equal ["(the code)"], unreadable.map(&:first)
    assert_includes unreadable.first.last, "Ruby could not read it to check it"
  end

  def test_the_tripwire_refuses_no_asobi_word_but_save
    words = YAML.safe_load_file(File.expand_path("../site/data/words.yml", __dir__)).map { _1["word"] }
    assert_equal ["save"], words & AsobiSite::Tripwire::WHY.keys
    # and every official piece would pass it as it is
    YAML.safe_load_file(File.expand_path("../site/data/examples.yml", __dir__)).each do |ex|
      assert_empty AsobiSite::Tripwire.check(ex["code"]), "examples.yml #{ex["id"]}"
    end
  end

  def test_a_community_piece_needs_an_author_a_https_link_and_an_id_of_its_own
    message = build_error do |data|
      edit(File.join(data, "community.yml")) do
        _1.sub("https://example.com/test-person", "http://example.com/test-person") + <<~YAML
          - id: flower
            title: { en: "Another flower" }
            author: "Someone"
            code: |
              show circle
          - id: no_author
            title: { ja: "名なし" }
            code: |
              show circle
        YAML
      end
    end
    assert_includes message, "community.yml, entry 1 (tiny_star), author_url: should be an https:// address (with a host, " \
                             "without a user name or password, printable ASCII only, at most 200 characters), " \
                             "got \"http://example.com/test-person\""
    assert_includes message, %(community.yml: id "flower" is also an id in data/examples.yml; both are anchors on the examples page)
    assert_includes message, %(community.yml, entry 3 (no_author): missing required key "author")
  end

  # A piece's code is never run by the build: when it changes, its picture
  # (community/<id>.json) is stale, and the build says how to make it again.
  def test_a_community_piece_whose_code_changed_stops_the_build_until_its_picture_is_made_again
    message = build_error do |data|
      edit(File.join(data, "community.yml")) { _1.sub("colored(:gold)", "colord(:gold)") }
    end
    assert_includes message, "community/tiny_star.json: was made for other code"
    assert_includes message, "run `rake community:make` again"
    refute_includes message, "do not run"
  end

  CODES = [
    "show circle\n",
    "# 日本語のコメント & \"quotes\" <tags> + * / ? = 🌸\nshow text(\"あそび\")\n",
    "x = [1, 2, 3].map { |n| n * 2 } # ~!@\#$%^&*()_+-={}[]|\\:;'<>,.?/\n",
    ""
  ].freeze

  def test_playground_code_round_trips_through_the_url
    CODES.each do |code|
      encoded = AsobiSite.encode_code(code)
      assert_match(/\A[A-Za-z0-9_-]*\z/, encoded)
      assert_equal code, AsobiSite.decode_code(encoded)
    end
  end

  def test_the_javascript_decoder_and_key_agree_with_ruby
    node = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    skip "node is not installed" unless node

    script = <<~JS
      const api = require(process.argv[1]);
      const cases = JSON.parse(require("fs").readFileSync(0, "utf8"));
      console.log(JSON.stringify(cases.map(c => ({
        decoded: api.decode(c.encoded), encoded: api.encode(c.code), key: api.key(c.code),
        hash: api.fromHash("#code=" + c.encoded)
      }))));
    JS
    cases = CODES.map { { "code" => _1, "encoded" => AsobiSite.encode_code(_1) } }
    out, err, status = capture3_utf8(node, "-e", script, part("code-url.js"), stdin_data: JSON.generate(cases))
    assert status.success?, err
    JSON.parse(out.force_encoding(Encoding::UTF_8)).zip(CODES).each do |js, code|
      assert_equal code, js["decoded"]
      assert_equal code, js["hash"]
      assert_equal AsobiSite.encode_code(code), js["encoded"]
      assert_equal AsobiSite.code_key(code), js["key"]
    end
  end

  # ---- the browser bundle ------------------------------------------------------

  def test_browser_bundle_is_one_file_without_sockets_threads_or_requires
    ruby = read_part("asobi.rb")
    refute_match(/require\s+["']socket["']/, ruby)
    refute_includes ruby, "TCPServer"
    refute_includes ruby, "Thread.new"
    refute_match(/^\s*require_relative\s/, ruby)
    refute_includes ruby, "__dir__"
    refute_includes ruby, "lib/asobi/live.rb"
    assert_includes ruby, "module Web"
    assert_includes ruby, 'ENV["ASOBI_LIVE"] = "0"'
    js = read_part("asobi-ruby.js")
    assert_equal ruby, JSON.parse(js[/self\.ASOBI_RUBY = (.*);\n\z/m, 1].gsub("<\\/", "</"))
  end

  # The bundle stands on its own: plain Ruby (no -I lib) can load it, a
  # sketch's require "asobi" is a no-op, and Asobi::Web.run answers a Reel.
  def test_browser_bundle_runs_in_a_plain_ruby
    script = <<~RUBY
      eval(File.read(ARGV[0], encoding: "UTF-8"), TOPLEVEL_BINDING, "asobi.rb", 1)
      good = JSON.parse(Asobi::Web.run(%(require "asobi"\\nshow circle(radius: 3).spin\\n), "en"))
      bad = JSON.parse(Asobi::Web.run("show circel\\n", "ja"))
      random = JSON.parse(Asobi::Web.run("show circle(Random.new(24).rand * 20)\\n", "en")) # Ruby's own Random
      # (the library is one file here: what a word is told about how it is written needs to know that file from the sketch)
      many = ["circle(1, 2)", "circle.in_ring(4, 5)", "circle.spin(speed: 2)", "circle, bg: :red"].map { JSON.parse(Asobi::Web.run("show \#{_1}\\n", "en"))["error"] }
      puts JSON.generate([good["asobi"], good["error"], bad["error"], defined?(Asobi::Live).inspect, random["error"], many])
    RUBY
    out, err, status = capture3_utf8({ "ASOBI_LIVE" => nil }, RbConfig.ruby, "-e", script, part("asobi.rb"))
    assert status.success?, err
    kind, error, bad, live, random, many = JSON.parse(out.force_encoding(Encoding::UTF_8))
    assert_equal "canvas", kind
    assert_nil error
    assert_match(/\Aplay\.rb:1 /, bad)
    assert_includes bad, "circle のことですか？"
    assert_equal "nil", live
    assert_nil random
    ["circle takes one number", "in_ring takes one number", "spin has no speed:", "show has no bg:"].zip(many) { |says, said| assert_includes said, says }
  end

  # ruby.wasm's Ruby 4.0 starts without what Ruby loads by itself before a
  # program: a word with a typo gets its suggestion all the same, and nothing
  # is loaded for it before the first mistake.
  def test_browser_bundle_suggests_words_in_a_ruby_that_starts_bare
    script = <<~RUBY
      eval(File.read(ARGV[0], encoding: "UTF-8"), TOPLEVEL_BINDING, "asobi.rb", 1)
      said = ->(code, lang = "en") { JSON.parse(Asobi::Web.run(code, lang))["error"] }
      fine = said.("show circle(3)\\n")
      loaded = $LOADED_FEATURES.grep(/did_you_mean/)
      puts JSON.generate([fine, loaded, said.("show circel\\n"), said.("show circle(3).colord(:red)\\n", "ja"), said.("show circle(3).colored(:crimsn)\\n")])
    RUBY
    out, err, status = capture3_utf8({ "ASOBI_LIVE" => nil, "RUBYOPT" => nil }, RbConfig.ruby, "--disable=gems,did_you_mean",
                                     "-e", script, part("asobi.rb"))
    assert status.success?, err
    fine, loaded, word, method, colour = JSON.parse(out)
    assert_nil fine
    assert_empty loaded
    assert_includes word, "did you mean circle?"
    assert_includes method, "colored のことですか？"
    assert_includes colour, "did you mean :crimson?"
  end

  # The playground has nowhere to put a file, and none of the files a page
  # is made of: a sketch that saves shows its picture all the same, writes
  # nothing, and still hears about a mistake in what it gave to save.
  def test_browser_bundle_goes_on_when_a_sketch_saves
    fine = ['square(20).spin.save("a.html")', 'square(20).spin.save("a.html", crt: true, title: "A", on: :black, paper: [80, 80])',
            'play "beat.wav"; square(20).spin.save("a.html")', 'square(20).save("a.html")', 'square(20).save("a.svg")',
            'square(20).save("folder/a.svg")', 'raise "not its path" unless square(20).spin.save("a.html") == "a.html"']
    wrong = { 'square(20).spin.save("a.svg")' => "to save the animation", 'square(20).save("a.png")' => "save can write",
              'square(20).spin.save("a.html", on: :blakc)' => ":black", 'square(20).spin.save("a.html", crtt: true)' => "crtt",
              'square(20).spin.save("a.html", paper: 3)' => "[width, height]", 'square(20).save("a.svg", crt: true)' => "never go into SVG" }
    script = <<~RUBY
      eval(File.read(ARGV[0], encoding: "UTF-8"), TOPLEVEL_BINDING, "asobi.rb", 1)
      answers = JSON.parse(ARGV[1]).map { |line| JSON.parse(Asobi::Web.run(line + "\nshow circle\n", "en")).slice("asobi", "error") }
      puts JSON.generate([answers, Dir.children(".")])
    RUBY
    Dir.mktmpdir do |dir|
      out, err, status = capture3_utf8({ "ASOBI_LIVE" => nil }, RbConfig.ruby, "-e", script, part("asobi.rb"),
                                       JSON.generate(fine + wrong.keys), chdir: dir)
      assert status.success?, err
      answers, files = JSON.parse(out)
      fine.zip(answers) { |line, answer| assert_equal({ "asobi" => "canvas", "error" => nil }, answer, line) }
      wrong.zip(answers.drop(fine.size)) { |(line, message), answer| assert_match(/\Aplay\.rb:1 .*#{Regexp.escape(message)}/, answer["error"], line) }
      assert_empty files
    end
  end

  # So the reference sends people to the playground's buttons, by their names.
  def test_the_reference_names_the_buttons_that_save_in_the_playground
    save = YAML.safe_load_file(File.expand_path("../site/data/words.yml", __dir__)).find { _1["word"] == "save" }
    %i[en ja].each do |lang|
      AsobiSite::UI.fetch(lang).values_at(:save_html, :save_svg).each { |button| assert_includes save["details"][lang.to_s], button }
    end
  end

  # The playground's two steps: start answers a motion's preview at once,
  # finish the whole Reel (what run answers in one step).
  def test_browser_bundle_answers_a_preview_first
    script = <<~RUBY
      eval(File.read(ARGV[0], encoding: "UTF-8"), TOPLEVEL_BINDING, "asobi.rb", 1)
      code = %(show circle(radius: 3).animate(2) { |c, t| c.move(right: t * 9) }\\n)
      first = JSON.parse(Asobi::Web.start(code, "en"))
      waiting = Asobi::Web.waiting?
      whole = JSON.parse(Asobi::Web.finish)
      still = JSON.parse(Asobi::Web.start("show circle\\n", "en"))
      puts JSON.generate([first["pending"], first["frames"].size, waiting, whole == JSON.parse(Asobi::Web.run(code, "en")),
                          still["pending"], Asobi::Web.waiting?, Asobi::Web.finish])
    RUBY
    out, err, status = capture3_utf8({ "ASOBI_LIVE" => nil }, RbConfig.ruby, "-e", script, part("asobi.rb"))
    assert status.success?, err
    assert_equal [true, 1, true, true, nil, false, nil], JSON.parse(out)
  end

  def test_playground_engine_speaks_in_two_steps
    worker = read_part("ruby-worker.js")
    assert_includes worker, "preview: true"
    assert_includes worker, "skipped: true"
    assert_includes worker, "working: true"
    engine = read_part("ruby-engine.js")
    assert_includes engine, "Asobi::Web.start"
    assert_includes engine, "Asobi::Web.finish"
    assert_includes engine, "Asobi::Web.finish_some"
    assert_includes engine, "Asobi::Web.drop"
    config = JSON.parse(read("playground.html")[%r{id="play-config">(.*?)</script>}m, 1])
    assert_operator config["finishTimeout"], :>, config["timeout"]
    assert_includes config["ui"]["too_slow_whole"], config["finishTimeout"].div(1000).to_s
  end

  def test_playground_says_when_ruby_crashed_in_both_languages
    en = JSON.parse(read("playground.html")[%r{id="play-config">(.*?)</script>}m, 1])
    ja = JSON.parse(read("ja/playground.html")[%r{id="play-config">(.*?)</script>}m, 1])
    assert_includes en["ui"]["crashed"], "started again"
    assert_includes ja["ui"]["crashed"], "起動し直しました"
  end

  # ---- what the playground lets through (a link can carry any Ruby) -----------

  # The site's CSP has no 'unsafe-eval', and the js gem runs JS.eval
  # (Function(code)) as it loads: the engine must never ask for it.
  def test_ruby_engine_does_without_the_js_bridge
    engine = read_part("ruby-engine.js")
    refute_match(/require\s*\(?\s*["']js["']/, engine)
    refute_includes engine, ".wrap("
  end

  # Strings reach Ruby as Ruby source (test/web/ruby-string-check.js).
  def test_ruby_engine_writes_strings_as_hex_ruby_literals
    result = node_check("ruby-string-check.js", part("ruby-engine.js"))
    assert_equal 9, result["cases"].size
    result["cases"].each do |c|
      assert c["shape"], "only hex between the quotes: #{c["expr"]}"
      assert c["roundTrip"], "the hex is the UTF-8 bytes of #{c["text"].inspect}"
      ruby = eval(c["expr"]) # rubocop:disable Security/Eval -- checked above: hex digits only
      assert_equal c["text"], ruby
      assert_equal Encoding::UTF_8, ruby.encoding
      assert ruby.valid_encoding?
    end
    assert_equal ['"ja"', '"en"', '"en"', '"en"', '"en"'], result["lang"]
  end

  def test_playground_checks_what_the_engine_sends_in_both_languages
    { "playground.html" => "was not shown", "ja/playground.html" => "表示しませんでした" }.each do |file, words|
      html = read(file)
      config = JSON.parse(html[%r{id="play-config">(.*?)</script>}m, 1])
      assert_includes config["ui"]["blocked"], words, file
      safe = html.index(%r{<script src="[^"]*assets/\h{12}/safe-reel\.js" defer></script>})
      play = html.index(%r{<script src="[^"]*assets/\h{12}/playground\.js" defer></script>})
      assert safe && play && safe < play, "#{file}: safe-reel.js loads before playground.js"
    end
    assert File.exist?(part("safe-reel.js"))
  end

  def test_headers_set_a_content_security_policy_for_every_page
    headers = read("_headers")
    block = headers[%r{^/\*\n((?:  .*\n)+)}, 1]
    assert block, "a /* block"
    csp = block[/^  Content-Security-Policy: (.*)$/, 1]
    assert csp, "a Content-Security-Policy"
    directives = csp.split(";").map(&:strip).to_h { |d| d.split(" ", 2) }
    script = directives.fetch("script-src").split
    refute_includes script, "'unsafe-inline'"
    refute_includes script, "'unsafe-eval'"
    refute_includes script, "https://cdn.jsdelivr.net"
    assert_includes script, AsobiSite::RUBY_WASM.fetch("api")
    assert_includes script, "https://static.cloudflareinsights.com"
    assert_includes directives.fetch("connect-src").split, AsobiSite::RUBY_WASM.fetch("wasm")
    assert_includes directives.fetch("connect-src").split, "https://cloudflareinsights.com"
    assert_equal "'none'", directives.fetch("object-src")
    refute directives.key?("frame-ancestors"), "embedding the site stays allowed"
    assert_includes block, "Strict-Transport-Security: max-age=31536000"
    assert_includes block, "Permissions-Policy: camera=(), geolocation=()"
    refute_match(/microphone/, block, "the player listens to the microphone")
    refute_includes headers, "X-Frame-Options"
  end

  # Ruby's worker, where anybody's sketch may run, gets one more: it loads Ruby
  # from its own folder and the pinned address, and nothing else.
  def test_rubys_worker_has_a_policy_of_its_own
    policies = matching_header_blocks("/#{part("ruby-worker.js").delete_prefix(File.join(@out, ""))}").flat_map { |_, hs| hs.filter_map { _2 if _1 == "Content-Security-Policy" } }
    assert_equal 2, policies.size
    own = policies.last.split(";").to_h { |d| d.strip.split(" ", 2) }
    ruby = AsobiSite::RUBY_WASM
    assert_equal({ "default-src" => "'none'", "script-src" => "'self' 'wasm-unsafe-eval' #{ruby["api"]}", "connect-src" => ruby["wasm"], "worker-src" => "'none'" }, own)
  end

  # After a deploy, Cloudflare's servers do not all have the new files at once
  # and browsers keep JS and CSS for 4 hours. So the site's scripts and styles
  # are in a folder named after what is in them, and a page loads them only
  # from its own build's folder: never a new page with an old script. What
  # Ruby's worker and the stage window load comes by relative paths, from the
  # same folder.
  def test_pages_load_the_sites_own_css_and_js_from_their_builds_folder
    folder = part("").delete_prefix("#{@out}/")
    assert_match(%r{\Aassets/\h{12}/\z}, folder)
    everywhere = %w[site.css check.js paint.js player.js code-url.js site.js]
    only = { "index" => %w[home.js films.js], "reference" => %w[screen.js sketch-engine.js], # (it has a picture with a slider)
             "playground" => %w[tint.js safe-reel.js sketch-engine.js files.js steps.js playground.js],
             "integrations/sonic-pi" => %w[screen.js sonic-pi.js], "integrations/midi" => %w[screen.js] }
    PAGES.each do |page|
      up = "../" * page.count("/")
      { "#{page}.html" => up, "ja/#{page}.html" => "#{up}../" }.each do |rel, root|
        own = read(rel).scan(/\s(?:src|href)="([^"]*\.(?:js|css)(?:[?#][^"]*)?)"/).flatten.reject { _1.start_with?("https://") }
        assert_equal "#{root}assets/again.js", own.shift, "#{rel}: before any part, so that it hears one that does not come"
        assert_equal (everywhere + only.fetch(page, [])).map { "#{root}#{folder}#{_1}" }.sort, own.sort, rel
      end
    end
    { "playground.html" => "", "ja/playground.html" => "../" }.each { |rel, root| assert_equal "#{root}#{folder}", play_config(rel)["parts"] }
    assert_empty Dir.glob(File.join(@out, "assets", "*.{js,css,rb}")).map { File.basename(_1) } - ["again.js"], "no second copy under a name that stays"
    # The pictures keep their names, one folder up from the style that shows them.
    urls = read_part("site.css").scan(/url\("([^"]*)"\)/).flatten.uniq
    assert_equal %w[../grid.svg ../mark.svg ../wave.svg], urls.sort
    urls.each { assert File.file?(File.expand_path(_1, part(""))), _1 }
  end

  # The folder's name: the same for the same parts, another when any part, its
  # place or a header changes (Ruby's worker takes its policy from its own
  # response, and a cache may keep old headers for an old address).
  def test_the_folder_of_parts_is_named_after_what_is_in_it
    Dir.mktmpdir do |dir|
      file = File.join(dir, "stage", "main.js")
      FileUtils.mkdir_p(File.dirname(file))
      File.write(File.join(dir, "site.css"), "body { color: red }\n")
      File.write(file, "let a;\n")
      name = lambda do |headers = nil|
        builder = AsobiSite::Builder.new(data: FIXTURES, out: File.join(dir, "out"), log: nil)
        builder.instance_variable_set(:@all_pages_headers, headers) if headers
        builder.send(:digest_parts, dir)
      end
      first = name.()
      assert_match(/\A\h{12}\z/, first)
      assert_equal first, name.()
      others = [name.(["Permissions-Policy: camera=()"])]
      File.write(file, "let b;\n")
      others << name.()
      File.rename(file, File.join(dir, "stage", "other.js"))
      others << name.()
      assert_equal 4, [first, *others].uniq.size
    end
    builder = AsobiSite::Builder.new(data: FIXTURES, out: @out, log: nil)
    assert_equal File.basename(part("")), builder.send(:digest_parts, part("")), "the site's own"
    assert_raises(AsobiSite::BuildError) { builder.part("site.css") } # not written yet
  end

  # The checker (site/assets/safe-reel.js) with every Reel the site built,
  # and with attacks (test/web/safe-reel-check.js).
  def test_safe_reel_lets_asobis_own_reels_through_and_nothing_else
    result = node_check("safe-reel-check.js", part("safe-reel.js"), File.join(@out, "reels"))

    reels = result["reels"]
    assert_operator reels["count"], :>, 0
    assert_operator reels["canvas"], :>, 0, "the site's reels are Canvas reels, through check.js"
    assert_equal [], reels["rejected"], "every Reel the site built passes"
    assert_equal [], reels["changed"], "with the same frames and parts"

    assert_operator result["attacks"], :>=, 27
    assert_equal [], result["attacksPassed"]
    assert_equal [], result["fineRejected"]
    result["reelRejects"].each { |name, ok| assert ok, "reel rejects: #{name}" }
    assert result["prototypeClean"]

    assert_equal({ "kept" => true, "song" => nil }, result["foreignSong"], "a song from elsewhere is dropped, the picture stays")
    assert_equal({ "id" => "3ff79180f05b", "src" => "assets/beat.wav", "volume" => 0.5 }, result["ownSong"])
    assert_equal({ "id" => "0123456789ab", "src" => "user/0123456789ab", "volume" => 0.5 }, result["userSong"],
                 "a song chosen on the playground page: user/ and its own id")
    assert_operator result["userSongRejects"].size, :>=, 15
    result["userSongRejects"].each { |name, song| assert_nil song, "song dropped (picture kept): #{name}" }
    assert_equal({ "error" => "boom", "code" => "show x" }, result["errorReel"])
    assert_equal %w[background code controls error fps frames parts view], result["partsCopy"]["keys"]
    assert_equal({ "frames" => ["<g/>"], "turn" => "click", "fps" => 30, "sound" => "pop" }, result["partsCopy"]["p1"])

    # Copies of parts inside copies of parts: what they could add to a frame is
    # counted, and a Reel past 200,000 elements or 20,000,000 characters is refused.
    assert_operator result["partRejects"].size, :>=, 9
    result["partRejects"].each { |name, ok| assert ok, "part copies refused: #{name}" }
    assert_equal [true, false], result["partEdges"]["elements"], "100,000 copies of a circle pass, one more does not"
    assert_equal [true, false], result["partEdges"]["text"], "20 copies of a path of 1,000,000 characters pass, 21 do not"
    assert_equal [true, false], result["partEdges"]["depth"], "parts 32 deep pass, 33 deep do not (the player stops at 32)"
  end

  # Reacting parts inside reacting parts, made by asobi itself, made once for
  # the tests that use them: the twelve clickable dots of
  # dot.pulse.when_clicked.repeat(12) inside a picture that spins while
  # hovered, values inside a click, a reacting dot in every slice of a
  # kaleidoscope, and kaleidoscopes that react.
  def self.nested_reels
    @nested_reels ||= begin
      dot = Asobi.circle(radius: 3)
      flower = Asobi.petal.repeat(8).in_fan
      {
        "dots inside a hovered picture" => dot.pulse.when_clicked.repeat(12).in_ring(radius: 20).spin(every: 2).while_hovered.repeat(3).in_row,
        "values inside a click" => dot.pulse.by(:mouse_x).repeat(8).in_ring(radius: 20).spin(every: 1).when_clicked.repeat(4).in_row,
        "a reacting dot in every slice" => [flower.colored(:crimson, :navy).spin(every: 2).kaleidoscope(6),
                                            Asobi.circle(3).pulse.when_clicked.move(up: 9).kaleidoscope(4)].to_art,
        "reacting kaleidoscopes" => flower.spin(every: 2).kaleidoscope(6).when_clicked.repeat(3).in_row
      }.map { |name, thing| { "name" => name, "reel" => Asobi::Reel.of(thing, fps: 10, renderer: :svg) } }
    end
  end

  def nested_reels = self.class.nested_reels

  # They pass the playground's checker as they are, and the player draws
  # every copy in them, whatever frame each copy shows (the stage too, see
  # test_stage_parts_at_rest_stop_where_the_players_copies_do).
  def test_reacting_parts_inside_reacting_parts_pass_and_are_drawn_whole
    nested = nested_reels
    assert nested.all? { _1["reel"]["parts"]&.any? }
    assert nested.any? { |r| r["reel"]["parts"].values.any? { |p| p["frames"].any? { _1.include?("<!--asobi:") } } }, "a part holds another"
    Dir.mktmpdir do |dir|
      file = File.join(dir, "nested.json")
      File.write(file, JSON.generate(nested))
      checked = node_check("safe-reel-check.js", part("safe-reel.js"), File.join(@out, "reels"), file)["nested"]
      assert_equal({ "count" => nested.size, "rejected" => [], "changed" => [] }, checked)
      drawn = node_check("player-check.js", File.expand_path("../lib/asobi/web/player.js", __dir__), file)["nested"]
      assert_equal({ "count" => nested.size, "cut" => [] }, drawn)
    end
  end

  # The checker refuses exactly what the player and the stage would cut short:
  # all three stop copies at the same numbers.
  def test_the_checker_the_player_and_the_stage_stop_copies_at_the_same_numbers
    files = { "safe-reel.js" => part("safe-reel.js"),
              "player.js" => File.expand_path("../lib/asobi/web/player.js", __dir__),
              "svgframe.js" => part("stage/svgframe.js") }
    limits = files.transform_values do |path|
      text = File.read(path, encoding: "UTF-8")
      [text[/\bCOPY_LIMIT = (\d+);/, 1], text[/\bCOPY_TEXT = (\d+);/, 1]]
    end
    limits.each { |file, numbers| assert_equal %w[200000 20000000], numbers, file }
  end

  # A kaleidoscope's frames: a window (clipPath) for every slice, the slices
  # added up (plus-lighter) in a group of their own (isolation), the shared
  # picture once and a <use> of it in every slice; a reacting part is drawn
  # in every slice instead. The playground's checker lets all of it through.
  def test_a_kaleidoscope_reel_passes_the_checker
    code = "flower = petal.repeat(8).in_fan.colored(:crimson, :navy).spin(every: 2).kaleidoscope(6)\n" \
           "show [flower, circle(3).pulse.when_clicked.move(up: 9).kaleidoscope(4)].to_art, renderer: :svg\n"
    build_with(code) do |out|
      reel = reel_in(out, code)
      reel["frames"].each do |frame|
        ids = frame.scan(/<g id="(asobi-[0-9a-z]+)">/).flatten
        assert_equal 1, ids.size, "the flower once"
        assert_equal 12, frame.scan(%(<use href="##{ids.first}"/>)).size
        assert_equal 20, frame.scan(%r{<clipPath id="asobi-[0-9a-z]+">}).size
        assert_equal 20, frame.scan('<g style="mix-blend-mode:plus-lighter" clip-path="url(#asobi-').size
        assert_equal 20 + 2, frame.scan(%(<g style="isolation:isolate">)).size, "inside each window, and the two groups of slices"
        assert_equal 8, frame.scan("<!--asobi:p1-->").size, "the reacting dot in every slice"
      end
      result = node_check("safe-reel-check.js", part("safe-reel.js", out), File.join(out, "reels"))
      assert_equal [], result["reels"]["rejected"]
      assert_equal [], result["reels"]["changed"]
    end
  end

  # The whole Reel in slices (what the worker does), in a plain Ruby.
  def test_browser_bundle_finishes_in_slices
    script = <<~RUBY
      eval(File.read(ARGV[0], encoding: "UTF-8"), TOPLEVEL_BINDING, "asobi.rb", 1)
      code = %(show circle(radius: 3).animate(2) { |c, t| c.move(right: t * 9) }\\n)
      Asobi::Web.start(code, "en")
      slices = 0
      whole = nil
      while Asobi::Web.waiting?
        whole = Asobi::Web.finish_some("0")
        slices += 1
      end
      Asobi::Web.start(code, "en")
      half = Asobi::Web.finish_some("0")
      Asobi::Web.drop
      puts JSON.generate([slices > 1, whole == Asobi::Web.run(code, "en"), half, Asobi::Web.waiting?, Asobi::Web.finish_some("0")])
    RUBY
    out, err, status = capture3_utf8({ "ASOBI_LIVE" => nil }, RbConfig.ruby, "-e", script, part("asobi.rb"))
    assert status.success?, err
    assert_equal [true, true, nil, false, nil], JSON.parse(out)
  end

  def node
    found = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    found || skip("node is not installed")
  end

  def node_check(script, *args)
    out, err, status = capture3_utf8(node, File.expand_path("web/#{script}", __dir__), *args)
    assert status.success?, err
    JSON.parse(out.force_encoding(Encoding::UTF_8))
  end

  # The worker with a pretend engine (test/web/worker-check.js).
  def test_worker_makes_the_whole_reel_in_slices_and_stops_for_a_newer_edit
    result = node_check("worker-check.js", part("ruby-worker.js"))

    whole = result["whole"]["out"].reject { _1["type"] }
    assert_equal({ "id" => 1, "json" => "preview:motion a", "pending" => true }, whole.first)
    assert_operator whole.count { _1["working"] }, :>, 5, "a small message between slices"
    assert_equal({ "id" => 1, "json" => "whole:motion a" }, whole[-2])
    assert_equal({ "id" => 2, "json" => "whole:still" }, whole[-1])
    assert(result["whole"]["log"].all? { _1 == "step 0.08" })

    newer = result["newer"]["out"].reject { _1["type"] || _1["working"] }
    assert_equal [[1, "pending"], [1, "skipped"], [2, "pending"], [2, "json"]],
                 newer.map { [_1["id"], _1["pending"] ? "pending" : (_1.keys - ["id"]).first] }
    assert_equal 1, result["newer"]["log"].count("drop")
    assert_operator result["newer"]["log"].index("drop"), :<, 5, "the old build stopped early"

    fatal = result["fatal"]["out"].last
    assert_equal 1, fatal["id"]
    assert_includes fatal["fatal"], "unreachable"

    assert_equal [["api.js", "asobi-ruby.js", "ruby-engine.js"]], result["imports"], "the site's own two come from the worker's folder"

    song = result["song"]
    assert_equal ["song my.mp3 0123456789ab", "start still"], song["order"], "a song is offered before the run sent after it"
    assert_equal [{ "type" => "ready" }, { "id" => 1, "json" => "whole:still" }], song["out"], "a song gets no answer"
    building = result["songWhileBuilding"]
    assert_equal ["start motion a", "song b.mp3 bbbbbbbbbbbb"], building["order"]
    refute_includes building["log"], "drop", "a song offered during a build does not stop it"
    assert_equal [[1, "pending"], [1, "json"]], building["out"].map { [_1["id"], _1["pending"] ? "pending" : (_1.keys - ["id"]).first] }
  end

  # The page with a pretend worker (test/web/playground-check.js). It takes
  # about ten seconds, so it runs once and these tests share its answers.
  def playground_check
    self.class.instance_variable_get(:@playground_check) ||
      self.class.instance_variable_set(:@playground_check,
                                       node_check("playground-check.js", part("playground.js"),
                                                  File.join(@out, "playground.html")))
  end

  def play_config(file = "playground.html") = JSON.parse(read(file)[%r{id="play-config">(.*?)</script>}m, 1])

  # A UI text with each %s filled in, as playground.js does.
  def fill(text, *values) = text.gsub("%s") { values.shift.to_s }

  def test_playground_recovers_after_ruby_crashes
    result = playground_check
    crashed = result["crashed"]

    assert_equal part("ruby-worker.js").delete_prefix("#{@out}/"), result["workerStart"], "Ruby's worker is one of the page's own parts"

    then_ = result["fatalThen"]
    assert_equal [true, false], then_["workers"].map { _1["terminated"] }, "the broken worker is replaced"
    assert_equal [], then_["workers"][1]["ran"], "the code that crashed is not run again by itself"
    assert_equal [crashed], then_["errors"]
    after = result["fatalAfter"]
    assert_equal ["fine b"], after["workers"][1]["ran"]
    assert_nil after["marker"]["error"]
    assert_equal 2, after["marker"]["frames"]

    error = result["error"]
    assert_equal [true, false], error["workers"].map { _1["terminated"] }
    assert_equal [crashed], error["errors"]
    assert_equal ["fine b"], error["workers"][1]["ran"]

    newest = result["newest"]
    assert_equal ["fine b"], newest["workers"][1]["ran"], "the newest waiting edit runs on the new worker"
    assert_equal "fine b", newest["last"]["code"]

    fails = result["bootFails"]
    assert_equal 2, fails["workers"].size, "no restart loop"
    assert_equal result["ruby_failed"], fails["status"]
    assert_equal 0, fails["scripts"], "no switch to the page engine"

    blocked = result["blocked"]
    attack = result["attack"]
    assert_equal [blocked, blocked], attack["errors"], "the preview and the whole Reel"
    assert(attack["shown"].none? { _1["frames"]&.any? { |f| f.include?("onerror") } }, "the frames never reach the player")
    assert_equal({ "error" => blocked, "code" => "attack a", "frames" => nil }, attack["shown"].last)
    refute attack["polluted"], "an id of __proto__ is ignored"
    assert_nil attack["after"]["error"], "the next sketch runs as usual"
    assert_equal 2, attack["after"]["frames"]

    assert_equal 0, result["noChecker"]["frames"], "without the checker nothing from the engine is shown"

    https = result["httpsNoWorker"]
    assert_equal result["ruby_failed"], https["status"]
    assert_equal 0, https["scripts"], "on https, never Ruby on the page"
    assert_equal 3, https["workers"].size, "a part can be missing for a moment (test/parts_test.rb)"
    assert_equal 1, result["fileNoWorker"]["scripts"], "on file://, the page engine is the fallback"
    assert_equal 1, result["fileNoWorker"]["workers"].size, "at once"

    saving = result["saving"]
    assert_equal saving["saveSvg"], saving["stillLabel"]
    assert_equal saving["saveHtml"], saving["pendingLabel"]
    assert_equal saving["waitToSave"], saving["pendingStatus"]
    assert_equal 1, saving["countWhilePending"], "pending motion is not downloaded yet"
    assert_equal saving["saveHtml"], saving["dynamicLabel"]

    svg = saving["svgDownload"]
    assert_equal "asobi.svg", svg["filename"]
    assert_equal "image/svg+xml;charset=utf-8", svg["mime"]
    assert_includes svg["content"], '<svg xmlns="http://www.w3.org/2000/svg" viewBox="-12 -12 24 24"'
    assert_includes svg["content"], 'width="512" height="512"'
    assert_includes svg["content"], '<rect x="-12" y="-12" width="24" height="24" fill="white"/>'
    assert_includes svg["content"], '<circle r="10"/>'

    html = saving["htmlDownload"]
    assert_equal "asobi.html", html["filename"]
    assert_equal "text/html;charset=utf-8", html["mime"]
    assert html["content"].start_with?("<!doctype html>\n")
    assert_includes html["content"], "/*PLAYER*/"
    assert_includes html["content"], "<\\/script>"
    assert_includes html["content"], "\\u003c/script>"
    assert_includes html["content"], "data:audio/wav;base64,UklGRg=="
    assert_includes html["content"], '"volume":0.5'
    assert_equal ["assets/beat.wav", part("player.js").delete_prefix("#{@out}/")].sort, saving["fetched"].sort
    refute_includes saving["afterAttackDownload"]["content"], "onerror", "attack frames never enter a download"
    assert_includes read("playground.html"), 'id="download"'
    assert_includes read("ja/playground.html"), "HTML を保存"
    assert_includes read("ja/playground.html"), "SVG を保存"
  end

  # ---- songs chosen on the playground page (play "my-song.mp3") ----------------
  # (photos go the same way: test/playground_test.rb)

  # One button, for songs and photos alike.
  def test_playground_has_a_choose_file_button_in_both_languages
    { "playground.html" => ["Choose file", "Playing "], "ja/playground.html" => ["ファイルを選ぶ", "を流します"] }.each do |file, (label, ready)|
      html = read(file)
      assert_match(%r{<button type="button" id="choose" class="small" title="[^"]+">#{label}</button>}, html, file)
      assert_includes html, '<input type="file" id="file" accept=".png,image/png,.jpg,image/jpeg,.jpeg,.svg,image/svg+xml,' \
                            '.mp3,.wav,.m4a,.aac,.ogg,.oga,.opus,.flac,.webm,audio/*" hidden>'
      config = play_config(file)
      assert_equal Asobi::Song::KINDS, config["songKinds"]
      assert_equal Asobi::ImageFile::KINDS, config["photoKinds"]
      assert_equal Asobi::Song::EMBED_LIMIT, config["songEmbedLimit"]
      assert_includes config["ui"]["song_ready"], ready
      assert_includes config["ui"]["file_kind"], Asobi::Song::KINDS.keys.join(" ")
      assert_includes config["ui"]["song_too_big"], "20 MB"
      assert config["ui"]["file_unread"]
    end
    assert_match(/\.play\.dropping::after/, read_part("site.css"))
  end

  # ---- Share: Copy link, Post on X, Send to Made with asobi --------------------

  # One button in the bar ("Copy link" was there) and a small menu under it.
  def test_playground_has_a_share_menu_in_both_languages
    { "playground.html" => ["Share", "Copy link", "Post on X", "Send to Made with asobi", "Made with asobi"],
      "ja/playground.html" => ["共有", "リンクをコピー", "X に投稿", "みんなの作品に送る", "asobi で作りました"] }.each do |file, (share, copy, x, art, text)|
      html = read(file)
      bar = html[%r{<div class="play-bar">.*?<section class="play-edit"}m]
      assert_includes bar, %(<button type="button" id="share" class="small" aria-haspopup="menu" aria-expanded="false" aria-controls="share-menu">#{share}</button>), file
      menu = bar[%r{<div id="share-menu" class="share-menu" role="menu" aria-labelledby="share" hidden>(.*?)</div>}m, 1]
      assert menu, "#{file}: the menu, hidden until Share opens it"
      items = menu.scan(%r{<(button|a) ([^>]*)>(.*?)</\1>}m).map { |tag, attrs, inner| [tag, attrs[/id="([^"]+)"/, 1], inner.gsub(/<[^>]+>/, "")] }
      assert_equal [["button", "copy", copy], ["a", "share-x", x], ["a", "share-art", "#{art} GitHub"]], items, file
      assert_equal 3, menu.scan(/role="menuitem" tabindex="-1"/).size, file
      assert_includes menu, %(<button type="button" id="copy" role="menuitem" tabindex="-1">), file
      assert_includes menu, %(id="share-x" role="menuitem" tabindex="-1" href="https://x.com/intent/tweet" target="_blank" rel="noopener"), file
      assert_includes menu, %(id="share-art" role="menuitem" tabindex="-1" href="#{AsobiSite::SUBMIT_ART_URL}" target="_blank" rel="noopener"), file
      assert_includes menu, %(<span class="note">GitHub</span>), file
      # no more buttons than before: the words link, Start again, Choose file, Share, Stage window, Save HTML
      assert_equal %w[words reset choose share stage-window download],
                   bar.scan(/<(?:a|button) ([^>]*class="small"[^>]*)>/).map { _1[0][/id="([^"]+)"/, 1] || "words" }, file

      config = play_config(file)
      assert_equal "https://x.com/intent/tweet", config["postOnX"]
      assert_equal AsobiSite::SHARE_HASHTAGS, config["hashtags"]
      assert_equal %w[asobi_gem ruby], config["hashtags"]
      assert_equal AsobiSite::SUBMIT_ART_URL, config["submitArt"]
      assert_equal "https://github.com/Hayato1031/asobi/issues/new?template=submit_art.yml", config["submitArt"]
      assert_equal text, config["ui"]["share_text"]
      %w[copied copy_failed art_code_copied art_code_copy_failed].each { assert config["ui"][_1], "#{file}: ui #{_1}" }
    end
    assert_includes play_config["ui"]["art_code_copied"], "Code"
    assert_includes play_config("ja/playground.html")["ui"]["art_code_copied"], "「コード」"
    # what the form's Code field says when the code went on the clipboard instead (a Ruby comment)
    assert_equal "# Your code was copied to the clipboard. Replace this line with it (paste).", play_config["ui"]["art_code_note"]
    assert_equal "# コードをクリップボードにコピーしました。この行を消して貼り付けてください。",
                 play_config("ja/playground.html")["ui"]["art_code_note"]
  end

  # Start again takes the code away, and the link that holds it (a Reddit reader lost a
  # sketch to it, 2026-12-20): unless the code is the default sketch, it asks first.
  def test_start_again_asks_before_it_throws_the_code_away
    assert_includes play_config["ui"]["reset_confirm"], "Undo brings your code back"
    assert_includes play_config("ja/playground.html")["ui"]["reset_confirm"], "「元に戻す」で取り戻せます"
    js = read_part("playground.js")
    handler = js[/document\.getElementById\("reset"\)\.addEventListener\("click", function \(\) \{\n(.*?)\n  \}\);/m, 1]
    refute_nil handler, "the Start again handler"
    lines = handler.lines.map(&:strip)
    assert_equal 'if (editor.value !== cfg.defaultCode && !window.confirm(U.reset_confirm)) return;', lines[0],
                 "it asks before anything changes"
    assert_equal "if (editor.value !== cfg.defaultCode) change(function () { editor.value = cfg.defaultCode; });", lines[1],
                 "as a step that Undo takes back (test/beside_test.rb does it)"
  end

  # How playground.js fills the two links, and the menu's place on the page.
  def test_playground_share_menu_is_wired_and_not_clipped
    js = read_part("playground.js")
    assert_includes js, "xLink.href = CodeURL.postOnX(cfg.postOnX, U.share_text, viewLink(), cfg.hashtags);"
    assert_includes js, "CodeURL.submitArt(cfg.submitArt, editor.value, ART_URL_MAX, U.art_code_note, setNow())"
    assert_includes js, "var ART_URL_MAX = 8000;"
    assert_match(/function shareLinks\(\) \{\n    replaceHash\(sketchHash\(\)\);/, js, "the same link as Copy link")
    css = read_part("site.css")
    assert_match(/\.share-menu \{[^}]*position: absolute;[^}]*z-index: 10;/, css)
    assert_match(/\.share-menu\[hidden\] \{ display: none; \}/, css)
    # nothing around the menu cuts it off
    %w[.play .play-bar].each do |sel|
      rule = css[/^#{Regexp.escape(sel)} \{[^}]*\}/]
      assert rule, sel
      refute_match(/overflow/, rule, sel)
    end
    # The links open a new tab, which no rule of the policy limits (it has no navigate-to).
    refute_includes read("_headers"), "navigate-to"
  end

  # AsobiCodeURL.postOnX and submitArt (code-url.js), in plain Node.
  def test_share_addresses_carry_the_sketch
    node = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    skip "node is not installed" unless node

    form = AsobiSite::SUBMIT_ART_URL
    room = 8000 - "#{form}&code=".size # the longest code (of plain letters) whose address is 8000 characters
    cases = {
      "x" => { "base" => "https://x.com/intent/tweet", "text" => "asobi で作りました", "tags" => AsobiSite::SHARE_HASHTAGS,
               "link" => "https://asobi.myura.me/ja/playground#code=#{AsobiSite.encode_code(CODES[1])}" },
      "codes" => CODES, "form" => form, "fits" => "a" * room, "over" => "a" * (room + 1), "long" => "show circle\n" * 700,
      "note" => "# コードをクリップボードにコピーしました。この行を消して貼り付けてください。",
      "set" => { "s" => { "大きさ" => 0.51 }, "k" => ["1"] }, "many" => { "s" => (1..900).to_h { ["slider#{_1}", 0.5] } }
    }
    script = <<~JS
      const api = require(process.argv[1]);
      const c = JSON.parse(require("fs").readFileSync(0, "utf8"));
      console.log(JSON.stringify({
        x: api.postOnX(c.x.base, c.x.text, c.x.link, c.x.tags),
        codes: c.codes.map((code) => api.submitArt(c.form, code, 8000, c.note)),
        fits: api.submitArt(c.form, c.fits, 8000, c.note), over: api.submitArt(c.form, c.over, 8000, c.note),
        long: api.submitArt(c.form, c.long, 8000, c.note),
        set: [c.codes[1], c.long].map((code) => api.submitArt(c.form, code, 8000, c.note, c.set)),
        many: api.submitArt(c.form, c.codes[1], 8000, c.note, c.many)
      }));
    JS
    out, err, status = capture3_utf8(node, "-e", script, part("code-url.js"), stdin_data: JSON.generate(cases))
    assert status.success?, err
    got = JSON.parse(out.force_encoding(Encoding::UTF_8))

    x = cases["x"]
    assert_equal "https://x.com/intent/tweet?text=#{ERB::Util.url_encode(x["text"])}&url=#{ERB::Util.url_encode(x["link"])}" \
                 "&hashtags=asobi_gem,ruby", got["x"]
    query = URI.decode_www_form(URI(got["x"]).query).to_h
    assert_equal({ "text" => x["text"], "url" => x["link"], "hashtags" => "asobi_gem,ruby" }, query)

    got["codes"].zip(CODES).each do |art, code|
      assert art["filled"]
      assert art["url"].start_with?("#{form}&code="), art["url"]
      assert_equal [["template", "submit_art.yml"], ["code", code]], URI.decode_www_form(URI(art["url"]).query)
    end
    assert_equal({ "url" => "#{form}&code=#{cases["fits"]}", "filled" => true }, got["fits"])
    assert_equal 8000, got["fits"]["url"].size
    # too long: the form with the note in its Code field
    noted = "#{form}&code=#{ERB::Util.url_encode(cases["note"])}"
    assert_equal({ "url" => noted, "filled" => false }, got["over"])
    assert_equal({ "url" => noted, "filled" => false }, got["long"])
    assert_equal [["template", "submit_art.yml"], ["code", cases["note"]]], URI.decode_www_form(URI(got["long"]["url"]).query)
    # how it is set, in the form's own field, also when the code is too long
    form_ids = YAML.safe_load_file(File.expand_path("../.github/ISSUE_TEMPLATE/submit_art.yml", __dir__))["body"].filter_map { _1["id"] }
    got["set"].zip([CODES[1], cases["note"]], [true, false]).each do |art, code, filled|
      query = URI.decode_www_form(URI(art["url"]).query)
      assert_equal [["template", "submit_art.yml"], ["code", code], ["settings", JSON.generate(cases["set"])]], query
      assert_equal filled, art["filled"]
      assert_empty query.map(&:first) - ["template"] - form_ids
    end
    assert_equal({ "url" => noted, "filled" => false }, got["many"], "never an address GitHub refuses")
  end

  def test_playground_plays_songs_chosen_on_the_page
    songs = playground_check["songs"]
    ui = play_config["ui"]

    not_song = songs["notSong"]
    assert_equal fill(ui["file_kind"], "notes.txt"), not_song["status"]
    assert_equal 0, not_song["told"], "a file of another kind is not offered"
    assert_equal 0, not_song["read"], "nor read"
    assert_equal %(require "asobi"\n\nshow circle\n), not_song["code"]

    # the name as a Ruby string: quotes escaped, #{...} not run; right after require "asobi"
    assert_equal %(require "asobi"\nplay "my \\"best\\" \\\#{song}.mp3"\n\nshow circle\n), songs["firstCode"]
    assert_equal({ "type" => "song", "name" => 'my "best" #{song}.mp3', "id" => songs["expectedId"] }, songs["songMessage"]) # rubocop:disable Lint/InterpolationCheck
    assert songs["toldBeforeRun"], "the worker hears of the song before the run that plays it"
    assert_match(/\Ablob:/, songs["bestSrc"])
    assert songs["bestIsTheFile"], "the player plays the chosen File itself"
    assert_equal fill(ui["song_ready"], 'my "best" #{song}.mp3'), songs["readyStatus"] # rubocop:disable Lint/InterpolationCheck

    assert_equal %(play "beat copy.wav", volume: 0.5\nshow circle\n), songs["secondCode"], "an existing play line keeps its options"
    assert songs["copyIsBlob"]
    assert_equal({ "blobs" => 0, "src" => true }, songs["sameAgain"], "the same file again: the same song, still playing")

    assert_equal({ "filename" => "asobi.html", "data" => true, "blob" => false, "user" => false }, songs["html"],
                 "asobi.html carries the song itself")
    refute songs["fetchedBlob"]
    assert_equal ["beat copy.wav"], songs["dataReads"], "read whole only to save it"

    assert_equal ['song:my "best" #{song}.mp3', "song:beat copy.wav"], songs["replay"], # rubocop:disable Lint/InterpolationCheck
                 "after a crash, the new worker hears every song first (and the code that crashed is not run)"
    assert_equal songs["bestSrcNow"], songs["againSrc"], "the same song plays from the same file after the crash"
    refute songs["againPending"], "a motion's preview is not shown over the picture on screen"

    assert_equal({ "song" => nil, "frames" => 1 }, songs["spoofed"], "user/<id> for a file never chosen: no song, the picture shows")
  end

  # The id: SHA-256 of the size, the first MiB and the last MiB, the same with
  # or without crypto.subtle; a long file is never read whole.
  def test_playground_names_a_song_from_a_bounded_sample_of_its_file
    result = playground_check
    ids = result["ids"]
    assert_equal ids["node"], ids["subtle"]
    assert_equal ids["node"], ids["js"], "the page's own SHA-256 gives the same id"
    pattern = ->(from, to) { (from...to).map { |i| (i * 31 + (i >> 8)) & 255 }.pack("C*") }
    mib = 1024 * 1024
    ids["sizes"].zip(ids["node"]).each do |size, id|
      sample = size <= 2 * mib ? pattern.(0, size) : pattern.(0, mib) + pattern.(size - mib, size)
      assert_equal Digest::SHA256.hexdigest(size.to_s + sample)[0, 12], id, "size #{size}"
    end

    big = result["big"]
    assert_equal big["expected"], big["id"]
    assert_equal [{ "name" => "long mix.mp3", "start" => 0, "size" => mib },
                  { "name" => "long mix.mp3", "start" => big["size"] - mib, "size" => mib }], big["reads"]
    assert big["playing"]
    assert_equal fill(play_config["ui"]["song_too_big"], "long mix.mp3", "21.0"), big["status"]
    assert_equal 0, big["saved"], "a song over 20 MB is not put inside a saved page"
    assert_equal [], big["dataReads"]
    assert_equal [], big["fetched"]
  end

  def test_playground_takes_a_song_file_dropped_on_it
    drop = playground_check["drop"]
    assert_equal({ "dropping" => false, "prevented" => [] }, drop["text"], "dragging text is left alone")
    assert drop["over"], "a drag of files shows where to drop"
    refute drop["after"]
    assert_equal %w[dragenter dragover drop], drop["prevented"]
    assert_equal %(play "dropped.ogg"\nshow circle\n), drop["code"]
    assert_equal ["dropped.ogg"], drop["told"]
  end

  # While a motion's whole Reel is made, what is on screen goes on moving,
  # here and on the stage; saving waits; the stage never gets a song.
  def test_playground_keeps_the_picture_moving_while_a_motion_is_made
    pending = playground_check["pending"]
    ui = play_config["ui"]
    assert_equal [{ "pending" => false, "frames" => 2 }], pending["moving"]["shown"], "no preview between two pictures"
    assert_equal [false], pending["moving"]["reels"], "the stage gets only the whole Reel"

    held = pending["held"]
    assert_equal [{ "pending" => false, "error" => nil, "frames" => 2 }], held["shown"],
                 "the error goes away; the moving picture stays, not the preview"
    assert_equal [{ "type" => "code" }, { "type" => "error", "error" => nil }], held["posted"]
    assert_equal ui["save_html"], held["label"]
    assert_equal ui["wait_to_save"], held["status"]
    assert_equal 0, held["downloads"]

    stage = pending["stage"]
    assert_operator stage["reels"], :>=, 2
    assert_equal 0, stage["songs"], "no song (nor blob: or user/) goes to the stage"
    assert_equal %w[assets/beat.wav blob], stage["playerSongs"], "while the page itself plays them"

    assert_equal true, pending["firstLoad"].first, "with nothing on screen, the preview shows at once"
  end

  def test_playground_offers_songs_to_ruby_on_the_page_too
    calls = playground_check["pageEngine"]["calls"]
    play = calls.index(%(start:play "page.mp3"\nshow circle\n))
    crash = calls.index("start:crash a")
    assert play && crash, calls.inspect
    assert_equal "song:page.mp3:ID", calls[play - 1], "offered before the run"
    assert_equal ["song:page.mp3:ID"], calls[(crash + 1)..], "and again to the fresh Ruby after a crash"
    assert_match(/\Ablob:/, playground_check["pageEngine"]["src"])
  end

  # In a plain Ruby: offer_song takes a file name of a kind play takes (with
  # folders in it, too: a link's code may say play "songs/mine.mp3") and 12 hex
  # digits, and a song the playground does not have names the songs it has and
  # the button.
  def test_browser_bundle_offers_songs_chosen_on_the_page
    script = <<~RUBY
      eval(File.read(ARGV[0], encoding: "UTF-8"), TOPLEVEL_BINDING, "asobi.rb", 1)
      offered = Asobi::Web.offer_song("my song.mp3", "0123456789ab")
      refused = [["a\\nb.mp3", "0123456789ab"], ["x.txt", "0123456789ab"], [".mp3", "0123456789ab"], ["", "0123456789ab"],
                 ["x.mp3", "0123456789AB"], ["x.mp3", "0123456789a"], ["x.mp3", "0123456789ab\\n"], ["x.mp3", "../../x"]]
                .map { |name, id| Asobi::Web.offer_song(name, id) }
      mine = JSON.parse(Asobi::Web.run(%(play "my song.mp3", volume: 0.5\\nshow circle\\n), "en"))["song"]
      beat = JSON.parse(Asobi::Web.run(%(play "beat.wav"\\nshow circle\\n), "en"))["song"]
      Asobi::Web.offer_song("other.ogg", "bbbbbbbbbbbb")
      still = JSON.parse(Asobi::Web.run(%(play "my song.mp3"\\nshow circle\\n), "en"))["song"]
      en = JSON.parse(Asobi::Web.run(%(play "missing.mp3"\\nshow circle\\n), "en"))["error"]
      ja = JSON.parse(Asobi::Web.run(%(play "missing.mp3"\\nshow circle\\n), "ja"))["error"]
      folder = Asobi::Web.offer_song("songs/mine.mp3", "cccccccccccc") && JSON.parse(Asobi::Web.run(%(play "songs/mine.mp3"\nshow circle\n), "en"))["song"]
      puts JSON.generate([offered, refused, mine, beat, still, en, ja, Asobi::Sketch.playground.frozen?, folder])
    RUBY
    out, err, status = capture3_utf8({ "ASOBI_LIVE" => nil }, RbConfig.ruby, "-e", script, part("asobi.rb"))
    assert status.success?, err
    offered, refused, mine, beat, still, en, ja, frozen, folder = JSON.parse(out.force_encoding(Encoding::UTF_8))
    assert offered
    assert_equal [false] * 8, refused
    assert_equal({ "id" => "0123456789ab", "src" => "user/0123456789ab", "volume" => 0.5 }, mine)
    assert_equal({ "id" => AsobiSite.song_id, "src" => "assets/beat.wav" }, beat, "the site's song stays")
    assert_equal "user/0123456789ab", still["src"], "an earlier song stays when another is offered"
    assert_equal({ "id" => "cccccccccccc", "src" => "user/cccccccccccc" }, folder)
    assert frozen
    assert_includes en, 'play.rb:1  The playground has no song "missing.mp3". It can play "beat.wav", "my song.mp3", "other.ogg" now'
    assert_includes en, "“Choose file”"
    assert_includes en, "drop it here"
    refute_includes en, "on your computer"
    assert_includes ja, '遊び場に "missing.mp3" という曲はありません。いま流せる曲は "beat.wav", "my song.mp3", "other.ogg" です。'
    assert_includes ja, "「ファイルを選ぶ」"
  end

  def test_build_stops_when_the_runner_does_not_name_the_choose_file_button
    original = AsobiSite::PLAYGROUND
    Dir.mktmpdir do |dir|
      FileUtils.cp_r(Dir.glob(File.join(original, "*")), dir)
      edit(File.join(dir, "runner.rb")) { _1.gsub("「ファイルを選ぶ」", "「ファイル」") }
      AsobiSite.send(:remove_const, :PLAYGROUND)
      AsobiSite.const_set(:PLAYGROUND, dir)
      error = assert_raises(AsobiSite::BuildError) { AsobiSite::Bundle.source }
      assert_includes error.message, "site/playground/runner.rb: the :play_choose_song message (ja) must name the button as 「ファイルを選ぶ」"
    ensure
      AsobiSite.send(:remove_const, :PLAYGROUND)
      AsobiSite.const_set(:PLAYGROUND, original)
    end
  end

  def test_ruby_engine_offers_songs_as_hex_ruby_literals
    engine = read_part("ruby-engine.js")
    assert_includes engine, %("Asobi::Web.offer_song(" + rubyString(name) + ", " + rubyString(id) + ")")
    assert_includes read_part("ruby-worker.js"), 'msg.type === "song"'
  end

  # Editing in the 3D worlds keeps the stage's clock running (as the flat
  # view and the player do): a new Reel does not send a motion back to t = 0.
  def test_stage_clock_goes_on_across_reels
    frames = File.read(File.join(AsobiSite::STAGE, "frames.js"), encoding: "UTF-8")
    set_reel = frames[/^  setReel\(reel\) \{\n.*?^  \}\n/m]
    assert set_reel
    refute_includes set_reel, "this.time = 0"
  end

  # The player's reacting parts and sound analysis, without a browser (test/web/player-check.js).
  def test_player_numbers_copies_of_reacting_parts_and_hears_beats
    result = node_check("player-check.js", File.expand_path("../lib/asobi/web/player.js", __dir__))

    compose = result["compose"]
    assert_equal '<a/><g data-asobi-part="p1" data-asobi-n="0"><i0/></g><g data-asobi-part="p1" data-asobi-n="1"><i1/></g>' \
                 '<g data-asobi-part="p2" data-asobi-n="0"><o1><g data-asobi-part="p1" data-asobi-n="2"><i2/></g></o1></g>' \
                 "<!--asobi:p9--><b/>", compose["html"], "markers become numbered copies, nested ones too"
    assert_equal [["p1", 0, 0, -1], ["p1", 1, 1, -1], ["p2", 0, 1, -1], ["p1", 2, 2, 2]], compose["copies"]
    assert_equal "<i2/>", compose["inner"][3]
    refute_includes compose["outOfRange"], "<i1/>", "a frame out of range shows frame 0"
    assert compose["has"]["click"] && compose["has"]["mic"]
    assert_nil compose["noParts"], "a Reel without parts takes the plain path"
    assert compose["sameShape"]
    assert_equal 32, compose["cycle"], "a cycle stops at the depth limit"

    budget = result["budget"]
    %w[doubling wide longText].each do |name|
      assert_operator budget[name]["left"], :>, 0, "#{name}: copies stop, the rest of the markers are left"
      assert_operator budget[name]["elements"], :<=, 200_000, name
      assert budget[name]["textOk"], "#{name}: the copies add at most 20,000,000 characters"
    end
    assert_equal [0, 1], budget["elements"], "100,000 copies of a circle are drawn, one more is left"
    assert_equal [0, 1], budget["text"], "20 copies of a path of 1,000,000 characters are drawn, the 21st is left"
    assert_equal [0, 336], budget["shown"], "the frame a copy shows now is what counts"
    assert_equal [0, 1], budget["depth"], "parts 32 deep are drawn, the 33rd is left"

    assert_equal [0, 0, 1, 1, 2, 4, 4, 4, 0], result["valueIndex"]
    assert_equal [0, 0, 1, 2, -1, -1], result["onceIndex"]

    beats = result["beats"]
    assert_equal 20, beats["kicks120"]
    assert_equal 20, beats["withHats"], "hats are not beats"
    assert_equal 0, beats["silence"]
    assert_equal 0, beats["noise"]
    assert_operator beats["fast"], :<=, 50, "never closer than 0.2 s"

    listener = result["listener"]
    %w[silence afterMusicLong room].each do |name|
      assert_equal({ "volume" => 0, "low" => 0, "mid" => 0, "high" => 0, "pitch" => 0 }, listener[name].except("beats"), name)
    end
    assert_equal 0, listener["room"]["beats"]
    assert_operator listener["afterMusic"]["pitch"], :>, 0.3, "pitch holds a moment after the sound stops"
    assert_operator listener["attack"], :<=, 2, "fast attack (frames)"
    assert_includes 8..40, listener["release"], "slower release (frames)"
    sweep = listener["sweep"]
    assert_operator sweep.first, :<, 0.1
    assert_operator sweep.last, :>, 0.85
    assert_equal sweep.sort, sweep, "pitch rises with the sweep"
    assert_equal 20, listener["kickBeats"]
    assert_equal 0, listener["quietKicks"]

    sound = result["sound"]
    assert_equal [{ "sound" => "pop" }, { "note" => 60 }, { "sound" => "bell" }, nil, nil, nil, nil], sound["partSound"],
                 "the six names and notes sound; value parts and unknown names are silent"
    assert_equal [true, false], sound["hasSound"]
    assert_equal [{ "id" => "3f9a0c2b7d1e", "src" => "/song/3f9a0c2b7d1e", "volume" => 0.5 },
                  { "id" => "3f9a0c2b7d1e", "src" => "data:audio/mpeg;base64,AAAA", "volume" => 1 },
                  { "id" => "a", "src" => "x.mp3", "volume" => 1 }, nil, nil], sound["songOf"]
  end

  # Each save in the live view is a new Reel. What was switched on by a click
  # stays on in the part it was on in, wherever that is in the new Reel: until
  # 0.5.0 it went by number, so a part added behind took it over.
  def test_a_save_keeps_what_is_on_in_the_part_it_was_on_in
    pad = ->(color, x, art = square(10)) { art.colored(color).pulse(every: 1).when_clicked(toggle: true).move(right: x) }
    row = ->(*colors) { colors.each_with_index.map { |c, i| pad[c, i * 20] }.reduce(:+) }
    spin = square(10).colored(:red).spin(every: 1).when_clicked(toggle: true)
    hovered = ->(color, x, art = square(10)) { pad[color, x, art].spin(every: 2).when_hovered }
    saves = {
      # one more part, in front and behind; one less; the other way round
      more: [row[:red], [row[:red, :blue], row[:blue, :red], row[:gold, :blue, :red]], [0]],
      less: [row[:blue, :gold, :red], [row[:gold, :red], row[:red]], [2]],
      turned: [row[:red, :blue], [row[:blue, :red]], [0]],
      gone: [row[:red, :blue], [row[:blue]], [0]],
      # told apart by colour, shape and motion alike
      black: [row[:black], [row[:red, :black]], [0]],
      shapes: [pad[:red, 0], [pad[:red, 0, circle(10)] + pad[:red, 20]], [0]],
      motions: [spin, [pad[:red, 0] + spin.move(right: 20)], [0]],
      inner: [hovered[:red, 0], [hovered[:red, 0, circle(10)] + hovered[:red, 20]], [1]],
      # of parts alike, the same one from the first; moved is still the same
      alike: [row[:red, :red, :red], [row[:blue, :red, :red, :red]], [1]],
      behind: [row[:red, :red], [row[:red, :red, :red]], [1]],
      among: [row[:red, :red, :red, :blue], [row[:red, :gold, :red]], [2]],
      moved: [pad[:red, 0], [pad[:red, 50]], [0]],
      # changed where it is: the one in its place goes on, unless that was another's
      recolored: [row[:red, :blue], [row[:green, :blue]], [0]],
      both: [row[:red, :blue], [row[:blue, :green]], [0]],
      # nothing to react, and back
      still: [row[:red], [square(10), row[:red]], [0]]
    }
    json = saves.transform_values do |first, rest, on|
      { reels: [first, *rest].map { JSON.parse(Asobi::Reel.json(Asobi::Reel.of(_1, paper: [200, 100]))) }, on: }
    end
    kept = Dir.mktmpdir do |dir|
      File.write(file = File.join(dir, "kept.json"), JSON.generate(json))
      node_check("player-check.js", File.expand_path("../lib/asobi/web/player.js", __dir__), "", file)["kept"]
    end

    assert_equal [[0.5], [0.6, 0], [0, 0.7], [0, 0, 0.8]], kept["more"]
    assert_equal [[0, 0, 0.5], [0, 0.6], [0.7]], kept["less"]
    assert_equal [[0.5, 0], [0, 0.6]], kept["turned"]
    assert_equal [[0.5, 0], [0]], kept["gone"], "its part is gone, and the one now first was off"
    %w[black shapes motions].each { assert_equal [[0.5], [0, 0.6]], kept[_1], _1 }
    assert_equal [[0, 0.5], [0, 0, 0, 0.6]], kept["inner"], "a click inside a hover"
    assert_equal [[0, 0.5, 0], [0, 0, 0.6, 0]], kept["alike"]
    assert_equal [[0, 0.5], [0, 0.6, 0]], kept["behind"]
    assert_equal [[0, 0, 0.5, 0], [0, 0, 0.6]], kept["among"], "one of those alike changed: the others keep their numbers"
    assert_equal [[0.5], [0.6]], kept["moved"]
    assert_equal [[0.5, 0], [0.6, 0]], kept["recolored"]
    assert_equal [[0.5, 0], [0, 0]], kept["both"]
    assert_equal [[0.5], [], [0]], kept["still"]
  end

  # Stage 3 (手元, DESIGN.md section 16) on pretend pages, without a browser:
  # values, switches, P, sliders, the meter, takes, and lead -> follow
  # (test/web/player-check.js; its painter is a stub, so paint.js is not needed).
  def test_player_hand_values_switches_pause_sliders_meter_and_stage
    hand = node_check("player-check.js", File.expand_path("../lib/asobi/web/player.js", __dir__))["hand"]
    near = ->(want, got, what) { assert_equal want.size, got.size, what; want.zip(got) { |w, g| w.nil? ? assert_nil(g, what) : assert_in_delta(w, g, 1e-9, what) } }

    v = hand["values"]
    assert_equal [1, 0.25, 0, 0], v["pressed"], "a press: (1 - t / 0.5)^2 at 0, 0.25, 0.5, 0.6 s"
    near.([0, 0.5, 1, 1], v["switched"], "a switch: (1 - cos(pi s)) / 2, s 0 to 1 in 0.5 s")
    assert_equal [1, 0.25, 0, 0], v["beat"], "a beat falls like a press"
    assert_operator v["back"]["step"], :<, 0.06, "switched back after 0.2 s: no jump"
    assert_in_delta (1 - Math.cos(Math::PI * 0.4)) / 2, v["back"]["top"], 1e-6
    assert_equal 0, v["back"]["end"]
    assert_equal [0.7, 1], [v["slider"], v["clamped"]]

    sw = hand["switches"]
    near.([0.5, 1, 0.5, 0.5], sw["on"]["drive"], "one switch for key 1: its reacts go on together")
    near.([0.6, 1, 0.6, 0.6, 0.1], sw["kept"]["drive"], "a new Reel: the switch stays on, a new react on key 1 starts")
    near.([0.8, 1, 0.8, 0.8, 0.3], sw["held"], "a key held down is not a press")
    near.([1, (1 + Math.cos(Math::PI * 0.2)) / 2, 0, 0.1, 0], sw["off"]["drive"], "off: each ends its round (2 s, 1 s, 0.5 s), then rests")
    near.([0.9, nil, nil, nil, nil], sw["off"]["halt"], "the halt while it stops (null: Infinity)")
    assert_equal [0] * 5, sw["rest"]

    r = hand["repress"]
    assert_equal 1000, r["presses"]
    assert_equal [0, 0], [r["bad"], r["jumps"]], "1,000 seeded presses: every frame as the rules say, no jumps"
    assert_operator r["rests"], :>, 100

    pa = hand["pause"]
    assert_equal ["paused", "一時停止"], pa["text"]
    assert pa["badge"]
    assert_equal({ "draws" => 1, "drive" => true, "t" => 1 }, pa["still"], "paused: the picture as it is; mouse, click, keys and a beat change nothing")
    assert_equal [0.6] + [0] * 8, pa["slid"], "only the slider moves it"
    assert_equal({ "t" => 1, "paused" => true }, pa["rebuilt"], "a new Reel while paused: at the paused moment, still paused")
    assert_in_delta 1 + 1.0 / 60, pa["next"], 1e-9,
                    "P again, the key later than the next frame's time: one frame on from where it stopped, never back"
    assert_equal({ "t" => 1.5, "drive" => [0.6, 1] + [0] * 7 }, pa["after"], "P again: on from where it stopped")
    refute pa["badgeAfter"]
    assert_equal [0.5, 1], pa["onKnob"], "on a slider, 1 still flips the switch"
    assert pa["knobPaused"], "and P still pauses"

    sl = hand["sliders"]
    assert_equal [0.3, 0.6], sl["first"]
    assert_equal [0.6, 0], sl["swapped"], "a new Reel: by name"
    assert_equal [["b", "b", "range", 1], ["c", "c", "range", 1]], sl["labels"], "the name as text and aria-label; a range 0..1"
    assert_equal [[0.3], [0.9], [0]], sl.values_at("back", "kept", "forgotten"), "gone and back; 64 gone names kept, the 65th forgets the oldest"

    st = hand["starts"]
    assert_equal [[0.5, 0], [0.5, 0]], st["alone"], "values.starts, in both windows"
    assert_equal [[0.5, 0], [0.7, 0.2]], st.values_at("opened", "changed"), "a new start: there, while nobody moved it"
    assert_equal [[0.9, 0.4], [0.9, 0], [0.9, 0]], st.values_at("moved", "without", "same"), "moved, it stays"
    assert_equal [[1], [0.9, 0.8]], st.values_at("other", "back"), "gone and back: moved or not, as it was"
    assert_equal [[0.3], [0.6]], st.values_at("forgotten", "again"), "the 65th gone name starts anew"
    assert_empty st["apart"], "a stage window shows the same"

    cu = hand["curves"]
    assert_equal 6, cu["slid"].size
    cu["slid"].each { |v, drives| near.(cu["curves"].map { Asobi::Value.along(_1, v) }, drives, "along their curves at #{v}, as Ruby reads them") }
    assert_equal [0.25, 0.5, 0.25, 1, 0.25, 0.5], cu["paused"], "paused, the slider moved: along them too"
    near.([0, 0.75, 1, 1], cu["pressed"], "1 - a press: 1 less (1 - t / 0.5)^2")

    assert_equal({ "reelOff" => { "knobs" => 1, "on" => true, "buttons" => false }, "pageOff" => { "knobs" => 0, "on" => false } }, hand["controls"],
                 "the Reel's controls: false keeps the sliders; the page's hides them")

    m = hand["meter"]
    { "mic" => [["mic", 4]], "music" => [["music", 4]], "both" => [["mic", 4], ["music", 4]],
      "none" => [["This picture doesn't listen to sound", 0]] }.each do |name, rows|
      assert_equal({ "on" => true, "rows" => rows, "off" => true }, m[name], "the meter's rows: #{name}")
    end
    assert_equal "この絵は音を聞いていません", m["ja"]
    assert_equal({ "before" => "click to listen", "afterL" => "click to listen", "afterX" => "No microphone: the picture will not hear the sound." },
                 m["hint"], "L never starts the microphone")

    assert_equal({ "takes" => [true, true, true, false, false], "paused" => false }, hand["takes"], "p is the code's when it names it")

    st = hand["stage"]
    assert_operator st["same"]["frames"], :>, 300
    assert_equal 0, st["same"]["differ"], "lead -> follow: the same t, drive and halt every frame"
    assert_equal %w[clock react sound values], st["same"]["types"]
    assert_operator st["bad"], :>=, 50
    assert_equal [st["bad"], 0], [st["dropped"], st["threw"]], "every bad message dropped"
    assert st["unchanged"]
    assert_equal [nil, nil, nil, 0], st["prototype"], "Object.prototype untouched"
    assert_equal [true] * 4, st["good"]

    l = hand["leads"]
    assert_equal({ "hiddenFirst" => false, "first" => true, "other" => false, "values" => true, "sound" => true, "react" => true,
                   "otherValues" => false, "hides" => true, "switch" => true, "byeOther" => false, "pause" => true, "bye" => true,
                   "again" => true, "afterQuiet" => false }, l["answers"], "the first visible lead; another only while it hides")
    near.([1.02, 1.04, 51.68, 77, 77, 3.72], l.values_at("t1", "t2", "t3", "t4", "t5", "t6"), "the lead's clock")
    near.([0.25, 0.02, 0.7, 0.12], l["attached"], "its slider, hover, sound and play")
    assert_equal 0, l["quiet"], "no sound for 0.5 s: 0"
    assert_in_delta 77 + 1.0 / 60, l["byeNext"], 1e-6, "bye while paused, later than the next frame's time: one frame on, never back"
    assert_equal({ "t" => 78, "drive" => [0.25, 0, 0, 0] }, l["left"], "bye: on from 77 s by itself, hovers gone, the slider kept")
    assert_operator l["closed"]["drawn"], :>=, 30, "a send that throws (a closed channel) does not stop the hand"
    assert_operator l["closed"]["tries"], :<=, 3, "and it stops sending"

    # P while the sound moves every frame (stage 5's rehearsal, row 7)
    ps = hand["pausedSound"]
    on = ps["paused"]["drive"]
    assert_equal ps["onScreen"], ps["paused"], "P: the picture as on screen, with that frame's sound (not the next frame's)"
    assert(on.values_at(0, 1, 2, 3, 4, 6, 7, 8, 9).all? { _1 > 0.01 && _1 < 0.99 }, "every value but the slider's midway at P: #{on}")
    assert_equal({ "draws" => 0, "drive" => on }, ps["still"], "paused: the sound and its beats, keys and the mouse change nothing")
    slid = on.dup.tap { _1[5] = 0.7 }
    %w[slid rebuilt back].each do |k|
      near.(slid, ps[k]["hand"], "#{k}: only the slider moved it")
      near.(slid, ps[k]["stage"], "#{k}: the stage the same")
    end
    eight = slid.dup.tap { _1[2] = _1[4] = 0 }
    near.(eight, ps["eight"]["hand"], "a new Reel of 8 bands while paused: no band heard then (there were 4)")
    near.(eight, ps["eight"]["stage"], "the stage the same")
    assert_in_delta ps["live"]["heard"], ps["live"]["hand"], 1e-9, "P again: the sound as heard now"
    assert_operator ps["same"]["frames"], :>, 150
    assert_equal 0, ps["same"]["differ"], "the stage draws what the hand draws, every frame, paused too (worst #{ps["same"]["worst"]})"

    # A beat's frame on a stage of another timeOrigin: its clock a hair under the hand's
    bf = hand["beatFrame"]
    assert_operator bf["beats"], :>, 500
    assert_equal({ "beats" => bf["beats"], "both" => bf["beats"], "differ" => 0 }, bf, "the stage shows every hit on the hand's frame")
  end

  # Stage 4 (画面効果, DESIGN.md section 16, ④ の細部) on pretend pages with
  # screen.js, its targets stand-ins that write down each draw: the strengths
  # from numbers and values, glitch's step, when the player draws again, the
  # size the effects work at, the fallback and its notice, a recording's own
  # target, the feedback forgotten, and a stage drawing what its lead draws
  # (test/web/player-check.js).
  def test_player_screen_effects_strengths_redraws_size_fallback_recording_and_stage
    fx = node_check("player-check.js", File.expand_path("../lib/asobi/web/player.js", __dir__))["screen"]
    near = ->(want, got, what) { assert_equal want.size, got.size, what; want.zip(got) { |w, g| assert_in_delta w, g, 1e-9, what } }

    v = fx["values"]
    assert_equal({ "targets" => 0, "painted" => 1, "onPaper" => true }, v["first"], "all at 0: no effects, the picture as it is")
    near.([1, 0.25, 0], v["pressed"], "crt by a key: (1 - t / 0.5)^2 at 0, 0.25, 0.5 s")
    near.([0, 0.5, 1], v["switched"], "chromatic by a switch: half a second to 1")
    assert_in_delta 0.42, v["slider"], 1e-9, "pixelated by the slider"
    assert_in_delta 600.0 / 720, v["mouse"], 1e-9, "feedback by the pointer, as a react's mouse_x"
    near.([1, 0.25, 0], v["beat"], "glitch by the mic's beat")
    assert_equal [(4.0 * 12).floor, (4.6 * 12).floor], v["steps"], "glitch's step: the latest beat's time, 12 a second"
    assert_equal [0, 6, 12, 12, 30], v["clockSteps"], "a number's: the clock's, 12 a second"
    assert_equal [["mic", 4]], v["rows"], "a beat heard by an effect brings the mic (its meter row)"
    assert_equal [true, true, true, false], v["takes"], "the effects' keys are the player's (c, C, v), others not (x)"
    assert_equal({ "under" => [0, 0, 0, 1], "side" => 600, "size" => [800, 600], "paper" => true }, v["frame"],
                 "the reel's background under it, the view's shorter side in pixels, the page's canvas filled")

    r = fx["redraw"]
    assert_equal({ "first" => 1, "then" => 60, "painted" => 61 }, r["crt"], "a still picture with crt: every frame (its band moves)")
    assert_equal({ "first" => 1, "then" => 0, "painted" => 1 }, r["crtCalm"], "crt under reduced motion: no band, drawn once")
    assert_equal({ "first" => 1, "then" => 60, "painted" => 61 }, r["glitch"], "glitch: every frame")
    assert_equal({ "first" => 1, "then" => 60, "painted" => 61 }, r["feedback"], "feedback: every frame")
    assert_equal({ "first" => 0, "then" => 0, "painted" => 1 }, r["zero"], "crt 0: no effects")
    assert_equal({ "first" => 1, "then" => 1, "painted" => 2 }, r["paused"], "P: glitch stops")
    assert_equal({ "first" => 0, "then" => 30, "painted" => 31 }, r["pausedMic"], "P: a strength from the mic keeps that frame's, the mic moving on")
    assert_equal({ "first" => 1, "then" => 2, "painted" => 3 }, r["pausedSlider"], "paused, a slider moved: drawn once more")
    assert_equal({ "first" => 0, "then" => 1, "painted" => 2 }, r["slider"], "a still picture with chromatic: drawn when its strength moves")
    assert_equal 1, r["pausedAt"]["draws"]
    assert_in_delta 0.5, r["pausedAt"]["t"][0], 1e-9, "at the paused moment"
    assert_in_delta 0.7, r["pausedAt"]["crt"], 1e-9
    near.([1, 0.75, 0.5], fx["curve"], "chromatic by a slider, along its curve")

    size = fx["size"]
    assert_equal({ "source" => [1920, 1080], "painted" => [1920, 1080], "side" => 960, "out" => true }, size["uhd"], "3840 x 2160: at 1920 x 1080")
    assert_equal [1786, 1160], size["retina"]["source"], "3024 x 1964 (a Retina screen): at 1920 x 1080's pixel count, its proportions"
    assert_operator size["retina"]["source"].inject(:*), :<=, 1920 * 1080
    assert_equal 893, size["retina"]["side"]
    assert_equal({ "source" => [1280, 720], "painted" => [1280, 720], "side" => 640, "out" => true }, size["small"], "smaller: as it is")
    assert_in_delta 1600.0 / 300 * 100, size["wide"]["side"], 1e-3, "the view shown (the stage's) for the side"

    f = fx["fallback"]
    en = "No WebGL: the picture is drawn without its screen effects."
    assert_equal({ "note" => en, "again" => "", "tried" => 36, "painted" => 72, "onPaper" => 36 }, f["failed"],
                 "a draw that fails: the picture as it is each frame, the note once")
    assert_equal({ "note" => en, "again" => "", "tried" => 0, "painted" => 36, "onPaper" => 36 }, f["noWebgl"], "no WebGL: the same, nothing painted twice")
    assert_equal "WebGL が使えないため、画面効果なしで描いています。", f["ja"]
    assert_equal({ "painted" => 1, "note" => "" }, f["noScript"], "no screen.js on the page (an old page): the picture, no note")

    rec = fx["recording"]
    assert_equal 60, rec["fps"], "a reel with effects is recorded as a moving one"
    assert_equal 61, rec["frames"], "its own target draws each frame of the video"
    assert_equal ["1080x608"], rec["sizes"], "at the recording's size"
    assert rec["notPaper"]
    assert_equal [false, true], rec["freed"], "freed when the recording stops"
    assert_equal [true, true], rec["destroyed"], "and the player's on destroy"
    assert_equal ["Recording is not available in this browser.", "このブラウザでは録画できません。"], rec["unavailable"]

    assert_includes(-249..-1, fx["reset"]["back"], "the stage's clock went a little back (ms)")
    assert_equal({ "first" => 0, "newReel" => 1, "pause" => 0, "jump" => 1, "littleBack" => 0, "secondBack" => 1 }, fx["reset"].except("back"),
                 "a new reel or a jump (a second on, over 0.25 s back): the feedback forgotten; a stage set a little back to its lead's pause keeps it")

    st = fx["stage"]
    assert_operator st["frames"], :>=, 150
    assert_equal 0, st["differ"], "the stage's strengths, step and time are the lead's"
    assert_equal 3, st["steps"]
    assert_equal %w[feedback pixelated glitch chromatic crt], st["levels"], "each effect seen on"
  end

  # 0.4.1's OSC (DESIGN.md section 17) on pretend pages: player.osc as live.html
  # hands it the receiver's messages. Only the addresses the picture declares and
  # finite numbers; values 0..1 (in: either way), on_osc's fall, turn "osc" played
  # once with its sound, was, P, a stage by its lead, the meter, the screen effects
  # (test/web/player-check.js).
  def test_player_osc_values_hits_plays_pause_stage_meter_and_screen
    o = node_check("player-check.js", File.expand_path("../lib/asobi/web/player.js", __dir__))["osc"]

    v = o["values"]
    assert_equal [0] * 7, v["rest"], "nothing has come: 0"
    assert_equal [["/bass", 0.62, 0.62], ["/bass", 2, 1], ["/bass", -1, 0], ["/bass", 0.25, 0.25], ["/bass", nil, 0.25],
                  ["/note", 63.5, 0.5], ["/note", -10, 0], ["/note", 200, 1], ["/note", 127, 1],
                  ["/fader", 0.75, 0.5], ["/fader", 1, 0], ["/fader", 0.5, 1], ["/fader", 0, 1]], v["values"],
                 "a number as it is, 0 to 1; in: 0..127; in: 1..0.5 the other way; a message without a number keeps it"
    assert_equal({ "drive" => [0.25, 1, 1, 0.25, 0.25, 0.25, 0], "played" => [] }, v["silent"],
                 "before a key or click in the player: on_osc and the plays go, no sound")
    assert_equal [1, 0.25, 0, 0], v["fall"], "on_osc: (1 - t / 0.5)^2 at 0, 0.25, 0.5, 0.6 s (a number with it too)"
    assert_equal [[0.25, 0.25, 0], [0.6, 0.6, 0], [0, 0, 0]], v["plays"], "the address's turn \"osc\" reacts play once (1 s); /snare's rest"
    assert_equal [[4, "kick"]], v["kickSounds"], "two reacts of one sound: one sound"
    assert_equal({ "drive" => [0.25, 0], "sounds" => [[6, 60]] }, v["snare"])
    assert_equal({ "drive" => [0.3, 1, 1, 0, 0, 0, 0], "sounds" => [] }, v["was"], "was: the number only, nothing starts")
    bad = v["bad"]
    assert_operator bad["count"], :>=, 35
    assert_equal({ "threw" => [], "unchanged" => true, "sounds" => 0, "prototype" => [nil, nil, nil, 0] }, bad.except("count"),
                 "other addresses, other cases, numbers that are no finite number, __proto__: dropped, nothing changed")
    assert_equal({ "kept" => [0.3, 1, 1, 0.36, 0.2, 0.2, 0], "renamed" => [0.3, 1, 1, 0.16, 0, 0.3, 0] }, v["newReel"],
                 "a new Reel: the numbers by address; a play goes on unless its react's address changed")

    # Until 0.5.3 an address that went away and came back had its old number here, and 0 in a window opened then.
    g = o["gone"]
    here = { "row" => "● /x 0.87", "next" => [0.5, 1] }
    assert_equal({ "shown" => [[0.87, 0.81]], **here }, g["used"], "a save that still uses the address: its number, and the hit goes on")
    %w[mistake held first].each { assert_equal({ "shown" => [[0.87, 0.81]] * 2, **here }, g[_1], "#{_1}: a mistake and a first look change nothing") }
    assert_equal({ "shown" => [[0], [0, 0]], "row" => "○ /x", "next" => [0.5, 1] }, g["back"], "gone and back: from 0, until the next message")
    assert_equal [0, 0], g["svg"], "gone with an SVG reel too"

    pa = o["pause"]
    assert_equal({ "draws" => 0, "sounds" => 0 }, pa["hit"], "paused: on_osc and the plays start nothing")
    assert_equal({ "draws" => 1, "t" => 1, "drive" => [0.7, 0.25, 0, 0, 0, 0, 0] }, pa["moved"], "paused: by(:osc) moves it, drawn at the paused moment")
    assert_equal 1, pa["same"], "the same number again: not drawn again"
    assert_equal({ "t" => 1.3, "drive" => [0.7, 0.25, 0, 0, 0, 0, 0] }, pa["after"], "P again: what came while paused never started")
    assert_equal 0, pa["sounds"]

    st = o["stage"]
    assert_operator st["same"]["frames"], :>=, 140
    assert_equal({ "differ" => 0, "worst" => 0, "types" => %w[clock react values] }, st["same"].except("frames"),
                 "a stage: its own numbers and on_osc, its lead's plays (react), the same every frame")
    assert_in_delta 0.966944444, st["own"]["stage"][3], 1e-6, "a /kick only the stage heard: its on_osc"
    assert_equal 0, st["own"]["hand"][3]
    assert_equal st["own"]["hand"][4..], st["own"]["stage"][4..], "but no play of its own while it follows"
    assert_in_delta 1.0 / 120, st["own"]["alone"][4], 1e-6, "a stage on its own plays them itself"
    assert_operator st["alonePlayed"], :>, 60
    assert_equal [[0.25, 0.25], [0.5, 0.5], [0.25, 0.25]], st["hidden"], "its lead hidden: it plays them itself, and once when the lead tells of the same"

    m = o["meter"]
    rows = ->(head, kinds) { [[head, 0]] + kinds.map { [_1, 0] } } # OSC's rows only: no "doesn't listen to sound" above them
    assert_equal rows.("OSC comes in through the live view: asobi FILE.rb", ["○ /bass", "○ /note", "○ /fader", "○ /kick", "○ /snare"]), m["first"]
    assert_equal rows.("OSC 4568", ["● /bass 0.63", "● /note 100", "○ /fader", "● /kick", "○ /snare"]), m["lit"],
                 "the port; each address: a lamp for 150 ms and its last number (2 decimals at most)"
    assert_equal rows.("OSC 4568", ["○ /bass 0.63", "○ /note 100", "○ /fader", "○ /kick", "○ /snare"]), m["after"]
    assert_equal "OSC はライブ表示(asobi ファイル.rb)で受けます", m["ja"]
    assert_equal [["mic", 4], ["OSC comes in through the live view: asobi FILE.rb", 0], ["○ /x", 0]], m["mic"]
    assert_equal [["This picture doesn't listen to sound", 0]], m["none"], "no OSC in the picture: no rows"

    assert_equal({ "tries" => ["ok"] * 7, "drive" => [0] }, o["none"], "no reel, an SVG reel, no OSC, destroyed: nothing, no error")

    sc = o["screen"]
    assert_equal 0, sc["first"]
    assert_equal [1, 0.25, 0], sc["glitch"], "glitch: on_osc falls as a press does"
    assert_equal 0.5, sc["crt"], "crt: in: 0..127"
    assert_equal [12, 13, 15], sc["steps"], "glitch's pattern by the clock (12 a second), as when_pressed's"
    assert_equal 0, sc["hitPaused"]
    assert_equal [[1.25, 1, 0.25]], sc["paused"], "paused: a number drawn again at that moment, the glitch as it was"

    o["live"].each do |where, l|
      assert_equal 1, l["sources"].size, where
      assert_match %r{\A/events\?w=[0-9a-z]{1,32}\z}, l["sources"].first, "#{where}: the window's name, for what it sends"
      assert_equal({ "listeners" => ["osc"], "osc" => 1, "tries" => ["ok"] * 11, "played" => 0, "protoKeys" => ["__proto__"] },
                   l.slice("listeners", "osc", "tries", "played", "protoKeys"),
                   "live.html (#{where}): one listener for osc; not JSON, no player yet, a player that throws: nothing thrown, nothing played")
      assert_equal [{ "on" => 4568 }, { "a" => "/bass", "v" => 0.62 }, { "a" => "/kick" }, { "a" => "/bass", "v" => 0.62, "was" => 1 }, nil,
                    { "__proto__" => { "a" => "/kick" } }], l["calls"], "#{where}: what JSON.parse gives, to player.osc (which checks it)"
    end
  end

  def test_player_a_button_that_was_clicked_keeps_no_keys
    assert_equal [false, false, true], node_check("player-check.js", File.expand_path("../lib/asobi/web/player.js", __dir__))["focus"],
                 "Space after ● Record is the picture's; to a button pressed by a key it is the button's"
  end

  # The microphone on a pretend page (test/web/player-check.js).
  def test_player_a_microphone_refused_late_leaves_the_song_of_the_next_picture
    state, song, played = node_check("player-check.js", File.expand_path("../lib/asobi/web/player.js", __dir__))["mic"]["refused"]
    assert_equal ["refused", "aaaa", false], [state, song&.fetch("id"), song&.fetch("playing")]
    assert_equal ["aaaa", true], played&.values_at("id", "playing"), "a click starts it"
  end

  def test_player_the_microphone_closes_30_s_after_the_last_picture_that_used_it_whatever_is_saved_meanwhile
    saves = node_check("player-check.js", File.expand_path("../lib/asobi/web/player.js", __dir__))["mic"]["saves"]
    assert_equal [["on", 0]] * 3 + [["off", 1]] * 2, saves["seen"], "a still picture from the 1st second on, saved every 10 s"
    assert_equal ["on", nil], saves["again"], "used again: open, and no timer"
  end

  # 0.5.0's OSC out (DESIGN.md section 18) on pretend pages: what the player gives
  # its option send (each frame, and as a reaction starts), the meter's rows, and
  # live.html's POST /send of it (test/web/player-check.js). What Ruby then sends:
  # test/live_send_test.rb.
  def test_player_and_live_html_tell_what_a_picture_sends
    s = node_check("player-check.js", File.expand_path("../lib/asobi/web/player.js", __dir__))["sends"]

    pl = s["player"]
    assert_equal [0, 1], pl.values_at("before", "first"), "from the picture's first frame on"
    assert_equal({ "rows" => [[0, 0, 0], [1], [2, 0], [3], [4], [5], [6], [7, 0, 0]], "c" => 0.02, "still" => false }, pl["state"],
                 "all that it sends, with its values as they are; the page's clock")
    assert_equal [0.04, 0.06], pl["frames"], "each frame"
    assert_equal [[0, 0.25, 1.0 / 60]], pl["click"], "a click: once, with the pointer where it is, though it had not moved there"
    assert_equal [[1]], pl["hover"], "once as the pointer comes over it"
    assert_equal [[2, 0.25]], pl["key"], "a key two of whose reacts send it: once; held down: no more"
    assert_equal [[[3]], []], pl.values_at("on", "off"), "a switch: as it goes on"
    assert_equal [[[3]], []], pl["pad"], "a pad too"
    assert_equal [[[4]], [[5]]], pl.values_at("beat", "heard"), "a beat; a message over OSC, once for its two reacts"
    assert_equal [[7, 0.25, 0.5], false], [pl["changed"]["rows"].last, pl["changed"]["still"]], "a slider and a number from OSC (in: 0..10)"
    assert_equal 0, pl["pausedHits"], "paused: keys and OSC start nothing"
    assert_equal [[7, 1, 1], 1.14, true], [pl["paused"]["rows"].last, *pl["paused"].values_at("c", "still")], "but a slider moves; the clock stands"
    assert_equal [1.16, false], pl["again"].values_at("c", "still"), "and goes on from there"
    assert_equal [0, true, 0], pl["quiet"], "a picture that sends nothing, one that does, an SVG reel"
    # Until 0.5.3 a part before the one that shows the key's value sent the value as it was before the key.
    order = s["order"]
    %w[alone after before].each { assert_equal [[[0, 1]]] * 2, order[_1]["twice"], "when_pressed's value sent as the key plays: 1 (#{_1})" }
    assert_equal [[[1, 1, 0], [0, 1]], [[0, 1]]], order["all"]["twice"], "each address once, a switch's only as it goes on"
    assert_equal [0.25, 0, 1, 0, 0.25], order["all"]["drive"], "the switch off ends its round, the rest start"
    order.each { |name, o| assert_equal [[], []], o.values_at("held", "paused"), "#{name}: held down, or paused: nothing" }
    assert_equal [0.04, 0.02, 0.04, 0.04, 0.04], s["nowhere"].first(5).map { _1.round(9) }, "no option send (the playground, a saved page): it only plays"
    assert_equal({ "hits" => 0, "told" => true }, s["follows"], "a stage that follows: how it stands, no reaction of its own")

    m = s["meter"]
    assert_equal ["OSC goes out from the live view: asobi FILE.rb", "/a", "/b"], m["before"], "where to is not known (or this is no live view); each address once"
    assert_equal ["OSC → 127.0.0.1:4560", "/a", "/b"], m["after"]
    assert_equal ["OSC はライブ表示(asobi ファイル.rb)から送ります", "/a", "/b"], m["ja"]
    assert_equal ["This picture doesn't listen to sound"], m["none"], "a picture that sends nothing: no rows"
    assert_equal ["mic", "OSC comes in through the live view: asobi FILE.rb", "○ /in", "OSC → 127.0.0.1:4560", "/a", "/b"], m["both"]

    s.slice("live", "stage").each do |name, l|
      here = { "w" => l["w"], "stage" => name == "stage" }
      assert_equal [{ "url" => "/send", "method" => "POST", "keepalive" => true, "headers" => { "Content-Type" => "application/json" } }], l["requests"], name
      assert_equal [{ "at" => 0, **here, "used" => true, "clock" => [1, 1e12, false], "sends" => [[0], [1, 0.5]] }], l["first"], "#{name}: at once"
      assert_empty l["soon"], "#{name}: then not for 33 ms"
      assert_equal [{ "at" => 33, **here, "used" => true, "reel" => "3", "clock" => [1.033, 1e12 + 33, false], "sends" => [[0], [1, 0.5]] }], l["reel"],
                   "#{name}: with the number of the reel it shows"
      times, values = l["moving"].transpose
      assert_operator times.each_cons(2).map { |a, b| b - a }.min, :>=, 33, "#{name}: 30 times a second at most"
      assert_equal values.sort, values
      assert_operator values.count { _1 < 1 }, :>=, 25, "#{name}: while it moves"
      assert_equal [1, 1, 1, 1], values.last(4), "#{name}: the last value, however the frames fall"
      assert(times.last(4).each_cons(2).all? { |a, b| (1000..1017).cover?(b - a) }, "#{name}: then once a second (#{times.last(4)})")
      hit = { **here, "used" => true, "reel" => "3", "clock" => [4, 1e12 + l["hits"][0]["at"], false], "hit" => 0 }
      assert_equal([0.1, 0.2].map { { **hit, "sends" => [[0, _1], [1, 1]] } }, l["hits"].map { _1.except("at") }, "#{name}: each reaction, at once")
      assert_equal [[false, false], [false, true]], l["told"].map { [_1["used"], _1["clock"][2]] }, "#{name}: as it loses the focus, as it stands"
      assert_equal 1, l["back"], "#{name}: also when the computer's clock was put back"
      assert_equal %w[3 3], l["kept"], "#{name}: a reel the player did not take is not the one it shows; no answer, no error"
    end
    assert_equal [{ "events" => ["/events?w="], "tells" => false, "played" => 1 }] * 2, s["framed"], "in another page's frame: it plays, and tells nothing"
  end

  # ---- the site's song (play "beat.wav") -----------------------------------------

  # A copy of the fixtures with one more word whose example is +code+, built
  # into a scratch folder; yields the output folder.
  def build_with(code)
    Dir.mktmpdir do |dir|
      data = File.join(dir, "data")
      FileUtils.cp_r(FIXTURES, data)
      entry = "\n- word: tune\n  group: react\n  signature: \"tune\"\n  summary: { en: \"A tune.\", ja: \"曲。\" }\n" \
              "  examples:\n    - code: |\n" + code.lines.map { "        #{_1}" }.join
      edit(File.join(data, "words.yml")) { _1 + entry }
      out = File.join(dir, "out")
      AsobiSite::Builder.new(data:, out:, log: nil).build
      yield out
    end
  end

  def reel_in(out, code)
    js = File.read(File.join(out, "reels", "#{AsobiSite.code_key(code)}.js"), encoding: "UTF-8")
    JSON.parse(js[/\AasobiReel\("r\h{8}", (.*)\);\n\z/m, 1])
  end

  # The site ships beat.wav, and an example that plays it plays the site's own
  # copy: a URL from the site's root, never "/song/ID" (only the live view has
  # that) and never a data URI (every page would carry the whole file).
  def test_an_example_plays_the_song_the_site_ships
    song = File.expand_path("../examples/reactions/beat.wav", __dir__)
    code = "play \"beat.wav\", volume: 0.5\nshow circle(9).colored(:teal).pulse.when_clicked.sounding(:pop)\n"
    build_with(code) do |out|
      assert_equal File.binread(song), File.binread(File.join(out, "assets", "beat.wav"))
      reel = reel_in(out, code)
      assert_equal({ "id" => Digest::SHA256.file(song).hexdigest[0, 12], "src" => "assets/beat.wav", "volume" => 0.5 }, reel["song"])
      assert_equal "canvas", reel["asobi"]

      # a picture that reacts gets a player on the page, though it has one frame
      %w[reference.html ja/reference.html].each do |page|
        html = File.read(File.join(out, page), encoding: "UTF-8")
        shot = html[/<div class="pic"[^>]*data-reel="#{AsobiSite.code_key(code)}"[^>]*>.*?<p class="readout"[^>]*>.*?<\/p>/m]
        assert shot, "#{page}: the reacting picture must be live"
        assert_includes shot, page.start_with?("ja") ? "反応する" : "reacts"
      end
      # the playground offers the same file, with the same id
      bundle = read_part("asobi.rb", out)
      assert_includes bundle, %("beat.wav" => Song.new(path: "beat.wav", id: "#{Digest::SHA256.file(song).hexdigest[0, 12]}", src: "assets/beat.wav"))
      # and the reel keeps that src: the pages hand the player a function that
      # puts their own root in front of it (test_pages_mount_players_with_the_song_and_the_pictures_through_the_page)
      assert_match(/cfg\.assets \+ src\.slice\(7\)/, read_part("files.js", out))
    end
  end

  def test_an_example_with_any_other_song_fails_the_build
    other = File.join(Dir.mktmpdir, "other.wav")
    File.binwrite(other, "RIFF not the site's song".b)
    message = build_error do |data|
      edit(File.join(data, "words.yml")) { _1.sub("show ring.colored(:teal)", "play #{other.dump}\n        show ring.colored(:teal)") }
    end
    assert_includes message, "words.yml, ring, example 1: the site has only one song"
  ensure
    FileUtils.rm_rf(File.dirname(other))
  end

  # image finds the two the site ships, as assets/<name>; any other stops the build.
  def test_an_example_shows_only_the_pictures_the_site_ships
    snippet = AsobiSite::Snippet.new(code: "", file: "words.yml", entry: "image, example 1", label: "image")
    builder = AsobiSite::Builder.new(data: FIXTURES, out: Dir.mktmpdir, log: nil)
    logo, marbles = AsobiSite.images.values_at("logo.svg", "marbles.jpg")
    reel = { "asobi" => "canvas", "images" => [logo, marbles].map { |file| { "id" => file.id, "src" => "/image/#{file.id}" } }, "scene" => ["draw", 0, 0] }
    shipped = builder.send(:site_images, reel, snippet)
    assert_equal [{ "id" => logo.id, "src" => "assets/logo.svg" }, { "id" => marbles.id, "src" => "assets/marbles.jpg" }], shipped["images"]
    assert_equal reel.except("images"), shipped.except("images")
    [logo, marbles].each { assert_equal _1.data, File.binread(File.join(@out, _1.src)), "#{_1.src}: the copy asobi makes, whose size and way round the reels go by" }
    other = reel.merge("images" => [{ "id" => "0123456789ab", "src" => "/image/0123456789ab" }])
    error = assert_raises(AsobiSite::BuildError) { builder.send(:site_images, other, snippet) }
    assert_equal 'words.yml, image, example 1: the site has only two pictures; use image "marbles.jpg" or image "logo.svg"', error.message

    { %(show image("cat.jpg", 40)) => 'The site has only two pictures; use image "marbles.jpg" or image "logo.svg"',
      %(show image("marbles.jpg", 40), renderer: :svg) => "the playground does not draw image with renderer: :svg; leave renderer: :svg out" }.each do |code, words|
      message = build_error { |data| edit(File.join(data, "words.yml")) { _1.sub("show ring.colored(:teal)", code) } }
      assert_includes message, "ring, example 1", code
      assert_includes message, words, code
    end
  end

  # A heavy motion is drawn again at a lower fps, with everything show and
  # play asked for (controls: false, the song), not only the picture.
  def test_lighter_keeps_what_show_and_play_asked_for
    builder = AsobiSite::Builder.new(data: FIXTURES, out: Dir.mktmpdir, log: nil)
    code = "play \"beat.wav\"\nshow star.spin(every: 1), on: :black, paper: [100, 80], grain: 0.2, controls: false\n"
    # SVG reels, as Builder#build has them until stage 6
    whole = with_renderer(:svg) do
      Dir.mktmpdir do |dir|
        FileUtils.cp(File.expand_path("../examples/reactions/beat.wav", __dir__), dir)
        Dir.chdir(dir) { Asobi::Sketch.run(code, name: "heavy.rb") }
      end
    end
    assert_nil whole["error"]
    heavy = whole.merge("frames" => ["x" * AsobiSite::REEL_BUDGET] + whole["frames"].drop(1))
    snippet = AsobiSite::Snippet.new(code:, file: "words.yml", entry: "heavy, example 1", label: "heavy")
    light = with_renderer(:svg) { builder.send(:lighter, heavy, code, snippet) }
    assert_operator light["frames"].size, :<, whole["frames"].size, "fewer frames"
    assert_equal whole.slice("view", "background", "controls", "song", "code"), light.slice("view", "background", "controls", "song", "code")
    assert_equal false, light["controls"]
    assert light["song"], "the song stays"
    assert_includes light["frames"].first, "feTurbulence", "the grain stays"
    assert_equal "assets/beat.wav", builder.send(:site_song, light, snippet)["song"]["src"]
  ensure
    Asobi::Sketch.forget
  end

  # A Canvas reel has no frame rate to lower: one heavier than REEL_BUDGET
  # stops the build with a sentence that names it; a lighter one is kept as
  # it is.
  def test_a_canvas_reel_over_the_budget_stops_the_build
    code = "show star.spin(every: 1)\n"
    reel = Asobi::Sketch.run(code, name: "heavy.rb")
    assert_equal "canvas", reel["asobi"]
    builder = AsobiSite::Builder.new(data: FIXTURES, out: File.join(Dir.tmpdir, "asobi-unused"), log: nil)
    snippet = AsobiSite::Snippet.new(code:, file: "words.yml", entry: "heavy, example 1", label: "heavy")
    assert_same reel, builder.send(:lighter, reel, code, snippet)
    heavy = reel.merge("code" => "x" * AsobiSite::REEL_BUDGET)
    error = assert_raises(AsobiSite::BuildError) { builder.send(:lighter, heavy, code, snippet) }
    assert_includes error.message, "words.yml, heavy, example 1: its reel is 1500 kB, more than the 1500 kB one picture may add to a page."
    assert_empty builder.warnings.to_a, "nothing thinned"
  ensure
    Asobi::Sketch.forget
  end

  # ---- the build refuses to lie --------------------------------------------------

  def test_a_broken_example_fails_the_build_and_names_it
    message = build_error do |data|
      edit(File.join(data, "words.yml")) { _1.sub("show ring.colored(:teal)", "show ring.colored(:tael)") }
      edit(File.join(data, "examples.yml")) { _1.sub("show flower.spin(every: 8)", "show flowr.spin(every: 8)") }
    end
    assert_includes message, "3 example(s) do not run" # the ring, the flower, and the flower with its change to try
    assert_includes message, "words.yml, ring, example 1"
    assert_includes message, "show ring.colored(:tael)"
    assert_includes message, "tael"
    assert_includes message, "examples.yml, flower"
    assert_includes message, "flowr"
  end

  def test_an_unknown_group_fails_with_file_and_entry
    message = build_error do |data|
      edit(File.join(data, "words.yml")) { _1.sub("group: combine", "group: mixing") }
    end
    assert_includes message, "words.yml, entry 3 (+): unknown group \"mixing\""
    assert_includes message, "shapes, combine"
  end

  def test_a_missing_required_key_fails_with_file_and_entry
    message = build_error do |data|
      edit(File.join(data, "words.yml")) { _1.sub(%(  signature: "ring(radius: 20, thickness: 4)"\n), "") }
      edit(File.join(data, "guide.yml")) { _1.sub(%(  title: { en: "Make it move", ja: "動かす" }\n), "") }
      edit(File.join(data, "home.yml")) { _1.sub(/^install:.*\n/, "") }
      edit(File.join(data, "examples.yml")) { _1.sub(%(ja: "扇に並べた花びら。"), %(fr: "x")) }
    end
    assert_includes message, %(words.yml, entry 2 (ring): missing required key "signature")
    assert_includes message, %(guide.yml, entry 2 (motion): missing required key "title")
    assert_includes message, %(home.yml: missing required key "install")
    refute_includes message, "flower" # an optional text with one language is fine
  end

  def test_a_required_text_needs_both_languages_and_links_must_exist
    message = build_error do |data|
      edit(File.join(data, "words.yml")) do
        _1.sub(%(summary: { en: "A filled circle.", ja: "塗りつぶした丸。" }), %(summary: { en: "A filled circle." }))
          .sub("see: [ring, spin]", "see: [ring, spinn]")
      end
    end
    assert_includes message, %(words.yml, entry 1 (circle), summary: missing "ja")
    assert_includes message, %("circle" says see: spinn, but there is no word "spinn")
  end

  def test_will_not_wipe_a_directory_it_did_not_make
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "precious.txt"), "keep me")
      assert_raises(AsobiSite::BuildError) { AsobiSite::Builder.new(data: FIXTURES, out: dir, log: nil).build }
      assert File.file?(File.join(dir, "precious.txt"))
    end
  end

  # ---- SEO, AIO, and structured data ------------------------------------------

  def test_seo_metadata_hreflang_and_json_ld_on_every_page
    %w[en ja].each do |lang|
      directory = lang == "en" ? "" : "ja/"
      titles = PAGES.map do |page|
        html = read("#{directory}#{page}.html")
        title = html[%r{<title>([^<]+)</title>}, 1]
        desc = html[%r{<meta name="description" content="([^"]+)">}, 1]
        assert title && !title.empty?, "#{directory}#{page}.html: missing title"
        assert desc && !desc.empty?, "#{directory}#{page}.html: missing description"
        url = "https://asobi.myura.me/#{page unless page == "index"}"
        assert_includes html, %(<link rel="alternate" hreflang="x-default" href="#{url}">)
        assert_includes html, %(<meta property="og:title" content=")
        assert_includes html, %(<meta property="og:description" content=")
        assert_includes html, %(<meta name="twitter:card" content="summary_large_image">)
        assert_includes html, %(<link rel="alternate" type="text/markdown" title="llms.txt")

        ld = html[%r{<script type="application/ld\+json">(.*?)</script>}m, 1]
        assert ld, "#{directory}#{page}.html: missing JSON-LD"
        graph = JSON.parse(ld).fetch("@graph")
        types = graph.flat_map { Array(_1["@type"]) }
        assert_includes types, "WebSite"
        if page == "index"
          assert_includes types, "SoftwareApplication"
          assert_includes types, "SoftwareSourceCode"
          refute_includes types, "VideoObject" # the fixture has no films; with films: see the home page test
          software = graph.find { Array(_1["@type"]).include?("SoftwareApplication") }
          assert_equal %w[https://github.com/Hayato1031/asobi https://rubygems.org/gems/asobi], software["sameAs"]
          assert_equal %w[myura みゅーら], software.dig("author", "alternateName")
          assert_includes software["keywords"], "generative art"
          assert_includes software["keywords"], "zero dependencies"
          requirement = Gem::Specification.load(File.expand_path("../asobi.gemspec", __dir__)).required_ruby_version
          assert_equal "Ruby #{requirement}", software["softwareRequirements"]
          # the JSON-LD says "Ruby >= 3.2": the same words as the gemspec's requirement
        else
          assert_includes types, "BreadcrumbList"
          author = graph.filter_map { _1["author"] }.first
          next title unless author

          assert_equal "Hayato1031", author["name"], "#{directory}#{page}"
          assert_equal "https://github.com/Hayato1031", author["url"]
          assert_equal %w[myura みゅーら], author["alternateName"]
          assert_equal %w[https://github.com/Hayato1031 https://x.com/lit_myura https://rubygems.org/profiles/Myura], author["sameAs"]
        end
        title
      end
      assert_equal PAGES.size, titles.uniq.size, "#{lang}: duplicate page titles"
    end
  end

  def test_sitemap_alternates_llms_files_and_doc_navigation
    sitemap = read("sitemap.xml")
    assert_includes sitemap, 'xmlns:xhtml="http://www.w3.org/1999/xhtml"'
    assert_includes sitemap, '<xhtml:link rel="alternate" hreflang="x-default" href="https://asobi.myura.me/"/>'

    robots = read("robots.txt")
    assert_includes robots, "llms.txt"

    llms = read("llms.txt")
    assert_includes llms, "# asobi"
    assert_includes llms, "Object to Art. Art to Object."
    assert_includes llms, "## Vocabulary Index"
    assert_includes llms, "`circle`"
    assert_includes llms, "`ring`"

    llms_full = read("llms-full.txt")
    assert_includes llms_full, "## Getting Started Guide"
    assert_includes llms_full, "## Complete Reference"
    assert_includes llms_full, "## Examples Gallery"

    ref = read("reference.html")
    assert_includes ref, 'class="group-jump"'
    assert_includes ref, 'class="group-lead"'
    assert_includes read("guide.html"), 'class="doc-next"'
  end

  def test_agent_readiness_manifests_markdown_mirrors_and_webmcp
    robots = read("robots.txt")
    assert_includes robots, "Content-Signal: ai-train=yes, search=yes, ai-input=yes"

    PAGES.each do |page|
      %w[en ja].each do |lang|
        dir = lang == "en" ? "" : "ja/"
        html = read("#{dir}#{page}.html")
        assert_includes html, %(<link rel="alternate" type="text/markdown" href="#{File.basename(page)}.md">)
        assert_includes html, 'rel="api-catalog"'
        assert_includes html, 'rel="agent-skills"'
        assert_includes html, 'rel="service-doc"'

        md = read("#{dir}#{page}.md")
        assert md.lines.size > 3, "#{dir}#{page}.md should not be empty"
      end
    end

    skill_md = read(".well-known/agent-skills/asobi/SKILL.md")
    assert_includes skill_md, "name: asobi"
    assert_includes skill_md, "gem install asobi"

    skills_index = JSON.parse(read(".well-known/agent-skills/index.json"))
    assert_equal "https://schemas.agentskills.io/discovery/0.2.0/schema.json", skills_index["$schema"]
    skill_entry = skills_index.fetch("skills").first
    assert_equal "asobi", skill_entry["name"]
    assert_equal "skill-md", skill_entry["type"]
    assert_equal "sha256:#{Digest::SHA256.hexdigest(skill_md)}", skill_entry["digest"]

    ard = JSON.parse(read(".well-known/ai-catalog.json"))
    assert_equal "1.0", ard["specVersion"]
    assert(ard.fetch("entries").all? { _1["identifier"].start_with?("urn:air:asobi.myura.me:") && !_1["representativeQueries"].empty? })

    api_catalog = JSON.parse(read(".well-known/api-catalog"))
    assert_equal "https://asobi.myura.me/", api_catalog.fetch("linkset").first["anchor"]

    poppy = JSON.parse(read(".well-known/poppy.json"))
    assert_equal "0.1", poppy["protocol_version"]
    assert_equal "asobi.myura.me", poppy.dig("organization", "domain")

    headers = read("_headers")
    assert_includes headers, "Link:"
    assert_includes headers, "application/linkset+json"

    site_js = read_part("site.js")
    assert_includes site_js, "registerTool"
    assert_includes site_js, "asobi_lookup_word"

    play_js = read_part("playground.js")
    assert_includes play_js, "asobi_run_code"
  end

  def test_optional_home_cycle_comparison_and_faq_sections
    Dir.mktmpdir do |dir|
      data = File.join(dir, "data")
      out = File.join(dir, "out")
      FileUtils.cp_r(FIXTURES, data)
      extra = <<~YAML

        lead:
          en: "Objects become art."
          ja: "オブジェクトが絵になる。"
        cycle:
          sides:
            - label: "01 / Object -> Art"
              title: { en: "Object -> Art", ja: "Object -> Art" }
              text: { en: "Array to circles.", ja: "配列を円にする。" }
              code: "show [10, 16].to_art"
          conversions:
            - kind: { en: "Numbers", ja: "数値" }
              result: { en: "Turns into a circle.", ja: "円になる。" }
              code: "show 20.to_art"
        comparison:
          rows:
            - aspect: { en: "Model", ja: "モデル" }
              asobi: { en: "Immutable `Asobi::Art`", ja: "不変の `Asobi::Art`" }
              canvas: { en: "Mutable canvas", ja: "可変キャンバス" }
        faq:
          - q: { en: "What is Object to Art?", ja: "Object to Art とは？" }
            a: { en: "Turning values into art.", ja: "値を絵に変えること。" }
        films:
          - id: play
            title: Play
            version: "0.2"
            seconds: 60
            size: [1280, 720]
            date: "2026-11-23"
            description: { en: "A song moves the pictures.", ja: "曲が絵を動かす。" }
          - id: your-objects
            title: Your Objects
            version: "0.1"
            seconds: 32
            size: [1920, 1080]
            date: "2026-11-11"
            first: true
            description: { en: "Numbers become circles.", ja: "数字が円になる。" }
        press:
          - name: "Example Weekly #1"
            url: "https://example.com/weekly/1"
            date: { en: "Nov 19, 2026", ja: "2026年11月19日" }
            quote: "A bit like a sketchbook."
            translation: { ja: "スケッチブックみたい。" }
          - name: "Older Blog"
            url: "https://example.com/blog/older"
            date: { en: "Nov 12, 2026", ja: "2026年11月12日" }
        articles:
          - name: "なぜ絵を値にしたか"
            site: Qiita
            url: "https://example.com/ja-article"
            date: { en: "Nov 24, 2026", ja: "2026年11月24日" }
            lang: ja
          - name: "Pictures as values"
            site: Dev
            url: "https://example.com/en-article"
            date: { en: "Nov 20, 2026", ja: "2026年11月20日" }
            lang: en
      YAML
      edit(File.join(data, "home.yml")) { _1 + extra }
      AsobiSite::Builder.new(data:, out:, log: nil).build

      %w[index.html ja/index.html].each do |file|
        html = read(file)
        refute_includes html, 'id="object-to-art"' # fixture base omits optional sections
        rendered = File.read(File.join(out, file), encoding: "UTF-8")
        assert_includes rendered, 'id="object-to-art"'
        assert_includes rendered, 'id="compare"'
        assert_includes rendered, 'id="faq"'
        assert_includes rendered, 'class="compare-table"'
        # The films: the one marked first stands alone; under it, one tab per version, the newest in view.
        assert_match(%r{<section class="band film" id="film".*?<h2 id="film-title" lang="en">Your Objects</h2>.*?assets/your-objects\.mp4.*?</section>\s*<section class="band films" id="films"}m, rendered)
        assert_match(/role="tablist".*?id="film-tab-play"[^>]*aria-selected="true".*?id="film-tab-your-objects"[^>]*aria-selected="false"/m, rendered,
                     "#{file}: Play is in view, Your Objects is a tab away")
        refute_includes rendered, "film-new"
        assert_match(%r{id="film-play" role="tabpanel".*?assets/play\.mp4.*?id="film-your-objects" role="tabpanel".*?assets/your-objects\.mp4}m, rendered)
        assert_includes rendered, file.start_with?("ja") ? "紹介映像 · 60秒 · 音楽あり" : "Short film · 60 seconds · Music"
        refute_includes rendered, 'href="#film"', "the film is right under the stage"
        # Where asobi was featured: the quote in its own language, right under the film.
        assert_match(%r{id="films".*?</section>\s*<section class="band press-band" id="press".*?id="beliefs-title"}m, rendered, "#{file}: press sits between the films and the beliefs")
        assert_includes rendered, %(<blockquote cite="https://example.com/weekly/1" lang="en"><p>A bit like a sketchbook.</p></blockquote>)
        assert_includes rendered, %(<a href="https://example.com/weekly/1">Example Weekly #1)
        if file.start_with?("ja/")
          assert_includes rendered, %(<p class="press-translation">スケッチブックみたい。</p>)
          assert_includes rendered, "2026年11月19日"
        else
          refute_includes rendered, "press-translation", "no translation on the page in the quote's own language"
          assert_includes rendered, "Nov 19, 2026"
        end
        refute_match(%r{<div class="stage-copy">(?:(?!</div>).)*press}m, rendered, "#{file}: not on the stage")
        # What the author wrote: a list right under the press, plain links
        # (search engines follow them), the language said where it differs.
        refute_includes html, 'id="articles"' # fixture base has none
        assert_match(%r{id="press".*?</section>\s*<section class="band press-band articles-band" id="articles".*?id="beliefs-title"}m, rendered)
        ja_page = file.start_with?("ja/")
        assert_includes rendered, %(<a href="https://example.com/ja-article" hreflang="ja"#{ja_page ? "" : ' lang="ja"'}>なぜ絵を値にしたか<span aria-hidden="true"> ↗</span></a> <span class="press-site">Qiita#{ja_page ? "" : " · in Japanese"}</span>)
        assert_includes rendered, %(<a href="https://example.com/en-article" hreflang="en"#{ja_page ? ' lang="en"' : ""}>Pictures as values<span aria-hidden="true"> ↗</span></a> <span class="press-site">Dev#{ja_page ? " · 英語" : ""}</span>)
        assert_includes rendered, ja_page ? "作者が書いた記事" : "Written by the author"
        refute_match(/<a[^>]*example\.com\/(?:ja|en)-article[^>]*nofollow/, rendered)
        md = File.read(File.join(out, file.sub(".html", ".md")), encoding: "UTF-8")
        assert_includes md, ja_page ? "- 2026年11月24日 · Qiita: [なぜ絵を値にしたか](https://example.com/ja-article)\n" : "- Nov 24, 2026 · Qiita: [なぜ絵を値にしたか](https://example.com/ja-article) (in Japanese)\n"
        # Only the first one is a large quote; the rest is a list under it.
        assert_equal 1, rendered.scan("<blockquote").size
        older_date = file.start_with?("ja/") ? "2026年11月12日" : "Nov 12, 2026"
        assert_match(%r{<div class="press-more">.*?<li><span class="press-date">#{older_date}</span><a href="https://example\.com/blog/older">Older Blog}m, rendered)
        ld =rendered[%r{<script type="application/ld\+json">(.*?)</script>}m, 1]
        faq_schema = JSON.parse(ld).fetch("@graph").find { _1["@type"] == "FAQPage" }
        videos = JSON.parse(ld).fetch("@graph").select { _1["@type"] == "VideoObject" }
        assert_equal ["Play — asobi", "Your Objects — asobi"], videos.map { _1["name"] }, "#{file}: both films in the structured data"
        assert_equal "PT60S", videos.first["duration"]
        assert faq_schema, "#{file}: missing FAQPage JSON-LD"
        q_text = file.start_with?("ja/") ? "Object to Art とは？" : "What is Object to Art?"
        assert_equal [q_text], faq_schema.fetch("mainEntity").map { _1["name"] }
      end
      assert_includes File.read(File.join(out, "llms-full.txt"), encoding: "UTF-8"), "## Frequently Asked Questions"
      llms = File.read(File.join(out, "llms.txt"), encoding: "UTF-8")
      assert_includes llms, "- Article (Japanese, Qiita): なぜ絵を値にしたか — https://example.com/ja-article\n"
      assert_includes llms, "- Article (English, Dev): Pictures as values — https://example.com/en-article\n"
      refute_includes read("llms.txt"), "- Article ("

      edit(File.join(data, "home.yml")) { _1.sub(%(url: "https://example.com/en-article"), %(url: "http://example.com/en-article")) }
      error = assert_raises(AsobiSite::BuildError) { AsobiSite::Builder.new(data:, out:, log: nil).build }
      assert_includes error.message, "home.yml, articles 2: url should start with https://"
      edit(File.join(data, "home.yml")) { _1.sub(%(url: "http://example.com/en-article"), %(url: "https://example.com/en-article")) }

      quote_line = %(    quote: "A bit like a sketchbook."\n)
      edit(File.join(data, "home.yml")) { _1.sub(quote_line, "") }
      error = assert_raises(AsobiSite::BuildError) { AsobiSite::Builder.new(data:, out:, log: nil).build }
      assert_includes error.message, "home.yml, press 1: the first entry is shown large as a quote"

      # A film needs its two files in site/assets.
      edit(File.join(data, "home.yml")) { _1.sub("  - id: play\n", "  - id: no-such-film\n") }
      error = assert_raises(AsobiSite::BuildError) { AsobiSite::Builder.new(data:, out:, log: nil).build }
      assert_includes error.message, "home.yml, films 1: site/assets/no-such-film.mp4 is missing"
      edit(File.join(data, "home.yml")) { _1.sub("  - id: no-such-film\n", "  - id: play\n") }

      edit(File.join(data, "home.yml")) do
        _1.sub(%(    date: { en: "Nov 19, 2026", ja: "2026年11月19日" }\n), "\\0#{quote_line}")
          .sub("show [10, 16].to_art", "show [10, 16].to_arttt")
      end
      error = assert_raises(AsobiSite::BuildError) { AsobiSite::Builder.new(data:, out:, log: nil).build }
      assert_includes error.message, "home.yml, cycle, side 1"
    end
  end

  def test_rebuilding_replaces_the_old_output
    Dir.mktmpdir do |dir|
      out = File.join(dir, "site")
      AsobiSite::Builder.new(data: FIXTURES, out:, log: nil).build
      File.write(File.join(out, "reels", "rstale000.js"), "")
      AsobiSite::Builder.new(data: FIXTURES, out:, log: nil).build
      refute File.exist?(File.join(out, "reels", "rstale000.js"))
      assert File.file?(File.join(out, ".nojekyll"))
    end
  end

  # ---- _headers --------------------------------------------------------------

  # Cloudflare Pages applies every rule whose pattern matches a path and joins
  # equal header names with ", " (a "*" matches slashes too). Emulate that.
  def header_blocks
    blocks = []
    read("_headers").each_line do |line|
      if line =~ /\A\S/
        blocks << [line.strip, []]
      elsif line =~ /\A\s+([^:\s]+):\s*(.*?)\s*\z/
        blocks.last[1] << [$1, $2.strip]
      end
    end
    blocks
  end

  def header_pattern_regexp(pattern)
    /\A#{pattern.split("*", -1).map { Regexp.escape(_1) }.join(".*")}\z/m
  end

  def matching_header_blocks(path)
    header_blocks.select { |pattern, _| header_pattern_regexp(pattern).match?(path) }
  end

  def test_no_file_gets_the_same_header_from_two_rules
    root = File.join(@out, "")
    paths = Dir.glob(File.join(@out, "**", "*"), File::FNM_DOTMATCH).select { File.file?(_1) }.flat_map do |f|
      url = "/#{f.delete_prefix(root)}"
      [url, (url.delete_suffix(".html") if url.end_with?(".html"))].compact
    end
    paths = (paths + ["/", "/ja/"]).uniq
    refute_empty paths
    paths.each do |path|
      names = matching_header_blocks(path).flat_map { |_, hs| hs.map { |name, _| name.downcase } }
      dupes = names.tally.select { _2 > 1 }.keys
      dupes -= ["content-security-policy"] if path == "/#{part("ruby-worker.js").delete_prefix(root)}" # (two policies: both hold)
      assert_empty dupes, "#{path} gets #{dupes.join(", ")} from more than one _headers rule"
    end
  end

  def test_markdown_files_get_one_content_type_and_one_cors_header
    files = Dir.glob(File.join(@out, "**", "*.md"), File::FNM_DOTMATCH).map { "/#{_1.delete_prefix(File.join(@out, ""))}" }
    assert_includes files, "/ja/index.md"
    assert_includes files, "/.well-known/agent-skills/asobi/SKILL.md"
    assert_equal AsobiSite.markdown_paths(PAGES).sort, files.sort
    files.each do |path|
      headers = matching_header_blocks(path).flat_map { |_, hs| hs }
      assert_equal ["text/markdown; charset=utf-8"], headers.select { |n, _| n.casecmp?("content-type") }.map { |_, v| v }, path
      assert_equal ["*"], headers.select { |n, _| n.casecmp?("access-control-allow-origin") }.map { |_, v| v }, path
    end
  end

  def test_missing_markdown_urls_are_not_labelled_as_markdown
    ["/auth.md", "/nope.md", "/ja/nope.md", "/.well-known/nope.md"].each do |path|
      names = matching_header_blocks(path).flat_map { |_, hs| hs.map { |n, _| n.downcase } }
      refute_includes names, "content-type", path
    end
  end

  # ---- _routes.json and the Markdown middleware ---------------------------------

  def test_routes_json_lists_exactly_the_page_urls
    routes = JSON.parse(read("_routes.json"))
    assert_equal 1, routes["version"]
    assert_equal [], routes["exclude"]
    expected = ["", "ja/"].flat_map { |lang| PAGES.map { |page| "/#{lang}#{page unless page == "index"}" } }
    assert_equal (expected + ["/stars", "/steps"]).sort, routes["include"].sort # functions/stars.js, functions/steps.js
    expected.each do |path|
      html = path.end_with?("/") ? "#{path}index.html" : "#{path}.html"
      assert File.file?(File.join(@out, html)), html
      assert File.file?(File.join(@out, AsobiSite.markdown_path(*page_and_lang(path)))), path
    end
  end

  def page_and_lang(path)
    lang = path.start_with?("/ja/") ? :ja : :en
    name = path.delete_prefix("/").delete_prefix("ja/")
    [name.empty? ? "index" : name, lang]
  end

  def test_the_middleware_answers_markdown_requests_with_the_markdown_twin
    node = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    skip "node is not installed" unless node

    middleware = "file://#{File.expand_path("../functions/_middleware.js", __dir__)}"
    script = <<~JS
      const m = await import(process.argv[1]);
      const fs = await import("node:fs");
      const out = process.argv[2];
      const files = (path) => {
        const rel = path === "/" ? "/index.html" : path;
        const file = out + rel;
        return fs.existsSync(file) && fs.statSync(file).isFile() ? fs.readFileSync(file) : null;
      };
      const context = (method, path, accept) => ({
        request: new Request("https://asobi.myura.me" + path, { method, headers: accept ? { Accept: accept } : {} }),
        env: { ASSETS: { fetch: async (req) => {
          const body = files(new URL(req.url).pathname);
          return body ? new Response(body, { status: 200, headers: { "Content-Type": "application/octet-stream" } }) : new Response("nope", { status: 404 });
        } } },
        next: async () => new Response("<html></html>", { status: 200, headers: { "Content-Type": "text/html; charset=utf-8", "Content-Security-Policy": "default-src 'self'" } })
      });
      const chrome = "text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8";
      const summary = async (res) => ({ status: res.status, type: res.headers.get("content-type"), vary: res.headers.get("vary"), csp: res.headers.get("content-security-policy"), location: res.headers.get("content-location"), body: await res.text() });
      console.log(JSON.stringify({
        paths: ["/", "/ja/", "/guide", "/ja/playground", "/assets/site.js", "/nope", "/guide.md", "/ja/integrations/sonic-pi", "/integrations/midi", "/ja/learn/first-flower", "/learn/", "/integrations", "/ja", "/ja/ja/"].map((p) => m.markdownPath(p)),
        routes: JSON.parse(fs.readFileSync(out + "/_routes.json", "utf8")).include.map((p) => m.markdownPath(p)),
        accepts: [chrome, "text/markdown", "text/markdown, text/html, */*", "text/html, text/markdown;q=0.5", "text/markdown;q=0", " Text/Markdown ; charset=utf-8 ", null].map((a) => m.prefersMarkdown(a)),
        markdown: await summary(await m.onRequest(context("GET", "/reference", "text/markdown"))),
        browser: await summary(await m.onRequest(context("GET", "/reference", chrome))),
        post: await summary(await m.onRequest(context("POST", "/reference", "text/markdown")))
      }));
    JS
    out, err, status = capture3_utf8(node, "--input-type=module", "-e", script, middleware, @out)
    assert status.success?, err
    result = JSON.parse(out.force_encoding(Encoding::UTF_8))

    assert_equal ["/index.md", "/ja/index.md", "/guide.md", "/ja/playground.md", nil, nil, nil, "/ja/integrations/sonic-pi.md", "/integrations/midi.md", "/ja/learn/first-flower.md", nil, nil, nil, nil], result["paths"]
    # The middleware keeps its own list of pages: it must know every page the
    # build routes to it, or a new page would quietly answer HTML only.
    routes = JSON.parse(read("_routes.json"))["include"]
    %w[/stars /steps].each do |path|
      assert_nil result["routes"].delete_at(routes.index(path)), "#{path} is not a page"
      routes.delete(path)
    end
    assert_equal routes.map { AsobiSite.markdown_path(*page_and_lang(_1)) }, result["routes"]
    assert_equal [false, true, true, false, false, true, false], result["accepts"]

    markdown = result["markdown"]
    assert_equal 200, markdown["status"]
    assert_equal "text/markdown; charset=utf-8", markdown["type"]
    assert_equal read("reference.md"), markdown["body"]
    assert_equal "/reference.md", markdown["location"]
    assert_match(/accept/i, markdown["vary"])

    browser = result["browser"]
    assert_equal "text/html; charset=utf-8", browser["type"]
    assert_equal "default-src 'self'", browser["csp"]
    assert_equal "<html></html>", browser["body"]
    assert_equal "Accept", browser["vary"]

    post = result["post"]
    assert_equal "<html></html>", post["body"]
    assert_nil post["vary"]
  end

  # /stars: GitHub first, shields.io when GitHub says no, and 503 (never a wrong
  # number) when neither has one. No request leaves the test.
  def test_stars_function_answers_a_number_or_says_it_has_none
    node = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    skip "node is not installed" unless node

    script = <<~JS
      const m = await import(process.argv[1]);
      const json = (data, ok = true) => ({ ok, json: async () => data });
      let asked = [];
      const net = (github, shields) => async (url) => {
        asked.push(new URL(url).host);
        const answer = url.includes("api.github.com") ? github : shields;
        if (answer === "down") throw new Error("down");
        return answer;
      };
      const run = async (github, shields) => {
        asked = [];
        globalThis.fetch = net(github, shields);
        const res = await m.onRequestGet({ request: new Request("https://asobi.myura.me/stars"), waitUntil() {} });
        return { status: res.status, cache: res.headers.get("cache-control"), body: await res.json(), asked };
      };
      console.log(JSON.stringify([
        await run(json({ stargazers_count: 45 }), "down"),
        await run(json({}, false), json({ value: "46" })),
        await run("down", json({ value: "1.2k" })),
        await run(json({ message: "no" }), "down")
      ]));
    JS
    out, err, status = capture3_utf8(node, "--input-type=module", "-e", script, "file://#{File.expand_path("../functions/stars.js", __dir__)}")
    assert status.success?, err
    github, shields, *none = JSON.parse(out)
    assert_equal [200, "public, max-age=3600", { "stars" => 45 }, ["api.github.com"]], github.values
    assert_equal [200, { "stars" => 46 }, %w[api.github.com img.shields.io]], shields.values_at("status", "body", "asked")
    none.each { assert_equal [503, "no-store", false], [_1["status"], _1["cache"], _1["body"].key?("stars")] }
  end

  # ---- word counts and links -------------------------------------------------

  def test_ai_catalog_counts_the_real_vocabulary
    size = YAML.safe_load_file(File.join(FIXTURES, "words.yml")).size
    assert_equal size, read("llms.txt")[/Vocabulary Index \((\d+) words/, 1].to_i
    assert_operator size, :>, 0
    descriptions = JSON.parse(read(".well-known/ai-catalog.json")).fetch("entries").map { _1["description"] }
    counted = descriptions.grep(/-word /)
    refute_empty counted
    counted.each { assert_includes _1, "#{size}-word" }
  end

  def test_readmes_have_the_why_section_and_the_sites_faq
    readme_dir = File.expand_path("..", __dir__)
    faq = YAML.safe_load_file(File.join(AsobiSite::SITE, "data", "home.yml")).fetch("faq")
    lines = <<~RUBY.lines.map(&:chomp)
      require "asobi"
      tiles = square(18).repeat(36).change_each { |s, t| s.rotate(t * 90).scale(1 - t * 0.5) }
      show tiles.in_grid(6, gap: 4).colored(:tomato, :navy)
    RUBY
    { "README.md" => ["## Why asobi", "## FAQ", "en", ""], "README.ja.md" => ["## asobi を選ぶ理由", "## よくある質問", "ja", "ja/"] }.each do |name, (why, faq_heading, lang, folder)|
      text = File.read(File.join(readme_dir, name), encoding: "UTF-8")
      assert_includes text, "#{why}\n", name
      assert_includes text, "#{faq_heading}\n", name
      assert_includes text, "```ruby\n#{lines.join("\n")}\n```", name
      assert_includes text, "https://asobi.myura.me/#{folder}playground#code=#{AsobiSite.encode_code(lines.join("\n") + "\n")}", name
      faq.each do |item|
        assert_includes text, "**Q: #{item["q"][lang]}**\n\n#{item["a"][lang]}\n", "#{name}: FAQ differs from the site's"
      end
    end
  end

  # ---- the stage window ------------------------------------------------------

  def test_stage_page_is_written_and_loads_only_the_sites_own_scripts
    html = read("stage.html")
    scripts = html.scan(%r{<script\b([^>]*)>(.*?)</script>}m)
    scripts.each do |attrs, body|
      assert_empty body.strip, "no inline script (the site's policy forbids it)"
      src = attrs[/\bsrc="([^"]*)"/, 1]
      assert src, "every script has a src"
      refute_match(%r{\A(?:[a-z][a-z0-9+.-]*:)?//}i, src, "a script from another host: #{src}")
      refute_match(/\A[a-z][a-z0-9+.-]*:/i, src, "a script with a scheme: #{src}")
    end
    assert_match(/noindex/, html)
    # It plays the Reel itself while the playground is hidden: with the site's
    # own checker and player, the same files the playground uses.
    own = scripts.map { |attrs, _| attrs[/\bsrc="([^"]*)"/, 1] } + html.scan(/<link rel="stylesheet" href="([^"]*)"/).flatten
    folder = part("").delete_prefix("#{@out}/")
    assert_equal %W[assets/again.js #{folder}safe-reel.js #{folder}player.js], own & %W[assets/again.js #{folder}safe-reel.js #{folder}player.js]
    own.each { |src| assert File.file?(File.join(@out, src)), "#{src} is not in the site" }
    assert_equal ["assets/again.js"], own.reject { _1.start_with?(folder) }, "all of one build"
    refute_includes html, '"part:'
  end

  def test_stage_files_import_only_relative_paths
    files = Dir.glob(part("stage/**/*.{js,mjs}"))
    files.each do |file|
      # Block comments go first: three.js's own doc comments show imports
      # from "three/addons/..." as usage examples.
      source = File.read(file, encoding: "UTF-8").gsub(%r{/\*.*?\*/}m, "")
      specifiers = source.scan(/\b(?:import|export)\b[^'"`;]*?\bfrom\s*["']([^"']+)["']/m).flatten +
                   source.scan(/\bimport\s*["']([^"']+)["']/).flatten +
                   source.scan(/\bimport\s*\(\s*["']([^"']+)["']/).flatten
      specifiers.each do |spec|
        assert_match(%r{\A\.{1,2}/}, spec, "#{file.delete_prefix(@out)} imports #{spec.inspect}: only relative paths work without an import map")
      end
    end
  end

  def test_stage_files_keep_their_folders_and_the_page_is_not_a_listed_page
    assert File.file?(File.join(@out, "stage.html"))
    Dir.glob(File.join(AsobiSite::STAGE, "**", "*")).select { File.file?(_1) }.each do |file|
      rel = file.delete_prefix("#{AsobiSite::STAGE}/")
      next if rel == "stage.html"

      assert File.file?(part("stage/#{rel}")), "#{rel} was not copied"
    end
    refute_includes read("sitemap.xml"), "stage"
    %w[llms.txt llms-full.txt].each { |f| refute_match(%r{/stage\b}, read(f), f) if File.exist?(File.join(@out, f)) }
    refute File.exist?(File.join(@out, "stage.md"))
  end

  # The live view's browser files that the site uses (AsobiSite::SHARED) are
  # kept once, in lib/asobi/web: the site gets byte-identical copies where its
  # pages load them, and no file of the same name lives under site/.
  def test_the_live_views_files_are_copied_byte_for_byte_and_kept_once
    AsobiSite::SHARED.each do |name, rel|
      assert_equal File.binread(File.join(AsobiSite::WEB, name)), File.binread(part(rel)), rel
    end
    site_files = Dir.glob(File.join(AsobiSite::SITE, "**", "*")).select { File.file?(_1) }.reject { _1.include?("/vendor/") }
    assert_empty AsobiSite::SHARED.keys & site_files.map { File.basename(_1) }, "a shared file is kept under site/ too"
    %w[code.js subtitles.js side.js flat.js flat.css grain.js].each { assert_equal "stage/#{_1}", AsobiSite::SHARED[_1] }
    assert_equal "tint.js", AsobiSite::SHARED["tint.js"]
    # The live view serves the same ones to its own pages, and the check, the
    # painter and the screen effects of Canvas reels, which the site shares.
    # Only writing the sketch over the picture (write.js) is not for the site.
    assert_equal (AsobiSite::SHARED.keys - ["player.js"] + ["write.js"]).sort,
                 Asobi::Live::WEB_FILES.keys.map { File.basename(_1) }.sort
    assert_empty Dir.glob(File.join(@out, "**", "write.js"))
    # Nothing the 3D worlds need is in lib/.
    web = Dir.children(AsobiSite::WEB)
    %w[three uyuni fog stage3d raster extent frames pieces code-canvas vendor].each do |part|
      assert(web.none? { _1.include?(part) }, "#{part} is in lib/asobi/web")
    end
  end

  def test_build_stops_when_a_shared_file_is_kept_twice
    original = AsobiSite::STAGE
    Dir.mktmpdir do |dir|
      stage = File.join(dir, "stage")
      FileUtils.cp_r(original, stage)
      File.write(File.join(stage, "side.js"), "// an old copy\n")
      AsobiSite.send(:remove_const, :STAGE)
      AsobiSite.const_set(:STAGE, stage)
      error = assert_raises(AsobiSite::BuildError) do
        AsobiSite::Builder.new(data: FIXTURES, out: File.join(dir, "out"), log: nil).build
      end
      assert_includes error.message, "lib/asobi/web/side.js"
    ensure
      AsobiSite.send(:remove_const, :STAGE)
      AsobiSite.const_set(:STAGE, original)
    end
  end

  def test_build_stops_when_the_stage_page_is_missing
    original = AsobiSite::STAGE
    Dir.mktmpdir do |dir|
      AsobiSite.send(:remove_const, :STAGE)
      AsobiSite.const_set(:STAGE, dir)
      error = assert_raises(AsobiSite::BuildError) do
        AsobiSite::Builder.new(data: FIXTURES, out: File.join(dir, "out"), log: nil).build
      end
      assert_includes error.message, "stage.html"
    ensure
      AsobiSite.send(:remove_const, :STAGE)
      AsobiSite.const_set(:STAGE, original)
    end
  end

  # The stage's SVG tools on real asobi output: the grain (SVG.grain) comes out
  # of a frame whole (the stage draws it on the GPU), a frame without grain is
  # left as it is, reacting parts rest at their first frame, and "background
  # off" removes the background <rect> and nothing else.
  def test_stage_svg_tools_take_out_the_grain_and_only_the_background
    skip "node is not installed" unless node
    result = stage_check
    assert_in_delta 0.12, result["grain"]["strength"], 1e-6
    refute result["grain"]["turbulenceLeft"], "the grain filter is still in the frame"
    assert result["grain"]["keptRest"]
    assert_equal({ "strength" => 0, "same" => true }, result["plain"])
    assert_equal({ "markersLeft" => false, "firstFrameIn" => true }, result["rest"])
    assert_equal({ "withRect" => true, "withoutRect" => true, "contentKept" => true }, result["background"])
  end

  # The stage draws reacting parts at rest (restFrame) and stops where the
  # player's copies stop: a Reel of asobi's own is drawn whole, a bomb only
  # up to 200,000 elements and 20,000,000 characters of copies.
  def test_stage_parts_at_rest_stop_where_the_players_copies_do
    skip "node is not installed" unless node
    result = stage_check
    assert_equal [], result["nestedCut"], "reacting parts inside reacting parts, drawn whole"
    budget = result["restBudget"]
    %w[doubling wide longText].each do |name|
      assert_operator budget[name]["left"], :>, 0, name
      assert_operator budget[name]["elements"], :<=, 200_000, name
      assert_operator budget[name]["chars"], :<=, 20_010_000, name
    end
    assert_equal [0, 1], budget["elements"]
    assert_equal [0, 1], budget["text"]
    assert_equal 100_000, result["probeElements"], "12 frames laid in one probe share one frame's room"
  end

  # The flat and side views lay the grain over the whole window instead: it
  # comes out of a Reel (as a copy) and of a mirrored picture, found from the
  # end of the frame, where SVG.grain puts it.
  def test_stage_flat_views_take_the_grain_from_the_end_of_a_frame
    skip "node is not installed" unless node
    result = stage_check
    tail = result["tail"]
    assert_in_delta 0.12, tail["strength"], 1e-6
    assert tail["sameAsStrip"], "the copy's frames differ from stripGrain's"
    assert tail["copied"], "the checked Reel was changed"
    assert_in_delta 0.12, tail["mirrored"]["strength"], 1e-6
    refute tail["mirrored"]["turbulenceLeft"]
    assert tail["mirrored"]["closed"]
    assert tail["notAtEnd"], "a fragment that is not at the end was taken"
    assert_equal 0, tail["none"]
    # With a whole number of cells a pixel the browser's noise is nothing anywhere.
    assert_equal [1.35, 1.01, 2.01, 1], result["windowGrain"], "a paper 400, 540 and 270 px long, and 540 on a screen of twice as many pixels"


    # A frame of 1 MB full of <feTurbulence/> is read in a moment (it once
    # took over a minute): no grain without the rect, the whole fragment with it.
    speed = result["grainSpeed"]
    assert_equal [0, 0, nil], speed["none"]
    assert speed["whole"]
    assert_operator speed["ms"], :<, 1000
  end

  # The side view's code on the picture's own background: light backgrounds
  # get the light set (every colour at least 4.5:1 on white), dark ones the
  # site's dark set, a mid-tone whichever ink stands out more; on any of them
  # no colour is left fainter than 3:1 (those fall back to the ink).
  def test_stage_side_view_picks_a_readable_code_palette
    skip "node is not installed" unless node
    palette = stage_check["palette"]
    assert_equal({ "white" => "light", "paper" => "light", "black" => "dark", "night" => "dark",
                   "red" => "light", "blue" => "dark", "grey" => "light" }, palette["pick"])
    assert_operator palette["lightOnWhite"], :>=, 4.5
    assert_operator palette["darkOnBlack"], :>=, 4.5
    palette["kept"].each { |on, worst| assert_operator worst, :>=, 3, "a colour too faint on #{on}" }
  end

  # The 3D art is drawn over the picture's extent: the paper and what was
  # drawn past it, measured by pixels (extent.js). Its pure part, in Node.
  def test_stage_3d_extent_keeps_the_paper_and_widens_only_for_a_spill
    skip "node is not installed" unless node
    x = stage_check["extent"]
    assert_equal [-720, -405, 1440, 810], x["probe"]["view"]
    assert_equal [384, 216], [x["probe"]["pw"], x["probe"]["ph"]]
    refute x["none"], "nothing drawn: the paper"
    refute x["inside"], "drawn on the paper: the paper"
    refute x["edge"], "edge smoothing past the paper is not a spill"
    # The disc (radius 240) reaches 105 past a 270-tall paper, up and down:
    # padded by 3% of its size (14.4) and two probe pixels (7.5), and only
    # those sides fade.
    assert_equal [-240, -261.9, 480, 523.8], x["galaxy"]["box"]
    assert_equal [0, 0, 14.4, 14.4], x["galaxy"]["bands"]
    refute x["galaxy"]["touches"]
    assert x["touches"], "a drawing at the probe's edge asks for a bigger probe"
    assert_equal [-1440, -810, 2880, 1620], x["capped"], "never more than 6 papers"
    assert_equal [3, 2, 7, 5], x["alpha"]
    assert_equal 12, x["samples"][0].size
    assert_equal 0, x["samples"][0].first
    assert_equal [[0], [0, 1, 2, 3, 4]], x["samples"][1..2]
    assert x["sheet"], "with B on the background covers the whole extent"
    assert_equal '<svg xmlns="http://www.w3.org/2000/svg" viewBox="-177.4 -45 354.8 108.65">' \
                 '<rect x="-177.4" y="-45" width="354.8" height="108.65" fill="#1b2a4a"></rect>' \
                 '<g><rect rx="2" x="1" width="5"/></g></svg>', x["mirrored"]
  end

  # The flat and side views' player reads frames from one buffer handed over
  # by the stage's worker (no big strings on the stage's main thread).
  def test_stage_player_frames_come_packed_without_grain
    skip "node is not installed" unless node
    assert_equal({ "isArray" => true, "length" => 2, "first" => true, "second" => "<g>あ</g>", "beyond" => true,
                   "grain" => 0.12, "grainless" => true, "code" => "c", "parts" => 1, "original" => true }, stage_check["pack"])
  end

  def stage_check
    grain = Asobi::Reel.of(Asobi.circle(10).colored(:white), on: :black, grain: true, renderer: :svg)
    plain = Asobi::Reel.of(Asobi.circle(10).colored(:white), on: :black, renderer: :svg)
    reacting = Asobi::Reel.of(Asobi.circle(10).pulse(every: 0.5).when_clicked, renderer: :svg)
    Dir.mktmpdir do |dir|
      data = File.join(dir, "frames.json")
      File.write(data, JSON.generate("grain" => grain["frames"][0], "plain" => plain["frames"][0],
                                     "parts" => { "frame" => reacting["frames"][0], "parts" => reacting["parts"] },
                                     "nested" => nested_reels))
      out, err, status = capture3_utf8(node, File.expand_path("web/stage-check.mjs", __dir__), part("stage/svgframe.js"), data)
      assert status.success?, err
      JSON.parse(out)
    end
  end

  # A big Reel's text (tens of MB) never reaches the stage's main thread: the
  # playground posts it on a channel of its own, which the stage's worker
  # hears; the worker checks it (AsobiSafeReel) and hands frames over as svg
  # Blobs. The main thread hears that channel only when there is no worker.
  def test_stage_reel_text_goes_to_the_stages_worker_only
    play = read_part("playground.js")
    worker = read_part("stage/reel-worker.js")
    main = read_part("stage/main.js")
    assert_includes play, 'new BroadcastChannel("asobi-stage-reel")'
    assert_match(/\(reelChannel \|\| channel\)\.postMessage\(m\)/, play)
    assert_includes worker, 'new BroadcastChannel("asobi-stage-reel")'
    assert_includes worker, 'import "../safe-reel.js";'
    assert_match(/AsobiSafeReel\.parse\(m\.json\)/, worker)
    assert_match(/function hearReelsHere\(\)/, main)
    assert_equal 1, main.scan('new BroadcastChannel("asobi-stage-reel")').size, "the main thread listens only as a fallback"
  end

  # The 3D frames are rasterised in a sandboxed iframe (scripts only, an
  # opaque origin), which Chrome runs in a process of its own: the svg image
  # documents and their garbage collection never stop the stage. Its page
  # loads only the site's own script, and an svg only becomes an image there.
  def test_stage_rasteriser_is_a_sandboxed_page_with_only_its_own_script
    html = read_part("stage/raster-frame.html")
    scripts = html.scan(%r{<script\b([^>]*)>(.*?)</script>}m)
    assert_equal [['src="raster-frame.js"', ""]], scripts.map { |a, b| [a.strip, b.strip] }
    assert_match(/noindex/, html)
    far = read_part("stage/far-raster.js")
    assert_includes far, 'f.setAttribute("sandbox", "allow-scripts");'
    refute_includes far, "allow-same-origin"
    frame = read_part("stage/raster-frame.js")
    assert_includes frame, 'd.blob.type !== "image/svg+xml"'
    assert_includes frame, "URL.createObjectURL(d.blob)"
    refute_match(/innerHTML|insertAdjacentHTML|document\.write/, frame)
  end

  def test_playground_opens_the_stage_in_a_window_of_its_own
    js = read_part("playground.js")
    # noopener: its own browsing context group (and so, normally, its own
    # process): neither window's work can stall the other.
    assert_match(/window\.open\(cfg\.stage, "_blank", "popup,noopener,/, js)
  end

  def test_playground_has_the_stage_window_button_and_its_address
    { "playground.html" => ["Stage window", "stage"], "ja/playground.html" => ["別ウィンドウ", "../stage?lang=ja"] }.each do |file, (label, url)|
      html = read(file)
      assert_match(%r{<button type="button" id="stage-window" class="small" title="[^"]+" hidden>#{label}</button>}, html, file)
      config = JSON.parse(html[%r{id="play-config">(.*?)</script>}m, 1])
      assert_equal url, config["stage"], file
    end
  end

  def test_readmes_link_to_the_site_without_html
    %w[README.md README.ja.md].each do |name|
      text = File.read(File.expand_path("../#{name}", __dir__), encoding: "UTF-8")
      assert_empty text.scan(%r{asobi\.myura\.me/[^\s)"'>]*\.html}), name
    end
  end
end
