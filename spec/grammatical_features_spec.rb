# frozen_string_literal: true

require "spec_helper"

# The grammatical features data (rhoella/rhoella#236): the nominal
# grammatical-feature records, the derivation rules (und, de, fr) and
# the person-list gender policy.
RSpec.describe "the grammatical features" do
  describe "grammatical_data" do
    it "returns the whole record — 61 locales, 3 derivations, 55 policies" do
      data = Rhoella.grammatical_data
      expect(data["locales"].length).to eq(61)
      expect(data["derivations"].keys).to eq(%w[de fr und])
      expect(data["person_list_gender"].length).to eq(55)
      expect(data["person_list_gender"]["es"]).to eq("maleTaints")
      expect(data["locales"]["de"]).to eq(
        "grammatical_case" => %w[nominative genitive dative accusative],
        "grammatical_gender" => %w[masculine feminine neuter]
      )
      expect(data["locales"]["en"]).to eq({})
    end
  end

  describe "grammatical_features" do
    it "returns the locale's nominal feature record" do
      expect(Rhoella.grammatical_features("de")).to eq(
        "grammatical_case" => %w[nominative genitive dative accusative],
        "grammatical_gender" => %w[masculine feminine neuter]
      )
      expect(Rhoella.grammatical_features("he")["grammatical_definiteness"])
        .to eq(%w[definite indefinite construct])
      expect(Rhoella.grammatical_features("ru")["grammatical_case"].length).to eq(8)
    end

    it "carries the units scope restricted lists under units" do
      ru = Rhoella.grammatical_features("ru")
      expect(ru["units"]).to eq(
        "grammatical_case" => %w[nominative accusative dative genitive prepositional instrumental]
      )
      pl = Rhoella.grammatical_features("pl")
      expect(pl["units"]["grammatical_gender"]).to eq(%w[inanimate feminine neuter])
      expect(pl["units"]["grammatical_case"]).to eq(%w[accusative genitive nominative])
    end

    it "returns the empty record for a featureless locale and nil for an unknown one" do
      expect(Rhoella.grammatical_features("en")).to eq({})
      expect(Rhoella.grammatical_features("ja")).to eq({})
      expect(Rhoella.grammatical_features("xx")).to be_nil
    end

    it "resolves through the locale ladder" do
      expect(Rhoella.grammatical_features("de-AT")).to eq(Rhoella.grammatical_features("de"))
      expect(Rhoella.grammatical_features("fil-PH")).to eq(Rhoella.grammatical_features("fil"))
      expect(Rhoella.grammatical_features("zh-Hant-TW")).to eq({})
    end
  end

  describe "grammatical_derivations" do
    it "returns the locale's own record (de, fr) or the root und record" do
      de = Rhoella.grammatical_derivations("de")
      expect(de["derive_compound"]["gender"]).to eq(
        "per" => "0", "power" => "0", "prefix" => "0", "times" => "1"
      )
      expect(de["derive_component"]["case"]["per"]).to eq(
        "value0" => "compound", "value1" => "accusative"
      )
      expect(Rhoella.grammatical_derivations("de-AT")).to eq(de)

      fr = Rhoella.grammatical_derivations("fr")
      expect(fr["derive_compound"]["gender"]["times"]).to eq("0")

      und = Rhoella.grammatical_derivations("und")
      expect(Rhoella.grammatical_derivations("es")).to eq(und)
      expect(Rhoella.grammatical_derivations("xx")).to eq(und)
      expect(und["derive_component"]["case"]["per"]).to eq(
        "value0" => "compound", "value1" => "nominative"
      )
    end
  end

  describe "person_list_gender" do
    it "returns the gender-list policy through the ladder" do
      expect(Rhoella.person_list_gender("en")).to eq("neutral")
      expect(Rhoella.person_list_gender("es")).to eq("maleTaints")
      expect(Rhoella.person_list_gender("is")).to eq("mixedNeutral")
      expect(Rhoella.person_list_gender("zh-Hant")).to eq("maleTaints")
      expect(Rhoella.person_list_gender("zh-Hant-TW")).to eq("maleTaints")
      expect(Rhoella.person_list_gender("nb-NO")).to be_nil
      expect(Rhoella.person_list_gender("xx")).to be_nil
    end
  end

  it "returns frozen data (the package is sealed)" do
    expect(Rhoella.grammatical_data).to be_frozen
    expect { Rhoella.grammatical_data["locales"]["de"]["grammatical_case"] << "x" }
      .to raise_error(FrozenError)
  end
end
