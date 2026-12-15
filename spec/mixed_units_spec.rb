# frozen_string_literal: true

require "spec_helper"

# The composed-unit vocabulary (rhoella/rhoella#168): the mixed-unit
# sequence composition (TR35 Unit Sequences over the locale's unit
# listPattern width variants), the durationUnit patterns and the
# coordinateUnit display name + direction templates.
RSpec.describe "the composed-unit vocabulary" do
  describe "unit_sequence (mixed units)" do
    it "composes localized quantities with the locale's unit list pattern" do
      expect(Rhoella::Cldr.unit_sequence(%w[1\ h 2\ min 3\ s], locale: "de"))
        .to eq("1 h, 2 min und 3 s")
      expect(Rhoella::Cldr.unit_sequence(["1 h", "2 min"], locale: "fr"))
        .to eq("1 h et 2 min")
      expect(Rhoella::Cldr.unit_sequence(["3 ft", "2 in"], locale: "en-US", form: "short"))
        .to eq("3 ft, 2 in")
      expect(Rhoella::Cldr.unit_sequence(["1 h", "2 min", "3 s"], locale: "ja"))
        .to eq("1 h 2 min 3 s")
      expect(Rhoella::Cldr.unit_sequence(["1 h", "2 min"], locale: "zh"))
        .to eq("1 h2 min")
      expect(Rhoella::Cldr.unit_sequence(["1 m"], locale: "en")).to eq("1 m")
      expect(Rhoella::Cldr.unit_sequence([], locale: "en")).to eq("")
    end

    it "joins with ', ' for a locale the package lacks (the list law)" do
      expect(Rhoella::Cldr.unit_sequence(["1 m", "30 cm"], locale: "xx"))
        .to eq("1 m, 30 cm")
    end

    it "raises loudly for an unknown form" do
      expect { Rhoella::Cldr.unit_sequence(["1 m"], form: "wide") }
        .to raise_error(Rhoella::CldrError, /unknown unit form "wide"/)
    end
  end

  describe "duration_pattern" do
    it "reads the durationUnit patterns" do
      expect(Rhoella::Cldr.duration_pattern("hm", "en-US")).to eq("h:mm")
      expect(Rhoella::Cldr.duration_pattern("hms", "en-US")).to eq("h:mm:ss")
      expect(Rhoella::Cldr.duration_pattern(:ms, "en-US")).to eq("m:ss")
      expect(Rhoella::Cldr.duration_pattern("hms", "ja")).to eq("h:mm:ss")
    end

    it "is nil for a locale the package lacks" do
      expect(Rhoella::Cldr.duration_pattern("hm", "xx")).to be_nil
    end

    it "raises loudly for an unknown type" do
      expect { Rhoella::Cldr.duration_pattern("msx", "en-US") }
        .to raise_error(Rhoella::CldrError, /unknown duration type "msx" \(hm, hms, ms\)/)
    end
  end

  describe "coordinate_unit_name / coordinate_unit_pattern" do
    it "reads the coordinateUnit display names and directions per form" do
      expect(Rhoella::Cldr.coordinate_unit_name("en-US")).to eq("cardinal direction")
      expect(Rhoella::Cldr.coordinate_unit_name("en-US", form: "short")).to eq("direction")
      expect(Rhoella::Cldr.coordinate_unit_name("ja")).to eq("方位")
      expect(Rhoella::Cldr.coordinate_unit_pattern("east", "en-US")).to eq("{0} east")
      expect(Rhoella::Cldr.coordinate_unit_pattern("east", "en-US", form: "short"))
        .to eq("{0} E")
      expect(Rhoella::Cldr.coordinate_unit_pattern("west", "ja")).to eq("西経{0}")
      expect(Rhoella::Cldr.coordinate_unit_pattern("west", "ja", form: "narrow"))
        .to eq("{0}W")
    end

    it "is nil for a locale the package lacks" do
      expect(Rhoella::Cldr.coordinate_unit_name("xx")).to be_nil
      expect(Rhoella::Cldr.coordinate_unit_pattern("east", "xx")).to be_nil
    end

    it "raises loudly for an unknown direction or form" do
      expect { Rhoella::Cldr.coordinate_unit_pattern("up", "en-US") }
        .to raise_error(Rhoella::CldrError,
                        /unknown coordinate direction "up" \(east, north, south, west\)/)
      expect { Rhoella::Cldr.coordinate_unit_name("en-US", form: "wide") }
        .to raise_error(Rhoella::CldrError, /unknown unit form "wide"/)
    end
  end
end
