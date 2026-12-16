# frozen_string_literal: true

require "spec_helper"

# The plural ranges vocabulary (rhoella/rhoella#187): the TR35
# plural-ranges table, the numeric and category-name coercion, the
# subtag ladder and the end-category default.
RSpec.describe "the plural ranges vocabulary" do
  describe "plural_range" do
    it "maps a category pair through the locale's table" do
      expect(Rhoella.plural_range(1, 2, "en")).to eq("other")
      expect(Rhoella.plural_range(1, 2, "ru")).to eq("few")
      expect(Rhoella.plural_range(1, 5, "ru")).to eq("many")
      expect(Rhoella.plural_range(21, 22, "ru")).to eq("few")
      expect(Rhoella.plural_range(1, 2, "pl")).to eq("few")
      expect(Rhoella.plural_range(0, 1, "ar")).to eq("zero")
      expect(Rhoella.plural_range(1, 2, "ar")).to eq("other")
      expect(Rhoella.plural_range(1, 2, "ja")).to eq("other")
      expect(Rhoella.plural_range(1, 2, "fr")).to eq("other")
    end

    it "accepts category names directly (strings and symbols)" do
      expect(Rhoella.plural_range(:one, :other, "en")).to eq("other")
      expect(Rhoella.plural_range("one", "few", "ru")).to eq("few")
      expect(Rhoella.plural_range("one", "one", "en")).to eq("one")
      expect(Rhoella.plural_range("one", "two", "ar")).to eq("other")
    end

    it "falls to the TR35 default — the end category — when the pair or locale is missing" do
      expect(Rhoella.plural_range("zero", "two", "en")).to eq("two")
      expect(Rhoella.plural_range(1, 1, "en")).to eq("one")
      expect(Rhoella.plural_range(1, 2, "bo")).to eq("other")
      expect(Rhoella.plural_range(1, 2, "eo")).to eq("other")
      expect(Rhoella.plural_range(:one, :other, "mt")).to eq("other")
      expect(Rhoella.plural_range(1, 2, "mt")).to eq("two") # the end category from Maltese rules
      expect(Rhoella.plural_range(1, 2, "xh")).to eq("other")
      expect(Rhoella.plural_range(1, 2, "xx")).to eq("other")
      expect(Rhoella.plural_range(:one, :few, "xx")).to eq("few")
    end

    it "resolves a subtag locale through the ladder" do
      expect(Rhoella.plural_range(1, 2, "en-US")).to eq("other")
      expect(Rhoella.plural_range(1, 2, "ru-RU")).to eq("few")
      expect(Rhoella.plural_range(1, 2, "en-GB")).to eq("other")
    end

    it "stays loud for an unknown plural category name" do
      expect { Rhoella.plural_range("bogus", 2, "en") }
        .to raise_error(Rhoella::CldrError, 'unknown plural category "bogus"')
      expect { Rhoella::Cldr.plural_range(1, :lots, "en") }
        .to raise_error(Rhoella::CldrError, "unknown plural category :lots")
    end
  end
end
