# frozen_string_literal: true

require "spec_helper"

# The character fallbacks (rhoella/rhoella#230): the 169 code points
# mapped to their ordered substitute strings, and the whole map.
RSpec.describe "the character fallbacks" do
  describe "character_fallback" do
    it "returns the ordered substitute strings for a code point" do
      expect(Rhoella.character_fallback("U+00AD")).to eq(["-"])
      expect(Rhoella.character_fallback("U+2019")).to eq(["'"])
      expect(Rhoella.character_fallback("U+2015")).to eq(["—", "-"])
      expect(Rhoella.character_fallback("U+00A9")).to eq(["(C)"])
      expect(Rhoella.character_fallback("U+058F")).to eq(["AMD"])
      expect(Rhoella.character_fallback("U+FF9E")).to eq(["゛"])
      expect(Rhoella.character_fallback("U+3000")).to eq(["  "])
    end

    it "returns a three-substitute list where CLDR gives one" do
      expect(Rhoella.character_fallback("U+20B5")).to eq(["¢", "Ȼ", "GHS"])
    end

    it "returns nil for an unknown code point" do
      expect(Rhoella.character_fallback("U+0000")).to be_nil
      expect(Rhoella.character_fallback("U+1F600")).to be_nil
      expect(Rhoella.character_fallback("nope")).to be_nil
    end
  end

  describe "character_fallbacks" do
    it "returns the whole map — 169 code points, 179 substitutes" do
      fallbacks = Rhoella.character_fallbacks
      expect(fallbacks.size).to eq(169)
      expect(fallbacks.values.sum(&:length)).to eq(179)
      expect(fallbacks["U+00AD"]).to eq(["-"])
    end
  end

  it "returns frozen data (the package is sealed)" do
    expect(Rhoella.character_fallback("U+00AD")).to be_frozen
    expect(Rhoella.character_fallbacks).to be_frozen
    expect { Rhoella.character_fallback("U+00AD") << "x" }
      .to raise_error(FrozenError)
  end
end
