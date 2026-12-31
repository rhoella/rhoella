# frozen_string_literal: true

require "spec_helper"

# CLDR unit conversion (rhoella/rhoella#445): the conversion tables
# (unit-conversion.json) and the locale unit preferences.
RSpec.describe "CLDR unit conversion" do
  describe "Rhoella.convert_unit" do
    it "converts length, mass, time and speed with exact decimal arithmetic" do
      expect(Rhoella.convert_unit(1, from: "kilometer", to: "mile")).to eq("0.621371192237334")
      expect(Rhoella.convert_unit(1, from: "mile", to: "kilometer")).to eq("1.609344")
      expect(Rhoella.convert_unit(1, from: "meter", to: "foot")).to eq("3.28083989501312")
      expect(Rhoella.convert_unit(5, from: "foot", to: "inch")).to eq("60")
      expect(Rhoella.convert_unit(1, from: "hour", to: "second")).to eq("3600")
      expect(Rhoella.convert_unit(1, from: "mile-per-hour", to: "kilometer-per-hour")).to eq("1.609344")
      expect(Rhoella.convert_unit(1, from: "kilometer-per-hour", to: "meter-per-second"))
        .to eq("0.277777777777778")
    end

    it "handles the temperature offsets exactly" do
      expect(Rhoella.convert_unit(0, from: "celsius", to: "fahrenheit")).to eq("32")
      expect(Rhoella.convert_unit(100, from: "celsius", to: "fahrenheit")).to eq("212")
      expect(Rhoella.convert_unit(32, from: "fahrenheit", to: "celsius")).to eq("0")
      expect(Rhoella.convert_unit(-40, from: "celsius", to: "fahrenheit")).to eq("-40")
      expect(Rhoella.convert_unit(36.6, from: "celsius", to: "fahrenheit")).to eq("97.88")
      expect(Rhoella.convert_unit(0, from: "celsius", to: "kelvin")).to eq("273.15")
    end

    it "handles prefixes, compounds and the deprecated unit aliases" do
      expect(Rhoella.convert_unit(3.5, from: "kilometer", to: "meter")).to eq("3500")
      expect(Rhoella.convert_unit(2500, from: "millisecond", to: "second")).to eq("2.5")
      expect(Rhoella.convert_unit(1, from: "gibibyte", to: "byte")).to eq("1073741824")
      expect(Rhoella.convert_unit(1, from: "kilowatt-hour", to: "joule")).to eq("3600000")
      expect(Rhoella.convert_unit(1, from: "pound-per-square-inch", to: "pascal"))
        .to eq("6894.75729316836")
      expect(Rhoella.convert_unit(1, from: "inch-hg", to: "inch-ofhg")).to eq("1")
      expect(Rhoella.convert_unit(5, from: "part-per-million", to: "part-per-1e6")).to eq("5")
      expect(Rhoella.convert_unit(10, from: "meter-per-second-squared", to: "meter-per-square-second"))
        .to eq("10")
    end

    it "evaluates the Beaufort wind scale (v = 0.836 × B^(3/2))" do
      expect(Rhoella.convert_unit(10, from: "beaufort", to: "meter-per-second")).to eq("26.436641239")
      expect(Rhoella.convert_unit(10, from: "meter-per-second", to: "beaufort")).to eq("5.23033069211")
      expect(Rhoella.convert_unit(0, from: "beaufort", to: "meter-per-second")).to eq("0")
    end

    it "accepts Integer, Float, Rational and decimal String values" do
      expect(Rhoella.convert_unit("2.5", from: "meter", to: "centimeter")).to eq("250")
      expect(Rhoella.convert_unit(2.5, from: "meter", to: "centimeter")).to eq("250")
      expect(Rhoella.convert_unit(Rational(5, 2), from: "meter", to: "centimeter")).to eq("250")
    end

    it "raises named errors for unknown and incompatible units" do
      expect { Rhoella.convert_unit(1, from: "meter", to: "second") }
        .to raise_error(Rhoella::UnitConversion::IncompatibleUnitsError)
      expect { Rhoella.convert_unit(1, from: "nope", to: "meter") }
        .to raise_error(Rhoella::UnitConversion::UnknownUnitError)
      expect { Rhoella.convert_unit(1, from: "foot-and-inch", to: "meter") }
        .to raise_error(ArgumentError)
      expect { Rhoella.convert_unit(1, from: "meter", to: "foot-and-inch") }
        .to raise_error(ArgumentError)
      expect { Rhoella.convert_unit(-5, from: "beaufort", to: "meter-per-second") }
        .to raise_error(Rhoella::UnitConversion::Error)
    end
  end

  describe "Rhoella.convert_unit_to_parts" do
    it "decomposes a value into a mixed unit chain" do
      expect(Rhoella.convert_unit_to_parts(1.88, from: "meter", to: "foot-and-inch"))
        .to eq([{ "unit" => "foot", "value" => "6" },
                { "unit" => "inch", "value" => "2.01574803149606" }])
      expect(Rhoella.convert_unit_to_parts(90, from: "second", to: "minute-and-second"))
        .to eq([{ "unit" => "minute", "value" => "1" },
                { "unit" => "second", "value" => "30" }])
      expect(Rhoella.convert_unit_to_parts(1.5, from: "kilogram", to: "pound-and-ounce"))
        .to eq([{ "unit" => "pound", "value" => "3" },
                { "unit" => "ounce", "value" => "4.91094292437062" }])
    end

    it "accepts an Array of target units and a single target" do
      expect(Rhoella.convert_unit_to_parts(3661, from: "second", to: %w[hour minute second]))
        .to eq([{ "unit" => "hour", "value" => "1" },
                { "unit" => "minute", "value" => "1" },
                { "unit" => "second", "value" => "1" }])
      expect(Rhoella.convert_unit_to_parts(5, from: "foot", to: "inch"))
        .to eq([{ "unit" => "inch", "value" => "60" }])
    end

    it "rejects an incompatible chain" do
      expect { Rhoella.convert_unit_to_parts(1, from: "meter", to: %w[foot second]) }
        .to raise_error(Rhoella::UnitConversion::IncompatibleUnitsError)
    end
  end

  describe "Rhoella.convert_unit_to_preferred" do
    it "applies the locale preference list and the geq thresholds" do
      expect(Rhoella.convert_unit_to_preferred(5, from: "kilometer", locale: "en-US"))
        .to eq("unit" => "mile",
               "parts" => [{ "unit" => "mile", "value" => "3.10685596118667" }])
      expect(Rhoella.convert_unit_to_preferred(0.5, from: "kilometer", locale: "en-US"))
        .to eq("unit" => "foot",
               "parts" => [{ "unit" => "foot", "value" => "1640.41994750656" }])
      expect(Rhoella.convert_unit_to_preferred(5, from: "kilometer", locale: "fr"))
        .to eq("unit" => "kilometer",
               "parts" => [{ "unit" => "kilometer", "value" => "5" }])
    end

    it "decomposes a mixed candidate (foot-and-inch, meter-and-centimeter, stone-and-pound)" do
      expect(Rhoella.convert_unit_to_preferred(1.88, from: "meter", locale: "en-US",
                                                                 usage: "person-height"))
        .to eq("unit" => "foot-and-inch",
               "parts" => [{ "unit" => "foot", "value" => "6" },
                           { "unit" => "inch", "value" => "2.01574803149606" }])
      expect(Rhoella.convert_unit_to_preferred(1.88, from: "meter", locale: "fr",
                                                                 usage: "person-height"))
        .to eq("unit" => "meter-and-centimeter",
               "parts" => [{ "unit" => "meter", "value" => "1" },
                           { "unit" => "centimeter", "value" => "88" }])
      expect(Rhoella.convert_unit_to_preferred(70, from: "kilogram", locale: "en-GB",
                                                                 usage: "person"))
        .to eq("unit" => "stone-and-pound",
               "parts" => [{ "unit" => "stone", "value" => "11" },
                           { "unit" => "pound", "value" => "0.323583529414307" }])
    end

    it "resolves the territory, the temperature and the usage aliases" do
      expect(Rhoella.convert_unit_to_preferred(20, from: "celsius", locale: "en-US"))
        .to eq("unit" => "fahrenheit",
               "parts" => [{ "unit" => "fahrenheit", "value" => "68" }])
      expect(Rhoella.convert_unit_to_preferred(20, from: "celsius", locale: "de"))
        .to eq("unit" => "celsius", "parts" => [{ "unit" => "celsius", "value" => "20" }])
      expect(Rhoella.convert_unit_to_preferred(50, from: "second", locale: "en-US", usage: "media"))
        .to eq("unit" => "second", "parts" => [{ "unit" => "second", "value" => "50" }])
      expect(Rhoella.convert_unit_to_preferred(50, from: "second", locale: "en-US",
                                                                 usage: "music-track"))
        .to eq("unit" => "second", "parts" => [{ "unit" => "second", "value" => "50" }])
    end

    it "falls back to the base unit when the locale or quantity has no preference list" do
      expect(Rhoella.convert_unit_to_preferred(5, from: "kilometer", locale: "xx"))
        .to eq("unit" => "meter", "parts" => [{ "unit" => "meter", "value" => "5000" }])
      expect(Rhoella.convert_unit_to_preferred(2.5, from: "meter-per-second-squared",
                                                    locale: "en-US"))
        .to eq("unit" => "meter-per-square-second",
               "parts" => [{ "unit" => "meter-per-square-second", "value" => "2.5" }])
    end

    it "uses the absolute value for the thresholds and amplifies the sign on conversion" do
      expect(Rhoella.convert_unit_to_preferred(-5, from: "kilometer", locale: "en-US"))
        .to eq("unit" => "mile",
               "parts" => [{ "unit" => "mile", "value" => "-3.10685596118667" }])
    end

    it "raises for an unknown input unit" do
      expect { Rhoella.convert_unit_to_preferred(1, from: "nope", locale: "en-US") }
        .to raise_error(Rhoella::UnitConversion::UnknownUnitError)
    end
  end

  describe "Rhoella.unit_quantity" do
    it "resolves the unit's CLDR quantity" do
      expect(Rhoella.unit_quantity("kilometer")).to eq("length")
      expect(Rhoella.unit_quantity("mile-per-hour")).to eq("speed")
      expect(Rhoella.unit_quantity("kilowatt-hour")).to eq("energy")
      expect(Rhoella.unit_quantity("foot-and-inch")).to eq("length")
      expect(Rhoella.unit_quantity("nope")).to be_nil
    end
  end
end
