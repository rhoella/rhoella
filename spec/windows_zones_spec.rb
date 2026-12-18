# frozen_string_literal: true

require "spec_helper"

# The Windows time zone mapping (rhoella/rhoella#224): the 142 Windows
# zone names mapped to IANA time zone ids per territory (the 001 default
# plus the territory overrides), the whole registry, and the reverse
# IANA id → Windows zone name lookup.
RSpec.describe "the Windows time zone mapping" do
  describe "windows_zone" do
    it "returns the 001 default for a territory-less call" do
      expect(Rhoella.windows_zone("Eastern Standard Time")).to eq(["America/New_York"])
      expect(Rhoella.windows_zone("Afghanistan Standard Time")).to eq(["Asia/Kabul"])
      expect(Rhoella.windows_zone("India Standard Time")).to eq(["Asia/Calcutta"])
    end

    it "returns the territory override when present, across the multi-id types" do
      expect(Rhoella.windows_zone("Eastern Standard Time", "CA"))
        .to eq(["America/Toronto", "America/Iqaluit"])
      expect(Rhoella.windows_zone("Eastern Standard Time", "BS")).to eq(["America/Nassau"])
      expect(Rhoella.windows_zone("Eastern Standard Time", "US"))
        .to include("America/New_York", "America/Detroit")
      expect(Rhoella.windows_zone("Alaskan Standard Time", "US"))
        .to eq(["America/Anchorage", "America/Juneau", "America/Metlakatla",
                "America/Nome", "America/Sitka", "America/Yakutat"])
      expect(Rhoella.windows_zone("UTC-11", "ZZ")).to eq(["Etc/GMT+11"])
    end

    it "falls back to the 001 default when the territory is not listed" do
      expect(Rhoella.windows_zone("Eastern Standard Time", "FR"))
        .to eq(["America/New_York"])
      expect(Rhoella.windows_zone("Eastern Standard Time", "ZZ"))
        .to eq(["America/New_York"])
      expect(Rhoella.windows_zone("Pacific Standard Time", "FR"))
        .to eq(["America/Los_Angeles"])
    end

    it "returns nil for an unknown Windows zone name" do
      expect(Rhoella.windows_zone("Nope Standard Time")).to be_nil
      expect(Rhoella.windows_zone("Nope Standard Time", "US")).to be_nil
    end
  end

  describe "windows_zones" do
    it "returns the whole registry — 142 zones, 505 territory entries" do
      zones = Rhoella.windows_zones
      expect(zones.size).to eq(142)
      expect(zones.sum { |_windows_id, records| records.size }).to eq(505)
      expect(zones["Eastern Standard Time"].keys).to eq(%w[001 BS CA US])
      expect(zones["UTC-11"].keys).to eq(%w[001 AS NU UM ZZ])
    end
  end

  describe "windows_zone_name" do
    it "returns the Windows zone name for an IANA id" do
      expect(Rhoella.windows_zone_name("America/New_York")).to eq("Eastern Standard Time")
      expect(Rhoella.windows_zone_name("America/Toronto")).to eq("Eastern Standard Time")
      expect(Rhoella.windows_zone_name("Asia/Kabul")).to eq("Afghanistan Standard Time")
      expect(Rhoella.windows_zone_name("Europe/London")).to eq("GMT Standard Time")
      expect(Rhoella.windows_zone_name("Asia/Shanghai")).to eq("China Standard Time")
      expect(Rhoella.windows_zone_name("Etc/UTC")).to eq("UTC")
    end

    it "returns nil for an unknown IANA id" do
      expect(Rhoella.windows_zone_name("Nope/Zone")).to be_nil
      expect(Rhoella.windows_zone_name("Mars/Olympus_Mons")).to be_nil
    end
  end

  it "returns frozen data (the package is sealed)" do
    expect(Rhoella.windows_zone("Eastern Standard Time")).to be_frozen
    expect(Rhoella.windows_zones).to be_frozen
    expect { Rhoella.windows_zone("Eastern Standard Time") << "x" }
      .to raise_error(FrozenError)
  end
end
