# frozen_string_literal: true

require "yaml"
require "digest"

# The list of every sketch and snippet that ships. It needs no asobi at all,
# so the same list is read by every process that takes part in a check.
#
# An item is a Hash:
#   id:     a stable name, like "examples/flower.rb" or "words.yml: circle, example 1"
#   kind:   :file (run with Sketch.evaluate, like docs/readme/tools/reel.rb)
#           or :code (run with Sketch.run, like site/build.rb)
#   path:   for :file, the sketch file; code: for :code, the Ruby text
#   source: the group it is counted under
module Golden
  ROOT = File.expand_path("../..", __dir__)
  DATA = File.join(ROOT, "site", "data")
  SONG = File.join(ROOT, "examples", "reactions", "beat.wav")
  # The site's photo, for image "marbles.jpg", and a drawing for image "logo.svg".
  PHOTO = File.join(ROOT, "examples", "reactions", "marbles.jpg")
  LOGO = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"><circle cx="5" cy="5" r="4"/></svg>'
  FILE_GLOBS = {
    "examples" => "examples/*.rb",
    "showcase" => "examples/showcase/*.rb",
    "reactions" => "examples/reactions/*.rb"
  }.freeze

  module_function

  def yaml(name) = YAML.safe_load_file(File.join(DATA, "#{name}.yml"), permitted_classes: [], aliases: false)

  # The site shows a sketch with its require line (AsobiSite.display_code).
  def display_code(code) = code.start_with?("require") ? code : "require \"asobi\"\n\n#{code}"

  def items
    list = file_items + yaml_items
    seen = {}
    # The same code listed twice (the site runs it once) is one item.
    list.each_with_object([]) do |item, out|
      key = item[:code] || item[:path]
      if (first = seen[key])
        first[:also] << item[:id]
      else
        seen[key] = item
        item[:also] ||= []
        out << item
      end
    end
  end

  def file_items
    FILE_GLOBS.flat_map do |source, glob|
      Dir.glob(File.join(ROOT, glob)).sort.map do |path|
        { id: path.delete_prefix("#{ROOT}/"), kind: :file, path:, source:, also: [] }
      end
    end
  end

  def yaml_items
    items = []
    add = lambda do |source, id, code|
      items << { id: "#{source}.yml: #{id}", kind: :code, code:, source: "#{source}.yml", also: [] }
    end
    home = yaml("home")
    add.("home", "hero_code", display_code(home["hero_code"]))
    yaml("guide").each do |chapter|
      chapter["steps"].each_with_index do |step, i|
        add.("guide", "#{chapter["id"]}, step #{i + 1}", step["code"]) if step["code"]
      end
    end
    yaml("words").each do |word|
      word["examples"].each_with_index { |ex, i| add.("words", "#{word["word"]}, example #{i + 1}", ex["code"]) }
    end
    yaml("examples").each { |ex| add.("examples", ex["id"], display_code(ex["code"])) }
    Array(home["steps"]).each_with_index { |st, i| add.("home", "steps, step #{i + 1} (#{st["word"]})", st["code"]) }
    Array(home.dig("cycle", "sides")).each_with_index { |s, i| add.("home", "cycle, side #{i + 1}", s["code"]) }
    Array(home.dig("cycle", "conversions")).each_with_index { |c, i| add.("home", "cycle, conversion #{i + 1}", c["code"]) }
    items
  end

  # A file-system safe, unique name for an item.
  def slug(item)
    base = item[:id].gsub(/[^\w.()-]+/, "_")[0, 80]
    "#{base}-#{Digest::SHA1.hexdigest(item[:id])[0, 6]}"
  end
end
