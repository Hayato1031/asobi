# frozen_string_literal: true

require "test_helper"
require "open3"
require "rbconfig"

class PureTest < Minitest::Test
  def test_pure_does_not_touch_ruby
    lib = File.expand_path("../lib", __dir__)
    script = <<~RUBY
      require "asobi/pure"
      raise "Integer changed" if 1.respond_to?(:to_art)
      raise "Array changed" if [].respond_to?(:to_art)
      raise "Numeric changed" if 1.respond_to?(:turns)
      raise "Object changed" if Object.private_method_defined?(:circle)
      %i[bpm beats beat noise by on_beat when_pressed on_osc on_midi].each { |w| raise "Object has \#{w}" if Object.private_method_defined?(w) }
      raise "Object has a public by" if Object.method_defined?(:by)
      raise "Asobi.by" unless Asobi.by(:slider, :size) == Asobi::Value.new(source: "slider", args: ["size"])
      raise "Asobi.on_beat" unless Asobi.on_beat(:music) == Asobi::Value.new(source: "beat", args: ["music"])
      raise "Asobi.when_pressed" unless Asobi.when_pressed("1", toggle: true) == Asobi::Value.new(source: "toggle", args: ["1"])
      raise "Asobi.on_osc" unless Asobi.on_osc("/kick") == Asobi::Value.new(source: "osc_hit", args: ["/kick"])
      raise "Asobi.by(:osc)" unless Asobi.by(:osc, "/n", in: 0..127) == Asobi::Value.new(source: "osc", args: ["/n", 0, 127])
      raise "Asobi.on_midi" unless Asobi.on_midi(note: 36) == Asobi::Value.new(source: "midi_hit", args: ["note:36"])
      raise "Asobi.by(:midi)" unless Asobi.by(:midi, cc: 21) == Asobi::Value.new(source: "midi", args: ["cc:21"])
      raise "a value moves a motion" unless Asobi.circle(3).pulse.by(Asobi.by(:slider, :size)).slider == "size"
      raise "sliders" unless Asobi::Values.sliders == ["size"]
      raise "circle" unless Asobi.circle(3) == Asobi::Circle.new(3.0)
      raise "tempo" unless Asobi.bpm == 120.0 && Asobi.beats(2) == 1.0
      raise "noise" unless (0.0..1.0).cover?(Asobi.noise(0.5)) && Asobi.noise(0.5, loop: 0) == Asobi.noise(0.5, loop: 1)
      raise "art" unless Asobi.art(8) == Asobi.circle(8)
      raise "as" unless Asobi.art([3, 1, 4], as: Asobi.star).size == 3
      print "ok"
    RUBY
    out, err, status = capture3_utf8(RbConfig.ruby, "-I", lib, "-e", script)
    assert status.success?, err
    assert_equal "ok", out
  end
end
