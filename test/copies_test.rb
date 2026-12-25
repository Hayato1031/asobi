# frozen_string_literal: true

require "test_helper"

# Some of asobi's Data classes work something out as they are made, and keep
# it beside their members: a step of a picture knows the value it follows.
# Ruby 3.2's own Data#with makes a changed copy without initialize, and the
# copy lacks that; newer Rubies go through initialize. So such a class makes
# its copies itself.
class CopiesTest < Minitest::Test
  def test_a_changed_step_knows_its_value
    low = by(:slider, :size)
    step = Asobi::ValuePart::Step.new(word: :rotate, args: [low * 90].freeze, options: {}.freeze)
    changed = step.with(args: [low * 30].freeze)
    assert_equal [low, [low * 30], :rotate], [changed.value, changed.args, changed.word]
    assert_equal [step, step.value], [step.with, step.with.value]
  end

  def test_a_changed_value_has_its_numbers
    low = by(:slider, :size)
    changed = (low * 40).with(sum: nil)
    assert_equal [low, low.numbers, low.steps], [changed, changed.numbers, changed.steps]
  end

  # The other two tests see a mistake only on Ruby 3.2; this one, on every Ruby.
  def test_every_class_that_keeps_more_than_its_members_makes_its_copies_itself
    keep_more = kinds.select do |kind|
      kind < Data && kind.members.any? && RubyVM::InstructionSequence.of(kind.instance_method(:initialize))&.disasm&.include?("setinstancevariable")
    end
    assert_includes keep_more, Asobi::ValuePart::Step
    assert_empty keep_more.select { _1.method_defined?(:with) && _1.instance_method(:with).owner == Data },
                 "write: def with(**changes) = self.class.new(**to_h, **changes)"
  end

  private

  def kinds(inside = Asobi, seen = {}.compare_by_identity)
    inside.constants(false).map { inside.const_get(_1) }.grep(Module).each do |kind|
      next if seen[kind] || !kind.name.to_s.start_with?("Asobi::")

      seen[kind] = true
      kinds(kind, seen)
    end
    seen.keys.grep(Class)
  end
end
