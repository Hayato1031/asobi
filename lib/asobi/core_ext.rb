# frozen_string_literal: true

require_relative "pure"

# to_art is the new to_s.
#
# Ruby objects already know how to become a String (to_s), an Array (to_a),
# a Proc (to_proc). Here they learn to become a picture. The rules live in
# Asobi::Convert; these methods only open the door.
module Asobi
  module CoreExt
    module ToArt
      # 8.to_art, [3, 1, 4].to_art(as: star)
      def to_art(as: nil) = Asobi.art(self, as:)
    end

    # Lists, ranges and Hashes are laid out, so their to_art also takes
    # how: gap: and align: as in_row has them (Convert.laid_out). Left out,
    # it is to_art as ever.
    #   [bar, bar, bar].to_art(gap: 2, align: :bottom)
    module ListToArt
      def to_art(as: nil, gap: nil, align: nil)
        return Asobi.art(self, as:) if gap.nil? && align.nil?

        Asobi::Convert.laid_out(self, as, gap:, align:)
      end
    end
  end
end

[Integer, Float, Rational, Asobi::Beats, String, Symbol, NilClass].each do |klass|
  klass.include(Asobi::CoreExt::ToArt)
end

[Array, Range, Hash].each do |klass|
  klass.include(Asobi::CoreExt::ListToArt)
end
