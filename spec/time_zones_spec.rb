# frozen_string_literal: true

require "spec_helper"

# The time zone names vocabulary (rhoella/rhoella#184): the localized
# zone names (zone-specific override first, then the current metazone),
# exemplar cities, metazone names, the locale format templates, and the
# derived zone → metazone map.
RSpec.describe "the time zone names vocabulary" do
  describe "time_zone_name" do
    it "names a zone through its current metazone" do
      expect(Rhoella.time_zone_metazone("America/New_York")).to eq("America_Eastern")
      expect(Rhoella.time_zone_name("America/New_York", "en")).to eq("Eastern Time")
      expect(Rhoella.time_zone_name("America/New_York", "en", kind: :standard))
        .to eq("Eastern Standard Time")
      expect(Rhoella.time_zone_name("America/New_York", "en", kind: :daylight))
        .to eq("Eastern Daylight Time")
      expect(Rhoella.time_zone_name("America/New_York", "en", width: "short", kind: "standard"))
        .to eq("EST")
      expect(Rhoella.time_zone_name("America/New_York", "ja")).to eq("米国東部時間")
      expect(Rhoella.time_zone_name("Europe/Berlin", "de", kind: "daylight"))
        .to eq("Mitteleuropäische Sommerzeit")
      expect(Rhoella.time_zone_name("Asia/Tokyo", "ja")).to eq("日本時間")
      expect(Rhoella.time_zone_name("Europe/London", "en")).to eq("British Time")
    end

    it "prefers the zone-specific table when the locale carries one (Etc/UTC)" do
      expect(Rhoella.time_zone_name("Etc/UTC", "en", kind: "standard"))
        .to eq("Coordinated Universal Time")
      expect(Rhoella.time_zone_name("Etc/UTC", "en", width: "short", kind: "standard"))
        .to eq("UTC")
      # Etc/UTC has no generic/daylight names and no metazone mapping
      expect(Rhoella.time_zone_name("Etc/UTC", "en")).to be_nil
    end

    it "treats unknown zones, unmapped zones and unknown locales as lookups" do
      expect(Rhoella.time_zone_name("America/Nowhere", "en")).to be_nil
      expect(Rhoella.time_zone_name("Antarctica/Palmer", "en")).to be_nil
      expect(Rhoella.time_zone_name("America/New_York", "xx")).to be_nil
    end

    it "stays loud for an unknown width or kind" do
      expect { Rhoella.time_zone_name("America/New_York", "en", width: "wide") }
        .to raise_error(Rhoella::CldrError, /unknown time zone width "wide" \(long, short\)/)
      expect { Rhoella.time_zone_name("America/New_York", "en", kind: "summer") }
        .to raise_error(Rhoella::CldrError,
                        /unknown time zone kind "summer" \(generic, standard, daylight\)/)
    end
  end

  describe "time_zone_exemplar_city" do
    it "reads the locale's exemplar city where the package carries one" do
      expect(Rhoella.time_zone_exemplar_city("America/New_York", "ja")).to eq("ニューヨーク")
      expect(Rhoella.time_zone_exemplar_city("America/New_York", "zh")).to eq("纽约")
      expect(Rhoella.time_zone_exemplar_city("Etc/Unknown", "en")).to eq("Unknown Location")
      expect(Rhoella.time_zone_exemplar_city("America/New_York", "en")).to be_nil
      expect(Rhoella.time_zone_exemplar_city("America/New_York", "xx")).to be_nil
    end
  end

  describe "metazone_name" do
    it "reads the metazone names per width and kind" do
      expect(Rhoella.metazone_name("America_Eastern", "en")).to eq("Eastern Time")
      expect(Rhoella.metazone_name("America_Eastern", "en", width: "short", kind: "daylight"))
        .to eq("EDT")
      expect(Rhoella.metazone_name("GMT", "en", kind: "standard")).to eq("Greenwich Mean Time")
      expect(Rhoella.metazone_name("America_Eastern", "ja")).to eq("米国東部時間")
      expect(Rhoella.metazone_name("Nowhere", "en")).to be_nil
      expect(Rhoella.metazone_name("America_Eastern", "xx")).to be_nil
      expect { Rhoella.metazone_name("America_Eastern", "en", kind: "summer") }
        .to raise_error(Rhoella::CldrError, /unknown time zone kind/)
      expect { Rhoella.metazone_name("America_Eastern", "en", width: "wide") }
        .to raise_error(Rhoella::CldrError, /unknown time zone width/)
    end
  end

  describe "time_zone_formats and time_zone_metazone" do
    it "returns the format templates record" do
      formats = Rhoella.time_zone_formats("en")
      expect(formats["hour_format"]).to eq("+HH:mm;-HH:mm")
      expect(formats["gmt_format"]).to eq("GMT{0}")
      expect(formats["gmt_unknown_format"]).to eq("GMT+?")
      expect(formats["dual_offset_format"]).to eq("{0}/{1}")
      expect(formats["region_format"]).to eq("{0} Time")
      expect(formats["region_format_daylight"]).to eq("{0} Daylight Time")
      expect(formats["region_format_standard"]).to eq("{0} Standard Time")
      expect(formats["fallback_format"]).to eq("{1} ({0})")
      expect(Rhoella.time_zone_formats("ja")["region_format"]).to eq("{0}時間")
      expect(Rhoella.time_zone_formats("xx")).to be_nil
    end

    it "maps zones to their current metazone and treats the quiet edges as nil" do
      expect(Rhoella.time_zone_metazone("Europe/Berlin")).to eq("Europe_Central")
      expect(Rhoella.time_zone_metazone("Africa/Abidjan")).to eq("GMT")
      expect(Rhoella.time_zone_metazone("Antarctica/Palmer")).to be_nil
      expect(Rhoella.time_zone_metazone("Asia/Amman")).to be_nil
      expect(Rhoella.time_zone_metazone("America/Nowhere")).to be_nil
      expect(Rhoella::Cldr::TIME_ZONE_WIDTHS).to eq(%w[long short])
      expect(Rhoella::Cldr::TIME_ZONE_KINDS).to eq(%w[generic standard daylight])
    end

    it "returns frozen data (the package is sealed)" do
      expect(Rhoella.time_zone_formats("en")).to be_frozen
      expect { Rhoella.time_zone_formats("en")["gmt_format"] = "x" }
        .to raise_error(FrozenError)
    end
  end
end
