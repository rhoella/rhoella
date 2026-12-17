# frozen_string_literal: true

require "spec_helper"

# The day-period rules (rhoella/rhoella#199): the CLDR dayPeriodRuleSet
# tables and the day_period time-of-day evaluator.
RSpec.describe "the day-period rules" do
  describe "day_period_rules" do
    it "returns the format and selection rule tables for a locale" do
      rules = Rhoella.day_period_rules("en")
      expect(rules["format"]).to include(
        "morning1" => { "from" => "00:00", "before" => "12:00" },
        "afternoon1" => { "from" => "12:00", "before" => "18:00" },
        "evening1" => { "from" => "18:00", "before" => "21:00" },
        "night1" => { "from" => "21:00", "before" => "24:00" },
        "noon" => { "at" => "12:00" },
        "midnight" => { "at" => "00:00" }
      )
      expect(rules["selection"]).not_to have_key("noon")
      expect(Rhoella.day_period_rules("ja")["format"]["night2"])
        .to eq("from" => "23:00", "before" => "04:00")
      expect(Rhoella.day_period_rules("bg")["format"]["night1"])
        .to eq("from" => "22:00", "before" => "04:00")
    end

    it "resolves through the ladder and misses locales without rules" do
      expect(Rhoella.day_period_rules("en-GB")).to eq(Rhoella.day_period_rules("en"))
      expect(Rhoella.day_period_rules("zh-Hant")).to eq(Rhoella.day_period_rules("zh"))
      expect(Rhoella.day_period_rules("hi-Latn")).not_to be_nil
      expect(Rhoella.day_period_rules("be")).to be_nil
      expect(Rhoella.day_period_rules("xx")).to be_nil
    end
  end

  describe "day_period" do
    it "maps a time to the fixed at points first, then the covering interval" do
      expect(Rhoella.day_period("00:00", "en")).to eq("midnight")
      expect(Rhoella.day_period("00:01", "en")).to eq("morning1")
      expect(Rhoella.day_period("11:59", "en")).to eq("morning1")
      expect(Rhoella.day_period("12:00", "en")).to eq("noon")
      expect(Rhoella.day_period("12:01", "en")).to eq("afternoon1")
      expect(Rhoella.day_period("18:00", "en")).to eq("evening1")
      expect(Rhoella.day_period("21:00", "en")).to eq("night1")
      expect(Rhoella.day_period("23:59", "en")).to eq("night1")
    end

    it "handles midnight-spanning intervals and multi-period locales" do
      expect(Rhoella.day_period("23:00", "bg")).to eq("night1")
      expect(Rhoella.day_period("03:59", "bg")).to eq("night1")
      expect(Rhoella.day_period("04:00", "bg")).to eq("morning1")
      expect(Rhoella.day_period("04:00", "ja")).to eq("morning1")
      expect(Rhoella.day_period("19:00", "ja")).to eq("night1")
      expect(Rhoella.day_period("23:00", "ja")).to eq("night2")
      expect(Rhoella.day_period("03:59", "ja")).to eq("night2")
      expect(Rhoella.day_period("12:00", "ja")).to eq("noon")
      expect(Rhoella.day_period("10:00", "de")).to eq("morning2")
      expect(Rhoella.day_period("12:00", "de")).to eq("afternoon1")
      expect(Rhoella.day_period("12:00", "es")).to eq("noon")
      expect(Rhoella.day_period("12:01", "es")).to eq("evening1")
    end

    it "evaluates the selection table on request" do
      expect(Rhoella.day_period("12:00", "en", type: :selection)).to eq("afternoon1")
      expect(Rhoella.day_period("00:00", "en", type: :selection)).to eq("morning1")
      expect(Rhoella.day_period("18:00", "en", type: :selection)).to eq("evening1")
      expect(Rhoella.day_period("00:00", "gsw", type: "selection")).to eq("midnight")
    end

    it "falls back to am/pm for locales without rules and for unknown locales" do
      expect(Rhoella.day_period("10:00", "be")).to eq("am")
      expect(Rhoella.day_period("13:00", "be")).to eq("pm")
      expect(Rhoella.day_period("10:00", "bo")).to eq("am")
      expect(Rhoella.day_period("10:00", "xx")).to eq("am")
      expect(Rhoella.day_period("12:00", "xx")).to eq("pm")
      expect(Rhoella.day_period("23:59", "xx")).to eq("pm")
    end

    it "resolves subtag locales through the ladder" do
      expect(Rhoella.day_period("12:00", "zh-Hant-TW")).to eq(Rhoella.day_period("12:00", "zh"))
      expect(Rhoella.day_period("09:00", "ja-JP")).to eq("morning1")
      expect(Rhoella.day_period("09:00", "en-GB-x")).to eq("morning1")
    end

    it "stays loud for an unknown type or a malformed time" do
      expect { Rhoella.day_period("12:00", "en", type: :other) }
        .to raise_error(Rhoella::CldrError,
                        'unknown day period rule type "other" (format, selection)')
      %w[25:00 12:60 9:00 24:00 noon].each do |time|
        expect { Rhoella.day_period(time, "en") }
          .to raise_error(Rhoella::CldrError,
                          "invalid time #{time.inspect} (HH:MM, 00:00-23:59)")
      end
    end
  end

  it "returns frozen rule data (the package is sealed)" do
    expect(Rhoella.day_period_rules("en")).to be_frozen
    expect { Rhoella.day_period_rules("en")["format"] = {} }
      .to raise_error(FrozenError)
  end
end
