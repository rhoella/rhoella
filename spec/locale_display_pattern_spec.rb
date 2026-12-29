# frozen_string_literal: true

require "spec_helper"

# The locale display pattern (rhoella/rhoella#437): the three CLDR
# patterns a host composes localized display names with —
# locale_pattern ("{0} ({1})"), locale_separator ("{0}, {1}") and
# locale_key_type_pattern ("{0}: {1}").
RSpec.describe "the locale display pattern" do
  describe "locale_display_pattern" do
    it "serves the three composition patterns" do
      expect(Rhoella.locale_display_pattern("en")).to eq(
        "locale_pattern" => "{0} ({1})",
        "locale_separator" => "{0}, {1}",
        "locale_key_type_pattern" => "{0}: {1}"
      )
    end

    it "carries the locale-specific separators" do
      zh = Rhoella.locale_display_pattern("zh")
      expect(zh["locale_pattern"]).to eq("{0}\uFF08{1}\uFF09")
      expect(zh["locale_separator"]).to eq("{0}\uFF0C{1}")
      expect(zh["locale_key_type_pattern"]).to eq("{0}\uFF1A{1}")
      expect(Rhoella.locale_display_pattern("ja")["locale_separator"]).to eq("{0}、{1}")
      expect(Rhoella.locale_display_pattern("fr")["locale_key_type_pattern"])
        .to eq("{0}\u202f: {1}")
    end

    it "resolves subtag locales through the ladder and misses unknown locales" do
      expect(Rhoella.locale_display_pattern("fr-FR"))
        .to eq(Rhoella.locale_display_pattern("fr"))
      expect(Rhoella.locale_display_pattern("xx")).to be_nil
    end

    it "returns frozen data (the package is sealed)" do
      expect(Rhoella.locale_display_pattern("en")).to be_frozen
      expect { Rhoella.locale_display_pattern("en")["locale_pattern"] = "x" }
        .to raise_error(FrozenError)
    end
  end
end
