# frozen_string_literal: true

require "spec_helper"

# The measurement vocabulary (rhoella/rhoella#212): the resolved
# measurementData record — region, measurement_system, temperature_system,
# paper_size — through the locale ladder.
RSpec.describe "the measurement vocabulary" do
  describe "measurement_data" do
    it "resolves the territory tables through the locale's region" do
      expect(Rhoella.measurement_data("en")).to include(
        "region" => "US", "measurement_system" => "US",
        "temperature_system" => "US", "paper_size" => "US-Letter"
      )
      expect(Rhoella.measurement_data("en-GB")).to include(
        "region" => "GB", "measurement_system" => "UK",
        "temperature_system" => "UK", "paper_size" => "A4"
      )
      expect(Rhoella.measurement_data("fr")).to include(
        "region" => "FR", "measurement_system" => "metric",
        "temperature_system" => "metric", "paper_size" => "A4"
      )
      expect(Rhoella.measurement_data("en-001")).to include(
        "region" => "001", "measurement_system" => "metric",
        "temperature_system" => "metric", "paper_size" => "A4"
      )
    end

    it "carries the paper-size overrides and the temperature-category override" do
      expect(Rhoella.measurement_data("en-CA")).to include(
        "region" => "CA", "measurement_system" => "metric",
        "temperature_system" => "metric", "paper_size" => "US-Letter"
      )
      expect(Rhoella.measurement_data("es-MX")).to include(
        "region" => "MX", "paper_size" => "US-Letter"
      )
      expect(Rhoella.measurement_data("my")).to include(
        "region" => "MM", "measurement_system" => "UK",
        "temperature_system" => "metric", "paper_size" => "A4"
      )
      expect(Rhoella.measurement_data("fil")).to include(
        "region" => "PH", "measurement_system" => "metric",
        "temperature_system" => "metric", "paper_size" => "US-Letter"
      )
    end

    it "resolves a subtag locale through the ladder and misses unknown locales" do
      expect(Rhoella.measurement_data("fr-FR")).to eq(Rhoella.measurement_data("fr"))
      expect(Rhoella.measurement_data("zh-Hant-TW"))
        .to eq(Rhoella.measurement_data("zh-Hant"))
      expect(Rhoella.measurement_data("en-GB-x"))
        .to eq(Rhoella.measurement_data("en-GB"))
      expect(Rhoella.measurement_data("xx")).to be_nil
    end

    it "returns frozen data (the package is sealed)" do
      expect(Rhoella.measurement_data("en")).to be_frozen
      expect { Rhoella.measurement_data("en")["region"] = "GB" }
        .to raise_error(FrozenError)
    end
  end
end
