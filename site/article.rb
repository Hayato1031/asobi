# frozen_string_literal: true

require "yaml"

module AsobiSite
  # A tutorial at /learn/SLUG: site/data/learn/SLUG/en.md and ja.md, with its
  # pictures beside them. Each file starts with its title and description
  # (YAML between two lines of ---), and the rest is Markdown. The page is made
  # from it (ArticleView), and so is its Markdown twin.
  #
  # The Markdown these pages know is only what they use, and anything else stops
  # the build, so no line ever comes out as something it was not meant to be:
  # ## and ### headings, paragraphs, lists (one inside another, too), tables,
  # pictures on lines of their own, code between ``` lines; and in the text
  # `code`, **strong**, *em* and [links](guide#install). A link goes to a page of
  # this site by its name, or to https://...
  #
  # ```ruby that starts with require "asobi" is a whole program. The build runs
  # it like every example of the site, and the page has a link that opens it in
  # the playground. A word after ruby changes that:
  #   top     its picture is also the one at the top of the page and in its card
  #   local   it needs a real computer (it writes a file): no link
  #   sketch  not run and no link: it needs something the site does not have
  #
  # ![what it shows](art) is the picture of the program above it, live.
  # ![what it shows](05.webp) is a file beside the text; the lines right under a
  # picture are its caption.
  class Article
    SLUG = /\A[a-z]+(?:-[a-z]+)*\z/ # functions/_middleware.js knows the same letters
    WORDS = %w[top local sketch].freeze
    INLINE = /`([^`]+)`|\*\*(.+?)\*\*|\*([^*\s](?:[^*]*[^*\s])?)\*|\[((?:`[^`]*`|[^\]`])+)\]\(([^)\s]+)\)/
    PICTURE = /\A!\[([^\]]+)\]\(([^)\s]+)\)\s*\z/
    LISTED = /\A( *)(-|\d+\.) +(.*)/

    # One block of the text. kind: :heading (level, text), :text, :code (code,
    # lang, words), :picture (text, file, caption, code: the program it shows),
    # :table (rows) or :list (items: [text, blocks], ordered).
    Block = Struct.new(:kind, :level, :text, :code, :lang, :words, :file, :caption, :rows, :items, :ordered, keyword_init: true) do
      def program? = kind == :code && lang == "ruby" && code.start_with?("require \"asobi\"\n")
      def runs? = program? && !words.include?("sketch")
      def opens? = runs? && !words.include?("local")
    end

    attr_reader :slug, :dir

    # Every tutorial in the folder +dir+, by name; none when there is no folder.
    def self.all(dir)
      Dir.children(dir).select { File.directory?(File.join(dir, _1)) }.sort.map { new(File.join(dir, _1)) }
    rescue Errno::ENOENT
      []
    end

    def initialize(dir)
      @dir = dir
      @slug = File.basename(dir)
      raise BuildError, "#{here}: the folder's name should be like generative-art (it is the page's address)" unless @slug.match?(SLUG)

      @texts = LANGUAGES.keys.to_h { |lang| [lang, read(lang)] }
      check
    end

    def page = "learn/#{slug}"
    def title(lang) = @texts[lang][:title]
    def description(lang) = @texts[lang][:description]
    def blocks(lang) = @texts[lang][:blocks]

    # Its name without "Tutorial: ", for a list of tutorials.
    def name(lang) = title(lang).sub(/\A(?:Tutorial: |チュートリアル：)/, "")

    # The programs to run, and the one whose picture stands for the page. The
    # same in both languages (check).
    def programs = blocks(:en).select(&:runs?).map(&:code)
    def top = blocks(:en).find { _1.runs? && _1.words.include?("top") }.code

    # Its picture files, and the size of one as [width, height].
    def pictures = LANGUAGES.keys.flat_map { |lang| blocks(lang).filter_map(&:file) }.uniq.map { File.join(dir, _1) }

    # A plain lossy WebP says its size in its first frame, and a SVG that asobi
    # saved in its first tag.
    def size(file)
      head = File.binread(File.join(dir, file), 400)
      return head[/\A<svg [^>]*>/].scan(/ (?:width|height)="(\d+)"/).flatten.map(&:to_i) if file.end_with?(".svg")
      raise BuildError, "#{here}: #{file} should be a plain lossy WebP" unless head.start_with?("RIFF") && head[8, 8] == "WEBPVP8 "

      head.unpack("x26v2").map { _1 & 0x3fff }
    end

    # The whole text as Markdown to read away from the site: every address is
    # whole, and what only this site understands is gone. The block gets the
    # address of a page's name ("guide", "install") and the one of a picture's file.
    def markdown(lang, picture_url:)
      text = @texts[lang][:source].gsub(/^!\[[^\]]+\]\(art\)\n\n?/, "")
      text = text.gsub(/^(!\[[^\]]+\]\()([^)\s]+)\)/) { "#{$1}#{picture_url}/#{$2})" }
      text = text.gsub(/^```ruby .*$/, "```ruby")
      text = text.gsub(/(?<!!)(\[(?:`[^`]*`|[^\]`\n])+\]\()(?!https:)([^)#\s]+)(#[^)\s]+)?\)/) { "#{$1}#{yield $2}#{$3})" }
      "# #{title(lang)}\n\n#{text.strip}\n"
    end

    private

    def here = "site/data/learn/#{@slug}"

    def read(lang)
      at = "#{here}/#{lang}.md"
      whole = File.read(File.join(dir, "#{lang}.md"), encoding: "UTF-8")
      head, text = whole.match(/\A---\n(.*?)\n---\n(.*)\z/m)&.captures
      raise BuildError, "#{at}: should start with its title and description between two lines of ---" unless text

      head = YAML.safe_load(head)
      unless head.is_a?(Hash) && head.keys.sort == %w[description title] && head.values.all? { _1.is_a?(String) && !_1.strip.empty? }
        raise BuildError, "#{at}: should have a title and a description (each a text), and nothing else, between the lines of ---"
      end
      { title: head["title"], description: head["description"], source: text, blocks: Reader.new(at, text).blocks }
    rescue Errno::ENOENT
      raise BuildError, "#{at} is missing (a tutorial is in both languages)"
    rescue Psych::Exception => e
      raise BuildError, "#{at}: not valid YAML between the lines of ---: #{e.message}"
    end

    def check
      codes = LANGUAGES.keys.map { |lang| blocks(lang).select(&:program?).map { [_1.code, _1.words] } }
      raise BuildError, "#{here}: the programs of en.md and ja.md are not the same" unless codes.uniq.size == 1
      tops = codes.first.count { _2.include?("top") }
      raise BuildError, "#{here}: one program should be marked top (```ruby top), #{tops} are" unless tops == 1

      missing = pictures.reject { File.file?(_1) }.map { File.basename(_1) }
      raise BuildError, "#{here}: no such picture: #{missing.join(", ")}" unless missing.empty?
      unused = Dir.children(dir) - LANGUAGES.keys.map { "#{_1}.md" } - pictures.map { File.basename(_1) } - [".DS_Store"]
      raise BuildError, "#{here}: no text shows #{unused.join(", ")}" unless unused.empty?
    end

    # Reads the Markdown into blocks.
    class Reader
      def initialize(at, text)
        @at = at
        @lines = text.lines(chomp: true)
        @i = 0
      end

      def blocks
        list = []
        list << block(list) while skip_blank
        list
      end

      private

      def line = @lines[@i]
      def next_line = @lines[@i].tap { @i += 1 }
      def fail!(why) = raise(BuildError, "#{@at}: #{why}: #{AsobiSite.glimpse(line || @lines.last)}")

      def skip_blank
        @i += 1 while line&.strip == ""
        line
      end

      def block(before)
        case line
        when /\A(\#{2,3}) (.+)/ then Block.new(kind: :heading, level: $1.size, text: $2).tap { @i += 1 }
        when /\A```/ then code
        when /\A!\[/ then picture(before)
        when /\A\|/ then table
        when LISTED then $1.empty? ? list(0) : fail!("this list starts too far in")
        when /\A(?:\s|#|>|<|---|\*\*\*|\* |\+ )/ then fail!("this is not Markdown the tutorials know")
        else Block.new(kind: :text, text: paragraph)
        end
      end

      # The lines up to a blank one or a list, as one line.
      def paragraph
        lines = [next_line]
        lines << next_line until line.nil? || line.strip.empty? || line.match?(/\A(?:```|!\[|\||#)/) || line.match?(LISTED)
        lines.map(&:strip).join(" ")
      end

      def code
        lang, *words = next_line.delete_prefix("```").split
        fail!("``` should say what the code is, and only #{WORDS.join(", ")} after it") unless lang && (words - WORDS).empty?
        from = @i
        @i += 1 until line.nil? || line == "```"
        fail!("this code does not end") if line.nil?
        code = "#{@lines[from...@i].join("\n")}\n"
        @i += 1
        Block.new(kind: :code, lang:, words:, code:)
      end

      def picture(before)
        text, file = line.match(PICTURE)&.captures
        fail!("a picture should be on a line of its own, like ![what it shows](05.webp)") unless file
        @i += 1
        caption = paragraph unless line.nil? || line.strip.empty?
        return Block.new(kind: :picture, text:, file:, caption:) unless file == "art"

        program = before.reverse.find(&:program?)
        fail!("(art) is the picture of a program that runs, and there is none above") unless program&.runs?
        Block.new(kind: :picture, text:, caption:, code: program.code)
      end

      def table
        rows = []
        rows << next_line.strip.delete_prefix("|").delete_suffix("|").split("|").map(&:strip) while line&.start_with?("|")
        head, rule, *body = rows
        unless rule&.all? { _1.match?(/\A:?-+:?\z/) } && body.any? && rows.all? { _1.size == head.size }
          fail!("a table needs a row of names, a row of ---, and rows with as many cells")
        end
        Block.new(kind: :table, rows: [head, *body])
      end

      # The items that start +depth+ spaces in; what is further in belongs to
      # the item above it.
      def list(depth)
        ordered = line.match(LISTED)[2] != "-"
        items = []
        loop do
          at = @i
          skip_blank
          found = line&.match(LISTED)
          if found && found[1].size == depth && (found[2] != "-") == ordered
            @i += 1
            items << [found[3], []]
          elsif found && found[1].size > depth
            items.last[1] << list(found[1].size)
          elsif line&.match?(/\A {2,}\S/) && depth.zero?
            items.last[1] << Block.new(kind: :text, text: paragraph)
          else
            @i = at
            break
          end
        end
        Block.new(kind: :list, ordered:, items:)
      end
    end
  end
end
