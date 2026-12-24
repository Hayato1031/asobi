# frozen_string_literal: true

require_relative "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require_relative "../site/build"
require_relative "../tools/steps"

# How far a visit gets (site/assets/steps.js, functions/steps.js,
# tools/steps.rb): DESIGN.md section 11, 「どこまで進んだかの件数」.
class StepsTest < Minitest::Test
  FIXTURES = File.expand_path("site/fixtures", __dir__)
  CHECK = File.expand_path("web/steps-check.mjs", __dir__)
  FUNCTION = File.expand_path("../functions/steps.js", __dir__)
  CODES = {
    dial: "show square(30).colored(:red).pulse(to: 2).by(:slider, :size)\n",
    pad: "show square(60).colored(:red).spin.when_pressed(\"1\", toggle: true)\n",
    red: "show square(60).colored(:red)\n", blue: "show square(60).colored(:blue)\n",
    mistake: "show square(60).colord(:red)\n"
  }.freeze

  def node! = AsobiSite.node || skip("node is not installed")

  def made(code)
    Dir.mktmpdir do |dir|
      file = File.join(dir, "play.rb")
      File.write(file, code)
      Asobi::Reel.json(Asobi::Sketch.evaluate(file))
    end
  end

  # What the pages told in Chrome (test/web/steps-check.mjs).
  def seen
    said, err, status = @@ran ||= run_visits
    skip "Chrome is not installed (set CHROME=/path/to/chrome)" if status.exitstatus == 2
    skip "this node has no node:sqlite (22.13 or newer has)" if status.exitstatus == 3
    assert status.success?, err
    @@seen ||= JSON.parse(said)
  end

  def run_visits
    Dir.mktmpdir("asobi-steps-test") do |dir|
      out = File.join(dir, "out")
      AsobiSite::Builder.new(data: FIXTURES, out:, log: nil).build
      config = JSON.parse(File.read(File.join(out, "playground.html"), encoding: "UTF-8")[%r{id="play-config">(.*?)</script>}m, 1])
      flower = AsobiSite.display_code(AsobiSite::Content.new(FIXTURES).examples.first["code"])
      answers = (CODES.values_at(:dial, :pad, :red, :blue) + [config["defaultCode"], flower]).to_h { [_1, made(_1)] }
      answers[CODES[:mistake]] = JSON.generate(error: "play.rb:1  no colord", code: CODES[:mistake])
      file = File.join(dir, "answers.json")
      File.write(file, JSON.generate(answers))
      capture3_utf8({ "CODES" => JSON.generate(CODES) }, AsobiSite.node, CHECK, out, file)
    end
  end

  def visit(name) = seen["visits"].fetch(name)

  def setup
    super
    node!
  end

  # The three visits the list asks for, each counting only the steps it took.
  def test_each_visit_counts_the_steps_it_took_once
    assert_equal ["view shared ja 1"], visit("looks")
    assert_equal ["copy remix ja 1", "knobs remix ja 1", "open remix ja 1", "share_knobs remix ja 1", "view shared ja 1"], visit("moves a slider, shares")
    # also after a reload, more changes and the other language
    assert_equal ["code remix en 1", "copy remix en 1", "open remix en 1", "share_code remix en 1", "view shared en 1", "x remix en 1"],
                 visit("changes the code, shares")
    assert_equal %w[open view], seen["mistake"], "a mistake is no picture"
    assert_empty seen["errors"]
  end

  def test_what_a_hand_did_before_remix_goes_along
    assert_equal ["view"], seen["beforeRemix"], "on the shared page itself it is no step"
    assert_equal ["knobs remix en 1", "open remix en 1", "share_knobs remix en 1", "view shared en 1", "x remix en 1"], visit("moves a slider before Remix")
    assert_equal ["open remix en 1", "view shared en 1"], visit("goes back and to Remix again")
    assert_equal ["view shared en 2"], visit("two sketches in one tab"), "another sketch is another visit"
    assert_equal ["open plain en 1", "open remix en 1"], visit("starts afresh after Remix")
  end

  def test_the_playground_knows_the_door_and_what_a_hand_did
    assert_equal ["knobs remix en 1", "open remix en 1"], visit("presses a switch")
    assert_equal ["copy link en 1", "open link en 1", "share_same link en 1"], visit("shares as it is")
    assert seen["undone"]
    assert_equal ["open piece en 1"], visit("comes from a piece, undoes"), "the first run, and the same code again, are no change"
    assert_nil seen["agent"]
    assert_equal ["open plain en 1"], visit("an agent runs code"), "no hand wrote it"
  end

  def test_the_owner_and_programs_are_not_counted
    assert_equal ["このブラウザーは、もう数えません。", ""], seen["off"]
    assert_empty visit("is not to be counted")
    assert_equal "This browser is counted again.", seen["on"]
    assert_equal ["open plain en 1"], visit("is counted again")
    assert seen["program"]
    assert_empty visit("a program")
  end

  # Four names, and an address without its sketch: nothing else leaves the page.
  def test_no_code_link_or_setting_is_sent
    refute_empty seen["told"]
    seen["told"].each do |sent|
      step = JSON.parse(sent["body"])
      assert_equal %w[entry lang time what], step.keys.sort
      step.each_value { assert_match(/\A[a-z0-9_]{1,11}\z/, _1) }
      assert_match(%r{\A(/ja)?/(view|remix|playground)(\?count=on)?\z}, sent["referer"])
      assert_equal ["/steps", 204], sent.values_at("url", "status")
    end
    assert_equal "10s", seen["day"]["time"]
  end

  def test_every_page_that_counts_names_the_site
    Dir.mktmpdir do |out|
      AsobiSite::Builder.new(data: FIXTURES, out:, log: nil).build
      %w[playground remix view ja/playground ja/remix ja/view].each do |page|
        assert_match(%r{/steps\.js" data-site="https://asobi\.myura\.me" defer>}, File.read(File.join(out, "#{page}.html"), encoding: "UTF-8"), page)
      end
      refute_includes File.read(File.join(out, "index.html"), encoding: "UTF-8"), "/steps.js"
    end
  end

  # ---- /steps ----------------------------------------------------------------------

  def test_the_function_keeps_only_steps_it_knows
    good = { what: "copy", entry: "remix", lang: "ja", time: "1m" }
    bad = [good.merge(what: "nope"), good.merge(what: "view"), good.merge(entry: "shared"), good.merge(entry: "toString"), good.merge(lang: "fr"),
           good.merge(time: "3 s"), good.merge(code: "show circle"), good.except(:time), good.merge(what: ["copy"]), [good], nil, "copy"].map { JSON.generate(_1) }
    bad += ["", "{", JSON.generate(good) + " " * 200]
    script = <<~JS
      const m = await import(process.argv[1]);
      const c = JSON.parse(require("fs").readFileSync(0, "utf8"));
      const rows = [], STEPS = { prepare: () => ({ bind: (...v) => ({ run: async () => { rows.push(v); } }) }) };
      const broken = { prepare: () => { throw new Error("full"); } };
      const post = async (body, env, origin = "https://asobi.myura.me") => (await m.onRequestPost({
        request: new Request("https://asobi.myura.me/steps", { method: "POST", body, headers: { Origin: origin } }), env })).status;
      const out = { good: await post(c.good, { STEPS }), bad: [] };
      for (const body of c.bad) out.bad.push(await post(body, { STEPS }));
      out.elsewhere = await post(c.good, { STEPS }, "https://example.com");
      out.noDatabase = await post(c.good, {});
      out.broken = await post(c.good, { STEPS: broken });
      out.rows = rows;
      out.days = ["2026-12-24T14:59:59Z", "2026-12-24T15:00:00Z"].map((t) => m.dayOf(Date.parse(t)));
      console.log(JSON.stringify(out));
    JS
    script = "import { createRequire } from 'node:module'; const require = createRequire('file:///');\n#{script}"
    out, err, status = capture3_utf8(node!, "--input-type=module", "-e", script, "file://#{FUNCTION}", stdin_data: JSON.generate(good: JSON.generate(good), bad:))
    assert status.success?, err
    got = JSON.parse(out)
    assert_equal 204, got["good"]
    assert_equal [400] * bad.size, got["bad"]
    assert_equal [403, 204, 503], got.values_at("elsewhere", "noDatabase", "broken")
    assert_equal 1, got["rows"].size
    assert_equal %w[copy remix ja 1m], got["rows"].first.drop(1)
    assert_equal %w[2026-12-24 2026-12-25], got["days"], "a day in Japan"
  end

  # ---- rake site:steps -----------------------------------------------------------------

  def test_the_report_gives_the_numbers_with_every_share
    rows = [["open", "plain", 8], ["open", "piece", 2], ["code", "piece", 1], ["knobs", "plain", 2], ["copy", "piece", 1],
            ["view", "shared", 4], ["open", "remix", 2], ["code", "remix", 1], ["share_code", "remix", 1]].map do |what, entry, n|
      { "day" => "2026-12-24", "what" => what, "entry" => entry, "lang" => "ja", "time" => "1m", "n" => n }
    end
    # as wrangler prints them
    report = AsobiSteps.report(AsobiSteps.rows(JSON.generate([{ results: rows, success: true }])), from: Date.new(2026, 12, 18), to: Date.new(2026, 12, 24))
    assert_includes report, "12/18〜12/24"
    assert_match(/■ 遊び場.*\n  開いた +10 件\n    作品から +2 件\n    何も持たずに +8 件\n  コードを変えて絵が出た +1 件  10%（開いた 10 件のうち）/, report)
    assert_match(/  見た +4 件\n  Remix した +2 件  50%（見た 4 件のうち）\n  コードを変えて絵が出た +1 件  50%（Remix した 2 件のうち）/, report)
    assert_match(/また共有した（変えずに） +0 件  0%/, report)
    assert_includes report, "1分まで 2・"
    assert_includes report, "まだ当てになりません"
    assert_match(/  見た +0 件\n  Remix した +0 件\n/, AsobiSteps.report([], from: Date.new(2026, 12, 24), to: Date.new(2026, 12, 24)), "no share of nothing")
  end
end
