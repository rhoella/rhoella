# frozen_string_literal: true

require "spec_helper"

# The person-names family (rhoella/rhoella#245): the per-locale
# personNames records, the default name order and the pattern graph.
RSpec.describe "the person names" do
  describe "person_names" do
    it "returns the locale's record through the ladder" do
      en = Rhoella.person_names("en")
      expect(en["formality"]).to eq("informal")
      expect(en["length"]).to eq("medium")
      expect(en["initial"]).to eq("{0}.")
      expect(en["initialSequence"]).to eq("{0}{1}")
      expect(en["nativeSpaceReplacement"]).to eq(" ")
      expect(en["givenFirst"]).to include("en")
      expect(en["surnameFirst"]).to include("ja")
      expect(en["personName"]["givenFirst"]["medium"]["referring"]["informal"])
        .to eq("{given-informal} {surname}")
      expect(Rhoella.person_names("en-US")).to eq(en)
      expect(Rhoella.person_names("de-AT")).to eq(Rhoella.person_names("de"))
      expect(Rhoella.person_names("xx")).to be_nil
    end
  end

  describe "person_name_order" do
    it "returns the locale's default name order" do
      expect(Rhoella.person_name_order("en")).to eq("givenFirst")
      expect(Rhoella.person_name_order("de")).to eq("givenFirst")
      expect(Rhoella.person_name_order("ja")).to eq("surnameFirst")
      expect(Rhoella.person_name_order("zh")).to eq("surnameFirst")
      expect(Rhoella.person_name_order("vi")).to eq("surnameFirst")
      expect(Rhoella.person_name_order("xx")).to be_nil
    end
  end

  describe "person_name_pattern" do
    it "returns a pattern from the graph with the locale defaults" do
      expect(Rhoella.person_name_pattern("en")).to eq("{given-informal} {surname}")
      expect(Rhoella.person_name_pattern("en", order: "givenFirst", length: "short",
                                               usage: "addressing", formality: "formal"))
        .to eq("{title} {surname}")
      expect(Rhoella.person_name_pattern("en", order: "surnameFirst", length: "medium"))
        .to be_a(String)
      expect(Rhoella.person_name_pattern("ja")).to eq(
        Rhoella.person_names("ja")["personName"]["surnameFirst"]["medium"]["referring"]["formal"]
      )
      expect(Rhoella.person_name_pattern("en", usage: "nope")).to be_nil
      expect(Rhoella.person_name_pattern("xx")).to be_nil
    end
  end

  it "returns frozen data (the package is sealed)" do
    expect(Rhoella.person_names("en")).to be_frozen
    expect { Rhoella.person_names("en")["formality"] << "x" }
      .to raise_error(FrozenError)
  end
end
