# frozen_string_literal: true

require "spec_helper"

# The week data vocabulary (rhoella/rhoella#190): the resolved weekData
# record — region, first_day, min_days, weekend_start, weekend_end and
# week_of_preference — through the locale ladder.
RSpec.describe "the week data vocabulary" do
  describe "week_data" do
    it "resolves the territory tables through the locale's region" do
      expect(Rhoella.week_data("en")).to include(
        "region" => "US", "first_day" => "sun", "min_days" => 1,
        "weekend_start" => "sat", "weekend_end" => "sun",
        "week_of_preference" => %w[weekOfDate weekOfMonth]
      )
      expect(Rhoella.week_data("en-GB")).to include(
        "region" => "GB", "first_day" => "mon", "min_days" => 4
      )
      expect(Rhoella.week_data("en-IN")).to include(
        "region" => "IN", "first_day" => "sun",
        "weekend_start" => "sun", "weekend_end" => "sun"
      )
      expect(Rhoella.week_data("ar")).to include(
        "region" => "EG", "first_day" => "sat",
        "weekend_start" => "fri", "weekend_end" => "sat",
        "week_of_preference" => ["weekOfMonth"]
      )
      expect(Rhoella.week_data("he")).to include(
        "region" => "IL", "weekend_start" => "fri", "weekend_end" => "sat",
        "week_of_preference" => %w[weekOfDate weekOfMonth weekOfInterval]
      )
      expect(Rhoella.week_data("fa")).to include(
        "region" => "IR", "first_day" => "sat",
        "weekend_start" => "fri", "weekend_end" => "fri"
      )
      expect(Rhoella.week_data("fr")).to include(
        "region" => "FR", "first_day" => "mon", "min_days" => 4,
        "week_of_preference" => ["weekOfDate"]
      )
      expect(Rhoella.week_data("af")["week_of_preference"])
        .to eq(%w[weekOfDate weekOfInterval weekOfMonth])
    end

    it "resolves the likely region for regionless locales and falls to 001" do
      expect(Rhoella.week_data("zh")).to include("region" => "CN", "first_day" => "mon")
      expect(Rhoella.week_data("zh-Hant")).to include("region" => "TW", "first_day" => "sun")
      expect(Rhoella.week_data("pt")).to include("region" => "BR", "first_day" => "sun")
      expect(Rhoella.week_data("es-419")).to include("region" => "419", "first_day" => "mon")
      expect(Rhoella.week_data("en-150")).to include("region" => "150", "first_day" => "mon")
      expect(Rhoella.week_data("eo")).to include("region" => "001", "first_day" => "mon")
    end

    it "resolves a subtag locale through the ladder and misses unknown locales" do
      expect(Rhoella.week_data("fr-FR")).to eq(Rhoella.week_data("fr"))
      expect(Rhoella.week_data("zh-Hant-TW")).to eq(Rhoella.week_data("zh-Hant"))
      expect(Rhoella.week_data("pt-BR")).to eq(Rhoella.week_data("pt"))
      expect(Rhoella.week_data("xx")).to be_nil
    end

    it "returns frozen data (the package is sealed)" do
      expect(Rhoella.week_data("en")).to be_frozen
      expect { Rhoella.week_data("en")["first_day"] = "mon" }
        .to raise_error(FrozenError)
    end
  end
end
