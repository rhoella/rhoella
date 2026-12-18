# frozen_string_literal: true

require "spec_helper"

# The subdivision containment (rhoella/rhoella#227): the 413 container
# codes mapped to their contained subdivision codes (5,046 in all), the
# nested subdivision containers and the unique container of a subdivision.
RSpec.describe "the subdivision containment" do
  describe "subdivision_contains" do
    it "returns the contained subdivision codes for a container" do
      expect(Rhoella.subdivision_contains("AD"))
        .to eq(%w[ad02 ad03 ad04 ad05 ad06 ad07 ad08])
      expect(Rhoella.subdivision_contains("GB")).to eq(%w[gbeng gbnir gbsct gbwls])
      expect(Rhoella.subdivision_contains("US")).to include("usak", "usny")
      expect(Rhoella.subdivision_contains("US").length).to eq(57)
    end

    it "handles the nested subdivision containers" do
      expect(Rhoella.subdivision_contains("AZ")).to include("aznx")
      expect(Rhoella.subdivision_contains("aznx"))
        .to eq(%w[azbab azcul azkan aznv azord azsad azsah azsar])
      expect(Rhoella.subdivision_contains("BD")).to eq(%w[bda bdb bdc bdd bde bdf bdg bdh])
    end

    it "returns nil for a code that is not a container" do
      expect(Rhoella.subdivision_contains("ZZ")).to be_nil
      expect(Rhoella.subdivision_contains("usak")).to be_nil
      expect(Rhoella.subdivision_contains("Nope")).to be_nil
    end
  end

  describe "subdivision_container" do
    it "returns the container of a subdivision code" do
      expect(Rhoella.subdivision_container("usak")).to eq("US")
      expect(Rhoella.subdivision_container("gbeng")).to eq("GB")
      expect(Rhoella.subdivision_container("azbab")).to eq("aznx")
      expect(Rhoella.subdivision_container("aznx")).to eq("AZ")
      expect(Rhoella.subdivision_container("ad02")).to eq("AD")
    end

    it "returns nil for a code no container carries" do
      expect(Rhoella.subdivision_container("US")).to be_nil
      expect(Rhoella.subdivision_container("Nope")).to be_nil
    end
  end

  describe "subdivision_containment" do
    it "returns the whole map — 413 containers, 5,046 subdivisions" do
      containment = Rhoella.subdivision_containment
      expect(containment.size).to eq(413)
      expect(containment.values.sum(&:length)).to eq(5046)
      expect(containment["aznx"]).to include("azbab")
    end
  end

  it "returns frozen data (the package is sealed)" do
    expect(Rhoella.subdivision_contains("AD")).to be_frozen
    expect(Rhoella.subdivision_containment).to be_frozen
    expect { Rhoella.subdivision_contains("AD") << "x" }
      .to raise_error(FrozenError)
  end
end
