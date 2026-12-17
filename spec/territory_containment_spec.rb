# frozen_string_literal: true

require "spec_helper"

# The territory containment (rhoella/rhoella#221): the 35 container
# records (contains; the grouping/deprecated status child lists; the six
# grouping containers), the contains lists and the inverse containers
# map.
RSpec.describe "the territory containment" do
  describe "territory_containment" do
    it "returns the container record with its contains list" do
      expect(Rhoella.territory_containment("001"))
        .to eq("contains" => %w[019 002 150 142 009],
               "grouping" => %w[EU EZ UN], "deprecated" => ["QU"])
      expect(Rhoella.territory_containment("021"))
        .to eq("contains" => %w[BM CA GL PM US])
      expect(Rhoella.territory_containment("005")["contains"])
        .to include("BR", "AR", "VE")
    end

    it "marks the six grouping containers" do
      %w[003 202 419 EU EZ UN].each do |code|
        expect(Rhoella.territory_containment(code)["is_grouping"]).to be(true)
      end
      expect(Rhoella.territory_containment("001").key?("is_grouping")).to be(false)
    end

    it "returns the status child lists" do
      expect(Rhoella.territory_containment("001")["grouping"]).to eq(%w[EU EZ UN])
      expect(Rhoella.territory_containment("002")["grouping"]).to eq(["202"])
      expect(Rhoella.territory_containment("019")["grouping"]).to eq(%w[003 419])
      expect(Rhoella.territory_containment("151")["deprecated"]).to eq(["SU"])
      expect(Rhoella.territory_containment("155")["deprecated"]).to eq(%w[DD FX])
      expect(Rhoella.territory_containment("039")["deprecated"]).to eq(%w[CS YU])
    end

    it "returns nil for a code that is not a container" do
      expect(Rhoella.territory_containment("US")).to be_nil
      expect(Rhoella.territory_containment("ZZ")).to be_nil
    end
  end

  describe "territory_contains" do
    it "returns the contains list of a container" do
      expect(Rhoella.territory_contains("001")).to eq(%w[019 002 150 142 009])
      expect(Rhoella.territory_contains("021")).to eq(%w[BM CA GL PM US])
      expect(Rhoella.territory_contains("019")).to eq(%w[021 013 029 005])
    end

    it "returns nil for a non-container" do
      expect(Rhoella.territory_contains("US")).to be_nil
      expect(Rhoella.territory_contains("ZZ")).to be_nil
    end
  end

  describe "territory_containers" do
    it "returns the inverse containers, sorted" do
      expect(Rhoella.territory_containers("US")).to eq(%w[021 UN])
      expect(Rhoella.territory_containers("005")).to eq(%w[019 419])
      expect(Rhoella.territory_containers("019")).to eq(["001"])
      expect(Rhoella.territory_containers("155")).to eq(["150"])
      expect(Rhoella.territory_containers("DE")).to eq(%w[155 EU EZ UN])
    end

    it "returns an empty array for a root or an unknown code" do
      expect(Rhoella.territory_containers("001")).to eq([])
      expect(Rhoella.territory_containers("ZZ")).to eq([])
    end
  end

  it "returns frozen data (the package is sealed)" do
    expect(Rhoella.territory_containment("001")).to be_frozen
    expect(Rhoella.territory_contains("001")).to be_frozen
    expect(Rhoella.territory_containers("US")).to be_frozen
  end
end
