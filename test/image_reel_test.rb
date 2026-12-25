# frozen_string_literal: true

require "test_helper"
require "json"
require_relative "photo_files"

# Photos and logos in a Canvas reel, and in the pages saved from one
# (DESIGN.md section 18, "写真とロゴ"). How the live view serves them is
# test/live_test.rb.
class ImageReelTest < Minitest::Test
  include PhotoFiles

  ImageFile = Asobi::ImageFile

  # What a camera writes down about you.
  RECORD = "35.6586N 139.7454E taken by Mei"

  # +count+ different files, opened in this order.
  def opened(dir, count, green: 0)
    Array.new(count) do |i|
      File.binwrite(File.join(dir, "#{green}-#{i}.png"), png([[[i, green, 0]]]))
      ImageFile.open("#{green}-#{i}.png", from: dir)
    end
  end

  # The +images+ of the reel in +page+ (.html).
  def images_in(page)
    json = page[/^  AsobiPlayer\.mount\(.*?\)\.update\((.*)\);$/, 1]
    JSON.parse(json)["images"]
  end

  def reel(images) = Asobi::Reel.of(Asobi.circle(5), renderer: :canvas).merge("images" => images)

  # ---- as a reel carries them ----

  def test_a_photo_in_a_reel_is_its_id_and_where_to_find_it
    file = ImageFile.read(png([[RED]]), name: "cat.png")
    assert_equal({ "id" => file.id, "src" => "/image/#{file.id}" }, file.entry)
    assert_equal({ "id" => file.id, "src" => "assets/cat.png" }, file.with(src: "assets/cat.png").entry)
    held = ImageFile.read(jpg([[RED]], turn: 6), name: "held.jpg")
    assert_equal({ "id" => held.id, "src" => "user/#{held.id}", "turn" => 6 }, held.with(src: "user/#{held.id}").entry)
    assert_equal file, file.with(src: "assets/cat.png"), "the same picture, wherever it is"
  end

  # A browser asks for the photos once it has the reel. The sketch may have
  # opened a hundred others by then, to pick from.
  def test_the_photos_of_the_picture_on_show_are_remembered
    in_folder do |dir|
      forgotten = opened(dir, 8)
      others = opened(dir, ImageFile::REMEMBERED, green: 1)
      assert_equal [nil], forgotten.map { ImageFile.find(_1.id) }.uniq
      assert_equal forgotten.map(&:entry), ImageFile.entries(forgotten)
      forgotten.each { assert_same _1, ImageFile.find(_1.id) }
      assert_equal others.last(24), others.select { ImageFile.find(_1.id) }, "and no more than it remembers anyway"
      # One it has still goes to the end of the line.
      ImageFile.entries([others[8]])
      opened(dir, ImageFile::REMEMBERED - 1, green: 2)
      assert_equal [others[8]], [*forgotten, *others].select { ImageFile.find(_1.id) }
    end
  end

  def test_a_reel_takes_no_more_photos_than_a_picture_may_show
    files = Array.new(17) { ImageFile.read(png([[[_1, 0, 0]]]), name: "cat.png") }
    assert_equal 16, ImageFile.entries(files.first(16)).size
    assert_includes assert_raises(ArgumentError) { ImageFile.entries(files) }.message, "16 different photos"
  end

  # ---- in a saved page ----

  def test_a_saved_page_has_the_photos_in_it
    in_folder do |dir|
      photo = jpg(QUARTERS, turn: 6).sub("\xFF\xDB".b) { jpg_segment(0xFE, RECORD) + _1 }
      File.binwrite(File.join(dir, "cat.jpg"), photo)
      File.binwrite(File.join(dir, "logo.svg"), svg_file("<!-- #{RECORD} --><rect width=\"9\" height=\"9\"/>"))
      cat, logo = %w[cat.jpg logo.svg].map { ImageFile.open(_1, from: dir) }
      before = reel(ImageFile.entries([cat, logo]))
      page = Asobi::Reel.html(before)

      images = images_in(page)
      assert_equal [{ "id" => cat.id, "src" => cat.data_uri, "turn" => 6 }, { "id" => logo.id, "src" => logo.data_uri }], images
      assert_equal [cat.data, logo.data], images.map { _1["src"].split(",", 2).last.unpack1("m") }
      copies = images.map { _1["src"].split(",", 2).last.unpack1("m") }.join
      [RECORD, "Exif"].each { refute_includes copies, _1 }
      ["/image/", dir, "cat.jpg", "logo.svg"].each { refute_includes page, _1 }
      assert_equal "/image/#{cat.id}", before["images"].first["src"], "the reel itself stays as it is"

      path = File.join(dir, "page.html")
      Asobi::Reel.save(before, path)
      assert_equal page, File.read(path, encoding: "UTF-8")
    end
  end

  def test_a_page_without_photos_says_nothing_of_them
    refute_includes Asobi::Reel.html(Asobi.circle(5), renderer: :canvas), '"images"'
  end

  # A reel made somewhere else (read from a file, say) names photos that are
  # not here.
  def test_a_saved_page_of_a_reel_whose_photos_are_not_here
    inside = { "id" => "0" * 12, "src" => "data:image/png;base64,iVBORw0K" }
    beside = { "id" => "1" * 12, "src" => "assets/cat.png" }
    assert_equal [inside, beside], images_in(Asobi::Reel.html(reel([inside, beside]))), "these need nobody"
    %w[/image user].each do |place|
      gone = { "id" => "2" * 12, "src" => "#{place}/#{"2" * 12}" }
      assert_equal "A photo of this reel is not here (222222222222), and a saved page needs the photo itself. " \
                   'Save the picture instead of its reel, like flower.save("flower.html")',
                   assert_raises(ArgumentError) { Asobi::Reel.html(reel([inside, gone])) }.message
      in_language(:ja) do
        assert_includes assert_raises(ArgumentError) { Asobi::Reel.html(reel([gone])) }.message, "写真そのものが要ります"
      end
    end
  end
end
