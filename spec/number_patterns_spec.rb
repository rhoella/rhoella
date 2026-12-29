# frozen_string_literal: true

require "spec_helper"

# The remaining number config (rhoella/rhoella#436): the scientific
# format pattern, the rational (fraction) patterns and the misc
# patterns (approximately / atLeast / atMost / range) per locale.
RSpec.describe "the number patterns" do
  describe "number_patterns" do
    it "serves the scientific, rational and misc patterns" do
      en = Rhoella.number_patterns("en")
      expect(en["locale"]).to eq("en")
      expect(en["scientific_pattern"]).to eq("#E0")
      expect(en["rational_pattern"]).to eq("{0}\u2044{1}")
      expect(en["rational_integer_pattern"]).to eq("{0}\u202f{1}")
      expect(en["rational_integer_pattern_alt"]).to eq("{0}\u2060{1}")
      expect(en["rational_usage"]).to eq("sometimes")
      expect(en["misc_patterns"]).to eq(
        "approximately" => "~{0}", "atLeast" => "{0}+",
        "atMost" => "\u2264{0}", "range" => "{0}\u2013{1}"
      )
    end

    it "carries the locale-specific variants" do
      expect(Rhoella.number_patterns("hi")["scientific_pattern"]).to eq("[#E0]")
      expect(Rhoella.number_patterns("ar")["rational_integer_pattern_alt"])
        .to eq("{1}\u202f{0}\u2060")
      expect(Rhoella.number_patterns("ar")["misc_patterns"]["atLeast"]).to eq("+{0}")
      expect(Rhoella.number_patterns("ja")["misc_patterns"]["approximately"]).to eq("約 {0}")
      expect(Rhoella.number_patterns("fr")["misc_patterns"]["atLeast"]).to eq("≥{0}")
    end

    it "resolves subtag locales through the ladder and misses unknown locales" do
      expect(Rhoella.number_patterns("fr-FR")).to eq(Rhoella.number_patterns("fr"))
      expect(Rhoella.number_patterns("zh-Hant-TW"))
        .to eq(Rhoella.number_patterns("zh-Hant"))
      expect(Rhoella.number_patterns("xx")).to be_nil
    end

    it "returns frozen data (the package is sealed)" do
      expect(Rhoella.number_patterns("en")).to be_frozen
      expect { Rhoella.number_patterns("en")["scientific_pattern"] = "x" }
        .to raise_error(FrozenError)
    end
  end
end
