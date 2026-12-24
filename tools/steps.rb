# frozen_string_literal: true

require "date"
require "json"
require "open3"

# How far people get in the playground and with shared sketches, from the
# totals the site keeps (functions/steps.js): rake site:steps.
#
#   DAYS=30 rake site:steps     the last 30 days (default: 7), today included
#
# It asks Cloudflare's database with wrangler (npx wrangler login once), or
# reads the rows as JSON from a file: ruby tools/steps.rb --rows rows.json
# (what `wrangler d1 execute asobi-steps --remote --json` prints).
module AsobiSteps
  DATABASE = "asobi-steps"
  ENTRIES = { "piece" => "作品から", "home" => "トップから", "doc" => "説明のページから", "link" => "外のリンクから", "plain" => "何も持たずに" }.freeze
  TIMES = { "10s" => "10秒まで", "1m" => "1分まで", "5m" => "5分まで", "later" => "それより後" }.freeze
  FEW = 100 # below this many, a share says little

  module_function

  def query(from) = "SELECT day, what, entry, lang, time, n FROM steps WHERE day >= '#{from.iso8601}' ORDER BY day"

  # The rows in what wrangler prints.
  def rows(json)
    data = JSON.parse(json)
    data = data.flat_map { _1.key?("results") ? _1["results"] : [_1] } if data.is_a?(Array)
    data
  end

  def fetch(from)
    out, err, status = Open3.capture3("npx", "wrangler", "d1", "execute", DATABASE, "--remote", "--json", "--command", query(from))
    abort "wrangler could not read #{DATABASE}:\n#{err}#{out}" unless status.success?
    rows(out)
  end

  # How many times +what+ was taken, by visits that came in by one of +entries+.
  def count(rows, what, entries) = rows.sum { _1["what"] == what && entries.include?(_1["entry"]) ? _1["n"] : 0 }

  def report(rows, from:, to:)
    play = ENTRIES.keys
    out = ["asobi の使われ方：#{from.strftime("%-m/%-d")}〜#{to.strftime("%-m/%-d")}（日本時間、1回の訪問で各1回まで）", ""]
    opened = count(rows, "open", play)
    out << "■ 遊び場（Remix で来た人は下の段）"
    out << line("開いた", opened)
    ENTRIES.each { |entry, name| (n = count(rows, "open", [entry])).positive? && out << line("  #{name}", n) }
    out << line("コードを変えて絵が出た", count(rows, "code", play), opened, "開いた")
    out << line("つまみ・スイッチを動かした", count(rows, "knobs", play), opened, "開いた")
    out << line("リンクをコピーした", count(rows, "copy", play), opened, "開いた")
    out << line("X の投稿画面を開いた", count(rows, "x", play), opened, "開いた")

    seen, remixed = count(rows, "view", ["shared"]), count(rows, "open", ["remix"])
    out << "" << "■ 共有された作品"
    out << line("見た", seen)
    out << line("Remix した", remixed, seen, "見た")
    out << line("コードを変えて絵が出た", count(rows, "code", ["remix"]), remixed, "Remix した")
    out << line("つまみ・スイッチを動かした", count(rows, "knobs", ["remix"]), remixed, "Remix した")
    out << line("また共有した（コードを変えて）", count(rows, "share_code", ["remix"]), remixed, "Remix した")
    out << line("また共有した（つまみだけ変えて）", count(rows, "share_knobs", ["remix"]), remixed, "Remix した")
    out << line("また共有した（変えずに）", count(rows, "share_same", ["remix"]), remixed, "Remix した")

    first = rows.select { _1["what"] == "code" }
    unless first.empty?
      times = TIMES.map { |time, name| "#{name} #{first.sum { |r| r["time"] == time ? r["n"] : 0 }}" }
      out << "" << "■ 来てから、コードを変えて絵が出るまで" << "  #{times.join("・")}"
    end
    out << "" << "数が少ないので、割合の上がり下がりはまだ当てになりません。" if [opened, seen].min < FEW
    out.join("\n")
  end

  # "コードを変えた   14 件   12%（開いた 120 のうち）"
  def line(name, n, of = nil, what = nil)
    wide = name.each_char.sum { _1.bytesize > 1 ? 2 : 1 }
    share = of&.positive? ? "  #{(100.0 * n / of).round}%（#{what} #{of} 件のうち）" : ""
    "  #{name}#{" " * [36 - wide, 1].max}#{n.to_s.rjust(5)} 件#{share}"
  end

  def main(argv)
    days = Integer(ENV.fetch("DAYS", "7"))
    to = (Time.now.utc + 9 * 3600).to_date
    from = to - (days - 1)
    rows = argv.first == "--rows" ? rows(File.read(argv[1], encoding: "UTF-8")).select { _1["day"] >= from.iso8601 } : fetch(from)
    puts report(rows, from:, to:)
  end
end

AsobiSteps.main(ARGV) if $PROGRAM_NAME == __FILE__
