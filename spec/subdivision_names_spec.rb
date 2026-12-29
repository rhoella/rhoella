# frozen_string_literal: true

require "spec_helper"

# The subdivision display names (rhoella/rhoella#435): the CLDR
# cldr-subdivisions-full table per locale — English the full 5,425-name
# set, the other locales the localized entries they define — through
# the subtag ladder.
RSpec.describe "the subdivision display names" do
  describe "subdivision_names" do
    it "serves the full English table and the localized entries" do
      en = Rhoella.subdivision_names("en")
      expect(en["locale"]).to eq("en")
      expect(en["inherited_from"]).to eq("en")
      expect(en["names"].size).to eq(5425)
      expect(en["names"]["ad02"]).to eq("Canillo")
      expect(en["names"]["gbeng"]).to eq("England")
      expect(en["names"]["usca"]).to eq("California")
      expect(Rhoella.subdivision_names("fr")["names"]).to include(
        "gbeng" => "Angleterre", "gbsct" => "Écosse", "gbwls" => "Pays de Galles"
      )
      expect(Rhoella.subdivision_names("ja")["names"]["gbeng"]).to eq("イングランド")
      expect(Rhoella.subdivision_names("zh-Hant")["names"]["gbeng"]).to eq("英格蘭")
    end

    it "resolves subtag locales through the ladder and misses unknown locales" do
      expect(Rhoella.subdivision_names("en-GB")["inherited_from"]).to eq("en")
      expect(Rhoella.subdivision_names("en-GB")["names"])
        .to eq(Rhoella.subdivision_names("en")["names"])
      expect(Rhoella.subdivision_names("fr-CA")["inherited_from"]).to eq("fr")
      expect(Rhoella.subdivision_names("fr-CA")["names"])
        .to eq(Rhoella.subdivision_names("fr")["names"])
      expect(Rhoella.subdivision_names("xx")).to be_nil
      expect(Rhoella.subdivision_names("bo")).to be_nil
      expect(Rhoella.subdivision_names("eo")).to be_nil
      expect(Rhoella.subdivision_names("nb")).to be_nil
      expect(Rhoella.subdivision_names("xh")).to be_nil
    end

    it "returns frozen data (the package is sealed)" do
      expect(Rhoella.subdivision_names("en")).to be_frozen
      expect { Rhoella.subdivision_names("en")["names"]["ad02"] = "x" }
        .to raise_error(FrozenError)
    end
  end

  describe "subdivision_name" do
    it "looks a code up in the locale's table" do
      expect(Rhoella.subdivision_name("gbeng", "en")).to eq("England")
      expect(Rhoella.subdivision_name("ad02", "en-US")).to eq("Canillo")
      expect(Rhoella.subdivision_name("gbeng", "fr")).to eq("Angleterre")
    end

    it "returns nil for a code or locale the package lacks" do
      expect(Rhoella.subdivision_name("ad02", "de")).to be_nil
      expect(Rhoella.subdivision_name("zzzz", "en")).to be_nil
      expect(Rhoella.subdivision_name("gbeng", "bo")).to be_nil
      expect(Rhoella.subdivision_name("gbeng", "xx")).to be_nil
    end
  end
end
