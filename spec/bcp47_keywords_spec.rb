# frozen_string_literal: true

require "spec_helper"

# The BCP 47 keyword registry and the subdivision/zone aliases
# (rhoella/rhoella#242).
RSpec.describe "the BCP 47 keywords and aliases" do
  describe "bcp47_keywords" do
    it "returns the whole keyword map — 29 u keys and 8 t keys" do
      keywords = Rhoella.bcp47_keywords
      expect(keywords["u"].length).to eq(29)
      expect(keywords["t"].length).to eq(8)
      expect(keywords["u"].keys).to include("ca", "co", "nu", "tz")
      expect(keywords["t"].keys).to include("m0", "t0", "x0")
    end
  end

  describe "bcp47_keyword" do
    it "returns the keyword record" do
      ca = Rhoella.bcp47_keyword("ca")
      expect(ca["description"]).to eq("Calendar algorithm key")
      expect(ca["alias"]).to eq("calendar")
      expect(ca["value_type"]).to eq("incremental")
      expect(ca["values"]["buddhist"]).to eq("description" => "Thai Buddhist calendar")
      expect(ca["values"]["gregory"]).to eq(
        "description" => "Gregorian calendar", "alias" => "gregorian"
      )
      expect(ca["values"]["islamicc"]).to eq(
        "description" => "Civil (algorithmic) Arabic calendar",
        "alias" => "islamic-civil", "deprecated" => true, "preferred" => "islamic-civil"
      )
    end

    it "finds both extension tables and nil for an unknown key" do
      expect(Rhoella.bcp47_keyword("m0")["description"])
        .to start_with("Transform extension mechanism")
      expect(Rhoella.bcp47_keyword("zz")).to be_nil
    end
  end

  describe "subdivision_alias" do
    it "returns the alias record" do
      expect(Rhoella.subdivision_alias("cn11")).to eq(
        "replacement" => "cnbj", "reason" => "deprecated"
      )
      expect(Rhoella.subdivision_alias("lud")).to eq(
        "replacement" => "lucl ludi lurd luvd luwi", "reason" => "deprecated"
      )
      expect(Rhoella.subdivision_alias("cn99")).to be_nil
    end
  end

  describe "zone_alias" do
    it "returns the alias record" do
      expect(Rhoella.zone_alias("Africa/Timbuktu")).to eq(
        "replacement" => "Africa/Bamako", "reason" => "deprecated"
      )
      expect(Rhoella.zone_alias("America/Montreal")).to eq(
        "replacement" => "America/Toronto", "reason" => "deprecated"
      )
      expect(Rhoella.zone_alias("CST6CDT")).to eq(
        "replacement" => "America/Chicago", "reason" => "deprecated"
      )
      expect(Rhoella.zone_alias("America/Nope")).to be_nil
    end
  end

  it "returns frozen data (the package is sealed)" do
    expect(Rhoella.bcp47_keywords).to be_frozen
    expect { Rhoella.bcp47_keywords["u"]["ca"]["description"] << "x" }
      .to raise_error(FrozenError)
  end
end
