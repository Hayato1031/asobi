# frozen_string_literal: true

require "test_helper"
require "json"
require_relative "../tools/canvas/whole"

# docs/canvas-reel-v1.md, the format written down for people who make Reels
# without asobi's Ruby, says what the check does (lib/asobi/web/check.js):
#
#   - every ```json example passes, put over the smallest Reel as the page says
#   - every message in its table of errors is what its example gets
#   - its tables name the fields, words, turns, nodes, shapes, effects, letters
#     and limits check.js has: no fewer, no others, the same ones required
#
# When a field is added to check.js, this fails until the page (and its
# "Changes") says so.
class ReelSpecTest < Minitest::Test
  PAGE = File.expand_path("../docs/canvas-reel-v1.md", __dir__)
  CHECK = File.expand_path("../lib/asobi/web/check.js", __dir__)
  TEXT = File.read(PAGE, encoding: "UTF-8")
  SOURCE = File.read(CHECK, encoding: "UTF-8")
  EXAMPLES = TEXT.scan(/^```json\n(.*?)^```$/m).flatten.map { JSON.parse(_1) }
  SMALLEST = EXAMPLES.first
  # Answers each Reel of a list: "ok", or the error's name and message; then AsobiCheck's limits.
  ASK = <<~JS
    const check = require(process.argv[1]);
    const reels = JSON.parse(require("fs").readFileSync(0, "utf8"));
    const answers = reels.map((r) => {
      try { check.reel(r); return "ok"; } catch (e) { return e.name + ": " + e.message; }
    });
    const limits = Object.fromEntries(Object.entries(check).filter(([k]) => k.startsWith("MAX_")));
    process.stdout.write(JSON.stringify({ answers, limits }));
  JS
  NODES = %w[draw group move place look use word frames hole react later tiles].freeze

  def ask(reels)
    node = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) }
    node || skip("node is not installed")
    out, err, status = capture3_utf8(node, "-e", ASK, CHECK, stdin_data: JSON.generate(reels))
    assert status.success?, err
    JSON.parse(out)
  end

  # The rows of the table under +heading+ whose first column is named +column+, as lists of cells.
  def table(heading, column)
    part = TEXT[/^\#{2,3} #{Regexp.escape(heading)}\n(.*?)(?=^\#{2,3} |\z)/m, 1] or flunk "no part called #{heading}"
    rows = part[/^\| #{Regexp.escape(column)} \|.*?\n\|[-|]+\|\n((?:\|.*\n)+)/, 1] or flunk "no table of #{column} in #{heading}"
    rows.lines.map { |row| row.strip.delete_prefix("|").delete_suffix("|").split("|").map(&:strip) }
  end

  def named(heading, column) = table(heading, column).map { |row| row[0][/\A`([^`]+)`/, 1] }

  def ticked(cell) = cell.to_s.scan(/`([^`]+)`/).flatten

  # check.js's fields("name:type name:?type ...") called +name+: { name => required }.
  def fields(name)
    spec = SOURCE[/var #{name} = fields\((.*?)\);/m, 1] or flunk "check.js has no #{name}"
    read(spec.scan(/"([^"]*)"/).join)
  end

  def read(spec) = spec.split.to_h { |field| field.split(":", 2).then { |name, type| [name, !type.start_with?("?")] } }

  # check.js's WORDS or TURNS: { name => { field => required } }.
  def kinds(name)
    spec = SOURCE[/var #{name} = \{ __proto__: null,(.*?)\};/m, 1] or flunk "check.js has no #{name}"
    spec.scan(/(\w+): "([^"]*)"/).to_h { |kind, list| [kind, read(list)] }
  end

  def test_every_example_passes
    assert_operator EXAMPLES.size, :>=, 14
    answers = ask(EXAMPLES.map { SMALLEST.merge(_1) })["answers"]
    EXAMPLES.zip(answers) { |example, answer| assert_equal "ok", answer, JSON.generate(example)[0, 200] }
  end

  def test_the_smallest_reel_has_the_required_fields_only
    assert_equal fields("TOP").select { _2 }.keys.sort, SMALLEST.keys.sort
    assert_includes TEXT, "All #{SMALLEST.size} fields are required"
  end

  def test_every_error_is_what_its_example_gets
    rows = table("When a Reel is refused", "Message (after `Canvas reel: `)")
    reels = rows.map do |message, example, _|
      left = example[/\Aleave out `(\w+)`/, 1]
      next SMALLEST.except(left) if left

      SMALLEST.merge(JSON.parse(example[/\A`(.*)`\z/, 1] || flunk("no example for #{message}")))
    end
    answers = ask(reels)["answers"]
    rows.zip(answers) { |row, answer| assert_equal "AsobiCheckError: Canvas reel: #{row[0].delete("`")}", answer, row[1] }
  end

  def test_the_fields_are_check_js_s
    rows = table("Fields of the Reel", "Field")
    assert_equal fields("TOP"), rows.to_h { [_1[0].delete("`"), _1[1] == "yes"] }
    assert_equal fields("LOOK").keys, named("Looks", "Field")
    assert_equal fields("LAYER").keys, named("The `look` node", "Field")
    assert_equal fields("VALUES").keys, named("Values", "Field of `values`")
    assert_equal fields("PART"), table("Frames", "Field of a part").to_h { [_1[0].delete("`"), _1[1] == "yes"] }
    assert_equal fields("SCREEN").keys, named("Screen effects", "Field")
    assert_equal fields("SONG").keys, ticked(TEXT[/^`\{ "id".*?`/]).first.scan(/"(\w+)":/).flatten
    assert_equal fields("IMAGE").keys, ticked(TEXT[/each as `\{ "id".*?`/]).first.scan(/"(\w+)":/).flatten
  end

  def test_the_words_are_check_js_s
    words = table("Motion", "Word").to_h do |word, required, optional, _|
      [word.delete("`"), ticked(required).to_h { [_1, true] }.merge(ticked(optional).to_h { [_1, false] })]
    end
    assert_equal kinds("WORDS"), words
    every = table("Motion", "Field").to_h { [_1[0].delete("`"), _1[1] == "yes"] }
    shared = SOURCE[/WORDS\[k\] = fields\("([^"]*)"/, 1]
    assert_equal read(shared).sort, every.sort
  end

  def test_the_turns_are_check_js_s
    turns = kinds("TURNS")
    rows = table("Reactions", "`turn`").to_h { |turn, required, optional, _| [turn.delete("`"), [ticked(required), ticked(optional)]] }
    assert_equal turns.keys.sort, rows.keys.sort
    rows.except("value").each do |turn, (required, optional)|
      assert_equal turns[turn].select { _2 }.keys, required, turn
      more = %w[sound note send] + (%w[click key midi].include?(turn) ? %w[toggle] : [])
      assert_equal (turns[turn].reject { _2 }.keys + more).sort, optional.sort, turn
    end
    sources = table("Values", "Source")
    assert_equal turns["value"].keys.sort, (sources.flat_map { |s, _, with| ticked(s) + ticked(with) } - ["toggle"]).uniq.sort
  end

  def test_the_nodes_shapes_gradients_and_effects_are_check_js_s
    first = ->(heading, column) { table(heading, column).map { _1[0][/\["(\w+)"/, 1] }.uniq.sort }
    walked = SOURCE[/switch \(isArray\(x\) && x\[0\]\) \{(.*?)default:/m, 1].scan(/case "(\w+)"/).flatten
    assert_equal (walked + fields("NODES").keys).sort, first.("Nodes: the scene", "Node")
    assert_equal NODES.sort, first.("Nodes: the scene", "Node")
    assert_equal fields("SHAPES").keys.sort, first.("Shapes", "Shape")
    assert_equal fields("GRADIENTS").keys.sort, first.("Gradients", "Gradient")
    assert_equal fields("EFFECTS").keys.sort, first.("The `look` node", "Effect")
  end

  # The names a value is one of (an ease, a blend, a sound ...) are all on the page, in a row or a line that lists them.
  def test_the_names_are_check_js_s
    lists = SOURCE.scan(/^    \w: word\(\/\^\(([a-z_|]+)\)\$\//).flatten.map { _1.split("|") }
    assert_equal 7, lists.size, "a rule, the blends, sounds, ears, sources of from, sides of a sound and eases"
    lists.each do |names|
      assert TEXT.lines.any? { |line| (names - line.scan(/"(\w+)"/).flatten).empty? }, "no line lists #{names.join(", ")}"
    end
    origins = TEXT[/^A text's `origin`.*$/].scan(/"(\w+)"/).flatten
    assert_equal %w[bottom bottom_left bottom_right center left right top top_left top_right], origins.sort
  end

  # w never reaches a message: a kind of word or react says its own.
  def test_the_letters_are_check_js_s
    plain = SOURCE[/var PLAIN = \{(.*?)^  \};/m, 1].scan(/^    "?([^\s"])"?: /).flatten
    assert_equal (plain - %w[w]).sort, named("When a Reel is refused", "Letter").sort
  end

  # The page's way to read a track (its table of examples, and its JavaScript) reads what check.js reads.
  def test_the_way_to_read_a_track_is_check_js_s
    node = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR).map { File.join(_1, "node") }.find { File.executable?(_1) } || skip("node is not installed")
    rows = TEXT[/^\| Track \| Numbers \|\n\|[-|]+\|\n((?:\|.*\n)+)/, 1].lines.map { |row| row.match(/\A\| `(.*?)` \| (.*) \|\n\z/).captures }
    assert_operator rows.size, :>=, 4
    random = Random.new(1)
    tracks = rows.map(&:first) + Array.new(200) do |i|
      all = Array.new(random.rand(1..30)) { random.rand(3).zero? ? 0 : random.rand(-1_000_000..1_000_000) }
      WholeReel.text(i.zero? ? [(2**31) - 1, -(2**31)] : all, way: i.zero? ? 0 : random.rand(3), unit: [1, 1000].sample(random:))
    end
    script = <<~JS
      #{TEXT[/^```js\n(function readTrack.*?)^```$/m, 1] || flunk("no readTrack on the page")}
      const check = require(process.argv[1]), reel = JSON.parse(require("fs").readFileSync(0, "utf8"));
      const numbers = check.reel(reel).T["#"].map((t) => Array.from(t, (x) => x / t.u));
      process.stdout.write(JSON.stringify([reel.tracks.map(readTrack), numbers]));
    JS
    out, err, status = capture3_utf8(node, "-e", script, CHECK, stdin_data: JSON.generate(SMALLEST.merge("tracks" => tracks)))
    assert status.success?, err
    page, check = JSON.parse(out)
    assert_equal check, page
    assert_equal rows.map { _2.split(", ").map(&:to_f) }, check.first(rows.size)
    assert_equal tracks.map { WholeReel.numbers(_1) }, check
  end

  def test_the_limits_are_check_js_s
    limits = table("Limits", "Limit").to_h { [_1[0].delete("`"), _1[1].delete(",").to_i] }
    assert_equal ask([])["limits"], limits
  end

  def test_its_links_lead_somewhere
    slugs = TEXT.scan(/^\#{2,3} (.*)$/).flatten.map { _1.downcase.gsub(/[^\p{L}\p{N} _-]/, "").tr(" ", "-") }
    TEXT.scan(/\]\(#([^)]+)\)/).flatten.each { assert_includes slugs, _1 }
    (TEXT.scan(/\]\((?!#|https?:)([^)]+)\)/) + TEXT.scan(/src="(?!https?:)([^"]+\.png)"/)).flatten.each do |path|
      assert_path_exists File.expand_path(path, File.dirname(PAGE))
    end
  end
end
