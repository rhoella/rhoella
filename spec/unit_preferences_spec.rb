# frozen_string_literal: true

require "spec_helper"

# The unit preferences (rhoella/rhoella#202): the CLDR unitPreferenceData
# tables — per locale the territory-resolved ranked unit lists for each
# category and usage.
RSpec.describe "the unit preferences" do
  describe "unit_preferences" do
    it "returns the full category table for a locale" do
      record = Rhoella.unit_preferences("en")
      expect(record.keys).to eq(
        %w[
          area concentration consumption duration energy force length mass
          mass-density power pressure speed temperature volume year-duration
        ]
      )
      expect(record["length"]["default"]).to eq(
        [{ "unit" => "mile" }, { "unit" => "foot" }, { "unit" => "inch" }]
      )
      expect(record["temperature"]["default"]).to eq([{ "unit" => "fahrenheit" }])
      expect(record["duration"]["default"].first).to eq("unit" => "day")
    end

    it "carries the rank entries with their geq threshold where CLDR gives one" do
      expect(Rhoella.unit_preferences("en")["length"]["road"]).to eq(
        [
          { "unit" => "mile", "geq" => 0.5 },
          { "unit" => "foot", "geq" => 100.0 },
          { "unit" => "foot", "geq" => 10.0 },
          { "unit" => "foot" },
        ]
      )
      expect(Rhoella.unit_preferences("en-GB")["length"]["road"]).to eq(
        [
          { "unit" => "mile", "geq" => 0.5 },
          { "unit" => "yard", "geq" => 100.0 },
          { "unit" => "yard", "geq" => 10.0 },
          { "unit" => "yard" },
        ]
      )
    end

    it "resolves the territory record through the locale's region" do
      expect(Rhoella.unit_preferences("en-001")["length"]["default"]).to eq(
        [{ "unit" => "kilometer" }, { "unit" => "meter" }, { "unit" => "centimeter" }]
      )
      expect(Rhoella.unit_preferences("en-150")["length"]["default"]).to eq(
        Rhoella.unit_preferences("en-001")["length"]["default"]
      )
      expect(Rhoella.unit_preferences("fr-CA")["length"]["person-height"]).to eq(
        [{ "unit" => "foot-and-inch", "geq" => 3.0 }, { "unit" => "inch" }]
      )
      expect(Rhoella.unit_preferences("fr-CA")["length"]["default"]).to eq(
        Rhoella.unit_preferences("fr")["length"]["default"]
      )
      expect(Rhoella.unit_preferences("ja")["length"]["person-height"])
        .to eq([{ "unit" => "centimeter" }])
      expect(Rhoella.unit_preferences("es-419")["length"]["default"])
        .to eq(Rhoella.unit_preferences("en-001")["length"]["default"])
      expect(Rhoella.unit_preferences("ar")["length"]["person-height"])
        .to eq([{ "unit" => "meter-and-centimeter" }])
    end

    it "resolves a subtag locale through the ladder and misses unknown locales" do
      expect(Rhoella.unit_preferences("fr-FR")).to eq(Rhoella.unit_preferences("fr"))
      expect(Rhoella.unit_preferences("zh-Hant-TW"))
        .to eq(Rhoella.unit_preferences("zh-Hant"))
      expect(Rhoella.unit_preferences("en-GB-x"))
        .to eq(Rhoella.unit_preferences("en-GB"))
      expect(Rhoella.unit_preferences("ar-EG")).to eq(Rhoella.unit_preferences("ar"))
      expect(Rhoella.unit_preferences("sr-Latn-RS")).to eq(Rhoella.unit_preferences("sr"))
      expect(Rhoella.unit_preferences("xx")).to be_nil
    end
  end

  describe "unit_preference" do
    it "returns the ranked list for a category and usage" do
      expect(Rhoella.unit_preference("length", "en"))
        .to eq([{ "unit" => "mile" }, { "unit" => "foot" }, { "unit" => "inch" }])
      expect(Rhoella.unit_preference("area", "en", usage: "land"))
        .to eq([{ "unit" => "acre" }])
      expect(Rhoella.unit_preference("volume", "en", usage: "fluid").map { |e| e["unit"] })
        .to eq(%w[gallon quart pint cup fluid-ounce tablespoon teaspoon])
      expect(Rhoella.unit_preference("mass", "en", usage: "person"))
        .to eq([{ "unit" => "pound" }, { "unit" => "pound-and-ounce" }])
      expect(Rhoella.unit_preference("consumption", "en", usage: "vehicle-fuel"))
        .to eq([{ "unit" => "mile-per-gallon" }])
      expect(Rhoella.unit_preference("power", "en", usage: "engine"))
        .to eq([{ "unit" => "horsepower" }])
      expect(Rhoella.unit_preference("speed", "en", usage: "wind"))
        .to eq([{ "unit" => "mile-per-hour" }])
      expect(Rhoella.unit_preference("temperature", "en", usage: "weather"))
        .to eq([{ "unit" => "fahrenheit" }])
      expect(Rhoella.unit_preference("year-duration", "en", usage: "person-age").first)
        .to eq("unit" => "year-person", "geq" => 2.5)
      expect(Rhoella.unit_preference("pressure", "en", usage: "baromtrc"))
        .to eq([{ "unit" => "inch-ofhg" }])
    end

    it "truncates an unknown usage at the last dash toward default (TR35)" do
      expect(Rhoella.unit_preference("area", "en", usage: "land-agriculture-grain"))
        .to eq(Rhoella.unit_preference("area", "en", usage: "land"))
      expect(Rhoella.unit_preference("length", "en", usage: "person-height-imperial"))
        .to eq(Rhoella.unit_preference("length", "en", usage: "person-height"))
      expect(Rhoella.unit_preference("length", "en", usage: "road-detail"))
        .to eq(Rhoella.unit_preference("length", "en", usage: "road"))
      expect(Rhoella.unit_preference("length", "en", usage: "unknown-usage-name"))
        .to eq(Rhoella.unit_preference("length", "en"))
      expect(Rhoella.unit_preference("volume", "en", usage: "fluid-milk"))
        .to eq(Rhoella.unit_preference("volume", "en", usage: "fluid"))
    end

    it "resolves a subtag locale through the ladder and misses unknown locales" do
      expect(Rhoella.unit_preference("length", "fr-FR"))
        .to eq(Rhoella.unit_preference("length", "fr"))
      expect(Rhoella.unit_preference("length", "en-GB-x"))
        .to eq(Rhoella.unit_preference("length", "en-GB"))
      expect(Rhoella.unit_preference("length", "es-419"))
        .to eq(Rhoella.unit_preference("length", "en-001"))
      expect(Rhoella.unit_preference("length", "xx")).to be_nil
    end

    it "stays loud for an unknown category" do
      expect { Rhoella.unit_preference("bogus", "en") }
        .to raise_error(
          Rhoella::CldrError,
          'unknown unit category "bogus" (area, concentration, consumption, ' \
          "duration, energy, force, length, mass, mass-density, power, " \
          "pressure, speed, temperature, volume, year-duration)"
        )
    end
  end

  it "returns frozen data (the package is sealed)" do
    expect(Rhoella.unit_preferences("en")).to be_frozen
    expect { Rhoella.unit_preferences("en")["length"] = {} }
      .to raise_error(FrozenError)
  end
end
