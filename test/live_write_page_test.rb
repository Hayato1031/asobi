# frozen_string_literal: true

require_relative "test_helper"
require "asobi/live"
require "json"
require "stringio"
require "tmpdir"

# Writing the sketch over the picture (DESIGN.md, section 19; lib/asobi/web/write.js),
# in a real Chrome: the live view runs here, web/write-check.mjs has its page
# open and presses the keys. What the server lets through is in live_write_test.rb.
class LiveWritePageTest < Minitest::Test
  # A picture with a slider and a key.
  PICTURE = <<~RUBY
    require "asobi"

    dot = circle(12).colored(:crimson).move(up: 20).sway(by: 40).by(:slider, :size)
    ring = circle(30).outlined(:navy, width: 2).pulse.when_pressed("q")
    show dot + ring
  RUBY
  TA = 'document.querySelector("textarea")'
  SAY = 'document.querySelector(".say")'
  VALUE = "#{TA}.value"
  WRITING = "document.activeElement === #{TA}"
  SHOWN = 'getComputedStyle(document.querySelector(".write")).opacity === "1"'
  LEAVE = 'dispatchEvent(new Event("beforeunload", { cancelable: true }))' # may the page be left?
  FULL = "!!document.fullscreenElement"
  RED = 'getComputedStyle(document.querySelector(".asobi-error")).display !== "none" && document.querySelector(".asobi-error").classList.contains("asobi-on")'
  # What is on the window besides the picture: the bar, the player's buttons and sliders.
  AROUND = '[...document.querySelectorAll("#bar, .asobi-controls, .asobi-corner .asobi-knobs")]' \
           '.filter((e) => { const c = getComputedStyle(e); return c.display !== "none" && +c.opacity > 0; }).map((e) => e.id || e.className)'

  def setup
    @dir = File.realpath(Dir.mktmpdir)
    @path = File.join(@dir, "flower.rb")
    @browser = ENV["ASOBI_BROWSER"]
    ENV["ASOBI_BROWSER"] = "0"
  end

  def teardown
    @server&.stop
    @run&.join(10)
    ENV["ASOBI_BROWSER"] = @browser
    FileUtils.remove_entry(@dir)
  end

  # F, Enter, some code, Command and Enter, on one screen: nothing but the
  # picture and the code is there, and the picture goes on when Ruby says no.
  def test_a_whole_performance
    open_page do |page|
      page.("eval", <<~JS)
        window.asked = [];
        Keyboard.prototype.lock = async (keys) => { asked.push(keys); };
        WakeLock.prototype.request = async (what) => { asked.push(what); return { release: async () => { asked.push("let go"); } }; };
        0
      JS
      refute page.("eval", SHOWN), "as it was so far, the code is hidden at first"
      refute page.("eval", "__faded"), "from the start: it does not fade out as the page opens"
      page.("key", "f")
      assert page.("until", FULL), "F is full screen"
      assert page.("until", "asked.length === 2")
      assert_equal [["Escape"], "screen"], page.("eval", "asked"), "Esc is ours, and the screen stays on"
      assert page.("eval", "!#{SAY}.hidden && /Enter write .*Tab controls/.test(#{SAY}.textContent)"), "and says the keys for a while"
      3.times { page.("move", 300 + _1 * 9, 300) }
      assert_equal [], page.("eval", AROUND), "the mouse moves: no bar, no buttons, no sliders"
      assert_equal "none", page.("eval", 'getComputedStyle(document.querySelector(".live")).cursor')
      assert page.("until", "#{SAY}.hidden"), "the keys are gone after some seconds"

      page.("key", "Enter")
      assert page.("eval", WRITING)
      assert page.("until", SHOWN), "Enter shows the code, too"
      assert_equal PICTURE, page.("eval", VALUE), "and is not a new line in it"
      last_line(page, "show square(30)")
      page.("type", ".colored(:gold) # f m p r l c 0 1 q")
      assert_equal "show square(30).colored(:gold) # f m p r l c 0 1 q", page.("eval", VALUE).lines.last
      assert page.("eval", "#{FULL} && #{SHOWN}"), "no key of the picture's or the page's is one here"
      assert_equal "flat", page.("eval", 'document.querySelector("#flat").className')
      assert_equal PICTURE, text, "nothing is written before it is run"

      before = picture(page)
      page.("key", "Enter", "meta")
      assert page.("until", "#{picture} !== #{before.to_json}"), "the picture is another"
      assert_equal PICTURE.sub(/^show.*\n/, "show square(30).colored(:gold) # f m p r l c 0 1 q"), text
      assert page.("eval", WRITING), "still writing"

      # An error: a line at the bottom, and the picture as it was, alive.
      gold = picture(page)
      page.("type", "\nshow petl")
      page.("key", "s", "ctrl")
      assert page.("until", "!#{SAY}.hidden")
      assert_match(/\Aflower\.rb:6  .*petl/, page.("eval", "#{SAY}.innerText"))
      assert_equal "status", page.("eval", "#{SAY}.role")
      refute page.("eval", RED), "no red box"
      assert_equal gold, picture(page)
      page.("key", "Escape")
      refute page.("eval", WRITING)
      assert page.("eval", "#{FULL} && #{SHOWN}"), "Esc is out of the code, not of the full screen"
      page.("key", "c")
      assert page.("until", "!(#{SHOWN})")
      width, seen = page.("eval", "[#{SAY}.offsetWidth, #{SAY}.hidden]")
      assert_equal [10, false], [width, seen], "with the code hidden, a small mark"
      refute page.("eval", RED)
      page.("key", "c")
      page.("key", "Enter")
      9.times { page.("key", "Backspace") }
      page.("key", "Enter", "meta")
      assert page.("until", "#{SAY}.hidden"), "mended, it is gone"

      page.("key", "Escape")
      page.("key", "f")
      assert page.("until", "!#{FULL} && asked.at(-1) === 'let go'")
      page.("move", 300, 300)
      assert page.("until", "#{AROUND}.length === 2"), "and the bar and the buttons are there again"
      assert_equal [], page.("errors")
    end
  end

  # The letters written are not the player's keys (r, l) nor the picture's
  # (q, which sends here: heard before it leaves the page).
  def test_the_picture_does_not_hear_what_is_written
    open_page("#{PICTURE}send_osc \"/q\", when_pressed(\"q\")\n") do |page|
      page.("eval", <<~JS)
        window.sent = [];
        const real = fetch;
        window.fetch = (url, o) => (url === "/send" ? (sent.push(o.body), Promise.resolve(new Response(null, { status: 204 }))) : real(url, o));
        0
      JS
      on = '[".asobi-recdot", ".asobi-meter"].map((c) => document.querySelector(c).classList.contains("asobi-on"))'
      page.("key", "Enter")
      page.("type", "q l r q")
      page.("key", "Escape")
      page.("eval", "sent.push('out'); 0")
      assert_equal [false, false], page.("eval", on)
      page.("key", "l")
      page.("key", "q")
      hit = '(s) => /"sends":\[\[0,(1|0\.\d)/.test(s)'
      assert page.("until", "sent.slice(sent.indexOf('out')).some(#{hit})"), "outside the code, they are"
      refute page.("eval", "sent.slice(0, sent.indexOf('out')).some(#{hit})")
      assert_equal [false, true], page.("eval", on)
    end
  end

  # In a window, beside the picture, and with a mouse.
  def test_writing_in_a_window
    open_page do |page|
      page.("key", "1")
      assert page.("until", SHOWN)
      x, y = page.("eval", "(() => { const r = document.querySelector('.rows').lastElementChild.getBoundingClientRect(); return [r.right - 2, r.y + 5]; })()")
      page.("click", x, y)
      assert page.("eval", WRITING), "a click on the code"
      assert_equal PICTURE.size, page.("eval", "#{TA}.selectionStart")
      assert page.("eval", LEAVE), "nothing is lost by leaving"
      page.("type", "x")
      refute page.("eval", LEAVE), "what is written only here: the browser asks first"
      page.("click", 1000, 400)
      refute page.("eval", WRITING), "a click on the picture"
      assert page.("eval", SHOWN)
      page.("key", "0")
      assert page.("until", "!(#{SHOWN})"), "over the picture it is hidden, as ever"
      page.("key", "c")
      assert_equal "#{PICTURE}x", page.("eval", VALUE), "nothing written is lost on the way"
      page.("key", "Enter")

      # Hidden in one go, and back in the middle of it.
      page.("key", "H", "ctrl shift")
      assert page.("until", "!(#{SHOWN}) && !(#{WRITING})")
      page.("key", "H", "ctrl shift")
      assert page.("until", SHOWN)
      assert page.("eval", WRITING)

      # Tab: in, and back; one line, and all that are chosen.
      page.("key", "Backspace")
      last_line(page, "show circle")
      page.("key", "Tab")
      assert_equal "  show circle", page.("eval", VALUE).lines.last
      page.("type", "!")
      assert_equal "  show circle!", page.("eval", VALUE).lines.last, "the caret stays where it was in the line"
      page.("key", "Tab", "shift")
      page.("key", "a", "ctrl")
      page.("key", "Tab")
      assert_equal PICTURE.sub(/^show.*\n/, "show circle!").gsub(/^/, "  "), page.("eval", VALUE)
      2.times { page.("key", "Tab", "shift") }
      assert_equal PICTURE.sub(/^show.*\n/, "show circle!"), page.("eval", VALUE)
      3.times { page.("key", "z", "ctrl") }
      assert_equal PICTURE.sub(/^show.*\n/, "  show circle!"), page.("eval", VALUE), "each can be taken back"
      assert_equal [], page.("errors")
    end
  end

  # The Enter that ends a Japanese word is not a new line, nor does it run anything.
  def test_japanese_input
    open_page do |page|
      page.("key", "Enter")
      page.("key", "End", "ctrl")
      page.("eval", "#{TA}.setSelectionRange(1e9, 1e9)")
      page.("type", "# ")
      page.("compose", "はな")
      assert_equal "# はな", page.("eval", VALUE).lines.last
      assert_equal "# はな", page.("eval", 'document.querySelector(".rows").lastElementChild.innerText.trim()'), "it can be read on the way"
      page.("commit", "花")
      assert_equal "# 花", page.("eval", VALUE).lines.last
      assert page.("eval", WRITING)
      page.("key", "Enter", "meta")
      wait_for { text == "#{PICTURE}# 花" }
      assert_equal [], page.("errors")
    end
  end

  # An editor may have the same file open.
  def test_saves_from_outside
    open_page do |page|
      page.("key", "Enter")
      page.("eval", "#{TA}.setSelectionRange(3, 3)")
      other = PICTURE.sub("12", "13")
      File.write(@path, other)
      assert page.("until", "#{VALUE} === #{other.to_json}"), "nothing written here: the file's"
      assert_equal [3, true], page.("eval", "[#{TA}.selectionStart, #{WRITING}]"), "and the caret stays"

      # Something is: it stays, and running it asks once.
      page.("type", "9")
      mine = page.("eval", VALUE)
      theirs = PICTURE.sub("12", "14")
      drawn = picture(page)
      File.write(@path, theirs)
      assert page.("until", "#{picture} !== #{drawn.to_json}"), "the picture is the file's"
      assert_equal mine, page.("eval", VALUE)
      page.("key", "Enter", "meta")
      assert page.("until", "!!#{SAY}.querySelector('button')")
      assert_includes page.("eval", "#{SAY}.innerText"), Asobi::Say.text(:code_changed)
      assert_equal [theirs, mine], [text, page.("eval", VALUE)]
      page.("key", "Enter", "meta") # (a double press: nobody has read that yet)
      page.("sleep", 1700)
      assert_equal [theirs, true], [text, page.("eval", "!!#{SAY}.querySelector('button')")]
      page.("key", "Enter", "meta")
      wait_for { text == mine }
      assert page.("until", "!#{SAY}.querySelector('button')")
      page.("key", "z", "ctrl")
      assert_equal theirs, page.("eval", VALUE), "the other is not lost"
      page.("key", "z", "ctrl")
      assert_equal mine, page.("eval", VALUE)

      # Again, and this time the file's is taken.
      page.("type", "8")
      mine = page.("eval", VALUE)
      File.write(@path, theirs.sub("14", "15"))
      page.("key", "Enter", "meta")
      assert page.("until", "!!#{SAY}.querySelector('button')")
      drawn = picture(page)
      theirs = theirs.sub("14", "16") # (saved once more meanwhile: the newest is read)
      File.write(@path, theirs)
      assert page.("until", "#{picture} !== #{drawn.to_json}")
      page.("click", *page.("eval", "(() => { const r = #{SAY}.querySelector('button').getBoundingClientRect(); return [r.x + 5, r.y + 5]; })()"))
      assert_equal theirs, page.("eval", VALUE)
      assert_equal theirs, text
      page.("key", "z", "ctrl")
      assert_equal mine, page.("eval", VALUE)
      assert_equal [], page.("errors").grep_v(/409/) # (Chrome says every one of those)
    end
  end

  # What is run is the code as it was then: while the run before was on its
  # way, what was typed after the keys went with it.
  def test_typing_goes_on_while_a_run_is_on_its_way
    open_page do |page|
      hold_answers(page)
      page.("key", "Enter")
      page.("eval", "#{TA}.setSelectionRange(1e9, 1e9)")
      3.times do |i|
        page.("type", i.to_s.prepend("#"))
        page.("key", "Enter", "meta") unless i == 2
      end
      assert page.("until", "asked.length === 1")
      page.("eval", "letGo()")
      assert page.("until", "answered === 2")
      assert_equal ["#{PICTURE}#0", "#{PICTURE}#0#1"], page.("eval", "asked")
      assert_equal ["#{PICTURE}#0#1", "#{PICTURE}#0#1#2"], [text, page.("eval", VALUE)]
      refute page.("eval", LEAVE), "the last one was not run yet"
      page.("key", "Enter", "meta")
      wait_for { text == "#{PICTURE}#0#1#2" }
      assert_equal [], page.("errors")
    end
  end

  # The picture may come before the answer to the run. The code before it was
  # then taken for a late picture's, for good.
  def test_undone_outside_after_a_run
    open_page do |page|
      hold_answers(page)
      page.("key", "Enter")
      before = picture(page)
      last_line(page, "show square(30)")
      page.("key", "Enter", "meta")
      assert page.("until", "#{picture} !== #{before.to_json}")
      page.("eval", "letGo()")
      assert page.("until", "answered === 1")
      File.write(@path, PICTURE)
      assert page.("until", "#{VALUE} === #{PICTURE.to_json}"), "the file's, as nothing is written here"
      assert page.("eval", LEAVE)
      assert_equal [], page.("errors")
    end
  end

  # An empty file is one that says something else, too.
  def test_the_file_was_emptied_outside
    open_page do |page|
      page.("key", "Enter")
      page.("type", "# mine\n")
      drawn = picture(page)
      File.write(@path, "")
      page.("key", "Enter", "meta")
      assert page.("until", "!!#{SAY}.querySelector('button')")
      theirs = "require \"asobi\"\nshow star(6, 15)\n"
      File.write(@path, theirs)
      assert page.("until", "#{picture} !== #{drawn.to_json}")
      page.("eval", "#{SAY}.querySelector('button').click()")
      assert_equal theirs, page.("eval", VALUE), "the newest, not the empty one"
      assert_equal theirs, text
    end
  end

  # F, while that question is there: it stays (the keys of F took its place,
  # and one more run then wrote over the other text unasked).
  def test_a_question_stays_in_full_screen
    open_page do |page|
      page.("key", "Enter")
      page.("type", "# mine\n")
      File.write(@path, PICTURE.sub("12", "14"))
      page.("key", "Enter", "meta")
      assert page.("until", "!!#{SAY}.querySelector('button')")
      page.("key", "Escape")
      page.("key", "f")
      assert page.("until", FULL)
      page.("sleep", 300)
      assert_includes page.("eval", "#{SAY}.innerText"), Asobi::Say.text(:code_changed)
      page.("key", "f")
      assert page.("until", "!(#{FULL})")
      page.("sleep", 300)
      assert_equal true, page.("eval", "!!#{SAY}.querySelector('button')")
    end
  end

  # A button that was clicked keeps no keys: Space and Enter are the picture's
  # and the code's (Enter stopped the recording that the click had begun).
  def test_a_clicked_button_takes_no_keys
    open_page do |page|
      recording = 'document.querySelector(".asobi-recdot").classList.contains("asobi-on")'
      page.("move", 300, 300)
      page.("move", 310, 300)
      page.("sleep", 400)
      page.("click", *page.("eval", "(() => { const r = document.querySelector('.asobi-controls .asobi-btn').getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2]; })()"))
      assert_equal true, page.("eval", recording)
      page.("key", " ")
      assert_equal [true, "BODY"], page.("eval", "[#{recording}, document.activeElement.tagName]")
      page.("key", "Shift")
      page.("key", "Enter", "", 4) # (held down: it begins to write, and writes no lines)
      assert_equal [true, true, PICTURE], page.("eval", "[#{recording}, #{WRITING}, #{VALUE}]")
      page.("key", "Enter", "", 2)
      assert_equal PICTURE.count("\n") + 3, page.("eval", VALUE).count("\n"), "from then on it does"
      page.("eval", "document.querySelector('.asobi-controls .asobi-btn').click()")
    end
  end

  # Someone reads the middle of a long sketch: a line in view that changes does
  # not move it, one out of view is brought there.
  def test_a_save_from_outside_while_reading
    long = "#{(1..150).map { "a#{_1} = #{_1}\n" }.join}#{PICTURE}"
    box = "document.querySelector('.write .lines')"
    open_page(long) do |page|
      page.("key", "1")
      assert page.("until", "#{SHOWN} && #{box}.scrollHeight > 2 * #{box}.clientHeight")
      page.("eval", "#{box}.scrollTop = #{box}.scrollHeight / 2; 0")
      at = page.("eval", "#{box}.scrollTop")
      middle = "const b = #{box}, m = b.getBoundingClientRect(), y = m.y + m.height / 2"
      seen = page.("eval", "(() => { #{middle}; return [...b.querySelectorAll('.line')].find((l) => l.getBoundingClientRect().bottom > y).innerText.trim(); })()")
      near = long.sub(/^#{Regexp.escape(seen)}$/, "#{seen}0")
      File.write(@path, near)
      assert page.("until", "#{VALUE} === #{near.to_json}")
      assert_equal at, page.("eval", "#{box}.scrollTop"), "#{seen} was in view"
      far = near.sub("a2 = 2\n", "a2 = 22\n")
      File.write(@path, far)
      assert page.("until", "#{VALUE} === #{far.to_json}")
      assert_operator page.("eval", "#{box}.scrollTop"), :<, at / 2, "a2 was not"
      assert_equal [], page.("errors")
    end
  end

  # Runs one after the other of a sketch that takes its time: the pictures come
  # later than the code, and none of them puts back what it was made from.
  def test_quick_runs_of_a_slow_sketch
    slow = "require \"asobi\"\nsleep 0.4\nshow circle 1"
    open_page(slow) do |page|
      page.("eval", "window.was = []; #{TA}.addEventListener('input', () => was.push(#{VALUE})); 0")
      page.("key", "Enter")
      page.("eval", "#{TA}.setSelectionRange(1e9, 1e9)")
      drawn = picture(page)
      %w[0 1 2].each do |n|
        page.("type", n)
        page.("key", "Enter", "meta")
      end
      wait_for { text == "#{slow}012" }
      assert page.("until", "window.done ??= (() => { let n = #{picture}, same = 0; return () => { same = #{picture} === n && n !== #{drawn.to_json} ? same + 1 : 0; n = #{picture}; return same > 60; }; })(), done()")
      assert_equal %W[#{slow}0 #{slow}01 #{slow}012], page.("eval", "was")
    end
  end

  # The controls: the sliders with the arrows, and the tempo and the keys of
  # player.state() (put in here), which is not asked for when it isn't there.
  def test_the_controls
    open_page do |page|
      page.("key", "f")
      assert page.("until", FULL)
      page.("key", "Tab")
      hand = 'document.querySelector(".hand")'
      assert_equal [false, 1, "INPUT"], page.("eval", "[#{hand}.hidden, #{hand}.querySelectorAll('input').length, document.activeElement.tagName]")
      page.("key", "ArrowRight")
      assert_operator page.("eval", "+document.activeElement.value"), :>, 0
      page.("move", 300, 300)
      assert_equal [], page.("eval", AROUND)
      page.("eval", "__player.state = () => ({ bpm: 128.04, beat: performance.now() / 500, from: 'OSC', keys: [['q', true], ['w', false]] }); 0")
      assert page.("until", "#{hand}.querySelectorAll('kbd').length === 2")
      assert_match(/128 ● OSC +qwR record/, page.("eval", "#{hand}.textContent"))
      assert_equal %w[on] + [""], page.("eval", "[...#{hand}.querySelectorAll('kbd')].map((k) => k.className)")
      assert page.("until", "+#{hand}.querySelector('i').style.opacity < 0.3") && page.("until", "+#{hand}.querySelector('i').style.opacity > 0.7"), "the lamp"
      page.("key", "Tab")
      assert_equal [true, "asobi-corner", "BODY"], page.("eval", "[#{hand}.hidden, document.querySelector('.asobi-knobs').parentNode.className, document.activeElement.tagName]")
      assert_equal [], page.("errors")
    end
  end

  # The key: gone from the address, kept for the next time, needed.
  def test_the_key_and_a_window_without_it
    open_page do |page|
      assert_equal [@server.url, @server.own_url[-32..]], page.("eval", "[location.href, localStorage.asobiKey]")
      page.("go", @server.url)
      assert page.("until", "!!#{TA} && #{VALUE} !== ''")
      page.("key", "Enter")
      assert page.("eval", WRITING), "a reload, or another tab"
      page.("eval", "localStorage.clear()")
      page.("go", "#{@server.url}?again")
      assert page.("until", "!!#{TA} && #{VALUE} !== ''")
      page.("key", "Enter")
      assert page.("until", "!#{SAY}.hidden")
      assert_equal Asobi::Say.text(:code_no_key), page.("eval", "#{SAY}.innerText")
      refute page.("eval", WRITING)
      assert page.("until", SHOWN), "it can be read"
      page.("go", "#{@server.url}stage")
      assert page.("until", "!!document.querySelector('.asobi-root')")
      assert_nil page.("eval", TA), "a stage only shows it"
      assert_equal PICTURE, text
    end
  end

  # The address with the key, given to a window that is open already.
  def test_the_key_comes_into_an_open_window
    open_page do |page|
      page.("eval", "localStorage.clear()")
      page.("go", "#{@server.url}?again")
      assert page.("until", "!!#{TA} && #{VALUE} !== ''")
      page.("eval", "history.replaceState(null, '', '/')")
      page.("eval", "void setTimeout(() => { location.hash = #{@server.own_url[/#.*/].to_json}; }, 50)")
      assert page.("until", "localStorage.asobiKey === #{@server.own_url[-32..].to_json} && !!#{TA} && #{VALUE} !== ''")
      page.("key", "Enter")
      assert page.("eval", WRITING)
      assert_equal @server.url, page.("eval", "location.href")
    end
  end

  # asobi was stopped and started with another sketch, at the same port: the
  # tab of before shows the code of before, and that never gets into this one.
  def test_a_window_of_an_earlier_run
    open_page do |page|
      page.("key", "Enter")
      page.("type", "# mine\n")
      port = @server.port
      @server.stop
      @run.join(10)
      @path = File.join(@dir, "other.rb")
      File.write(@path, "show star\n")
      ready = Queue.new
      @run = Thread.new { Asobi::Live.run(@path, port:, open: false, out: StringIO.new) { ready << _1 } }
      @server = Timeout.timeout(20) { ready.pop }
      assert_equal port, @server.port
      page.("eval", "localStorage.asobiKey = #{@server.own_url[-32..].to_json}") # (as its new tab does)
      assert page.("until", "document.querySelector('#offline').hidden && !#{picture}.includes('ring')")
      page.("sleep", 1500)
      2.times do
        page.("key", "Enter", "meta")
        assert page.("until", "!#{SAY}.hidden")
        page.("sleep", 1600)
      end
      assert_equal Asobi::Say.text(:code_no_key), page.("eval", "#{SAY}.innerText")
      assert_equal "show star\n", text
      assert_includes page.("eval", VALUE), "# mine\n", "and nothing is lost here"
    end
  end

  # The fourth tab of earlier runs rests, and says why: nothing over that, and
  # nothing about waiting, for it asks no more.
  def test_a_window_too_many
    open_page do |page|
      agent = page.("eval", "navigator.userAgent")
      port = @server.port
      @server.stop
      @run.join(10)
      ready = Queue.new
      @run = Thread.new { Asobi::Live.run(@path, port:, open: false, out: StringIO.new) { ready << _1 } }
      @server = Timeout.timeout(20) { ready.pop }
      others = Array.new(Asobi::Live::OLD) do
        TCPSocket.new("127.0.0.1", port).tap { _1.write "GET /events HTTP/1.1\r\nHost: 127.0.0.1:#{port}\r\nUser-Agent: #{agent}\r\n\r\n" }
      end
      assert page.("until", RED)
      page.("sleep", 2500)
      assert_equal [Asobi::Say.text(:old_window), true],
                   page.("eval", "[document.querySelector('.asobi-error').textContent, document.querySelector('#offline').hidden]")
    ensure
      others&.each(&:close)
    end
  end

  # A long error is there to its end, also in a narrow window.
  def test_a_long_error_is_not_cut
    open_page do |page|
      page.("key", "c")
      assert page.("until", SHOWN)
      File.write(@path, "show circle.animate { |c, t| c.move(right: Time.now.to_f * 100) }\nshow circle.move(right: 10).pulse(speed: 3)\n")
      assert page.("until", "!#{SAY}.hidden")
      assert_equal true, page.("eval", "(() => { #{SAY}.style.maxWidth = '9em'; const s = #{SAY}; return s.clientHeight > 90 && s.scrollHeight <= s.clientHeight; })()")
    end
  end

  # controls: false: the code is only shown, and the keys go on working.
  def test_a_picture_without_controls
    without = PICTURE.sub(/(show.*)/, '\\1, controls: false')
    open_page(without) do |page|
      File.write(@path, without.sub("12", "11"))
      assert page.("until", "#{VALUE}.includes('circle(11)')")
      assert_equal true, page.("eval", "document.hasFocus() && #{SAY}.hidden"), "a save says nothing"
      page.("key", "Enter")
      assert page.("until", SHOWN)
      refute page.("eval", WRITING)
      assert_equal "controls: false", page.("eval", "#{SAY}.innerText"), "and it says why"
      page.("key", "c")
      assert page.("until", "!(#{SHOWN})")
      page.("key", "f")
      assert page.("until", FULL)
      other = PICTURE.sub("12", "13")
      File.write(@path, other)
      assert page.("until", "#{VALUE} === #{other.to_json}"), "the file's, as ever"
      page.("key", "Enter")
      assert page.("eval", WRITING), "and with the controls there, it can be written"
    end
  end

  # That was just written here: the next key is the end of writing, and no
  # letter. But what was begun before may be finished: there is no other way
  # to keep it.
  def test_controls_false_while_writing
    without = PICTURE.sub(/(show.*)/, '\\1, controls: false')
    gone = "#{picture}.includes('\"controls\":false')"
    open_page do |page|
      page.("key", "Enter")
      last_line(page, "show dot + ring, controls: false")
      page.("key", "Enter", "meta")
      assert page.("until", gone)
      page.("type", "f")
      assert_equal [without.chomp, false, false, "controls: false"], page.("eval", "[#{VALUE}, #{WRITING}, #{FULL}, #{SAY}.innerText]")

      File.write(@path, PICTURE)
      assert page.("until", "!#{gone}")
      page.("key", "Enter")
      page.("type", "# ")
      mine = page.("eval", VALUE)
      File.write(@path, without)
      assert page.("until", gone)
      page.("type", "mine")
      page.("key", "Enter", "meta")
      assert page.("until", "!!#{SAY}.querySelector('button')")
      page.("sleep", 1700)
      page.("key", "Enter", "meta")
      wait_for { text == mine.sub("# ", "# mine") }
      assert_equal [], page.("errors").grep_v(/409/)
    end
  end

  # A picture that names Enter has it; a click still begins to write.
  def test_a_picture_with_enter
    open_page(PICTURE.sub('"q"', '"Enter"')) do |page|
      page.("key", "c")
      page.("key", "Enter")
      refute page.("eval", WRITING)
      x, y = page.("eval", "(() => { const r = document.querySelector('.rows').getBoundingClientRect(); return [r.x + 20, r.y + 10]; })()")
      page.("click", x, y)
      assert page.("eval", WRITING)
      page.("key", "Enter")
      assert_equal PICTURE.count("\n") + 1, page.("eval", VALUE).count("\n"), "there it is a new line"
    end
  end

  # The letters that are seen (the rows) and those that are written (the
  # textarea, see-through): the caret has to be between the right two.
  def test_the_letters_are_in_the_same_places
    code = <<~RUBY
      # 日本語の長いコメント。花びらを八枚、扇のように広げて、全角と half-width を混ぜて、折り返しの位置がずれないか見るための長い長い一行です。mixed 幅
      flower = petal(40, 16).repeat(8).in_fan.colored(:crimson, :navy).spin(every: 8).scale(1.2).fade(to: 0.4) + circle(5).colored(:gold)
      \ttabbed\ttwice = 1 # tab
      #{"averyveryveryveryveryverylongword_" * 5} = 1
          deep = [1,   2,     3]#{" " * 130}# far
      絵文字🌸と café; a != b && c == d; e => f

      #{(1..60).map { "x#{_1} = #{_1} # 行 #{_1}" }.join("\n")}
      show circle
    RUBY
    open_page(code) do |page|
      %w[0 1].each do |mode|
        page.("key", "Escape")
        page.("key", mode)
        page.("key", "Enter")
        assert page.("until", SHOWN)
        # Both are the same letters in the same font and width: then they
        # break at the same places, if each is as high as the other.
        same = page.("eval", <<~JS)
          (() => {
            const t = #{TA}, r = document.querySelector(".rows"), a = t.getBoundingClientRect(), b = r.getBoundingClientRect(), s = getComputedStyle(t), q = getComputedStyle(r.querySelector(".text"));
            const near = (x, y) => Math.abs(x - y) < 0.1;
            return { place: near(a.x, b.x) && near(a.y, b.y) && near(a.width, b.width), high: t.scrollHeight === r.offsetHeight,
              still: t.scrollTop, style: ["fontFamily", "fontSize", "fontWeight", "letterSpacing", "tabSize", "whiteSpace", "overflowWrap", "lineHeight", "fontKerning", "textIndent"].filter((k) => s[k] !== q[k]) };
          })()
        JS
        assert_equal({ "place" => true, "high" => true, "still" => 0, "style" => [] }, same, mode)
        # The caret stays in the window from end to end.
        box = "document.querySelector('.write .lines')"
        page.("eval", "#{TA}.setSelectionRange(1e9, 1e9)")
        page.("key", "ArrowLeft")
        assert page.("until", "#{box}.scrollTop > #{box}.scrollHeight - #{box}.clientHeight - 90"), "down there"
        page.("eval", "#{TA}.setSelectionRange(1, 1)")
        page.("key", "ArrowLeft")
        assert page.("until", "#{box}.scrollTop < 90"), "up there"
        page.("wheel", 200, 400, 300)
        assert page.("until", "#{box}.scrollTop > 150"), "a wheel over the code"
      end
    end
  end

  private

  def text = File.read(@path, encoding: "UTF-8")

  # What the player shows now (with no +page+: what says so there).
  def picture(page = nil)
    page ? page.("eval", "__shown") : "__shown"
  end

  # The answers to what is run come only after letGo(). asked: the codes that
  # were run; answered: how many got their answer.
  def hold_answers(page)
    page.("eval", <<~JS)
      window.asked = [];
      window.answered = 0;
      const real = fetch, held = new Promise((r) => { window.letGo = r; });
      window.fetch = async (url, o) => {
        if (url !== "/code") return real(url, o);
        asked.push(JSON.parse(await o.body.text()).code);
        const answer = await real(url, o);
        await held;
        setTimeout(() => answered++);
        return answer;
      };
      0
    JS
  end

  # Writes +code+ in place of the last line that has something.
  def last_line(page, code)
    page.("eval", "(() => { const t = #{TA}, end = t.value.length; t.setSelectionRange(t.value.trimEnd().lastIndexOf('\\n') + 1, end); })()")
    page.("type", code)
  end

  def wait_for
    Timeout.timeout(20) { sleep 0.02 until yield }
  end

  # The live view of +code+, and its page; yields what asks that to do
  # something and gives its answer (web/write-check.mjs).
  def open_page(code = PICTURE)
    path = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR)
    node = path.map { File.join(_1, "node") }.find { File.executable?(_1) }
    skip "node is not installed" unless node
    File.write(@path, code)
    ready = Queue.new
    @run = Thread.new { Asobi::Live.run(@path, port: 0, open: false, out: StringIO.new) { ready << _1 } }
    @server = Timeout.timeout(20) { ready.pop }
    tool = IO.popen([node, File.expand_path("web/write-check.mjs", __dir__), @server.own_url], "r+", encoding: "UTF-8")
    answer = -> { Timeout.timeout(120) { tool.gets } }
    unless answer.call
      tool.close
      skip "Chrome or this node cannot run the page" if $?.exitstatus == 2
      flunk "the page did not open"
    end
    yield ->(*what) { tool.puts(JSON.generate(what)) || JSON.parse(answer.call) }
  ensure
    tool&.close unless tool&.closed?
  end
end
