# frozen_string_literal: true

require "spec_helper"

# The language matching data (rhoella/rhoella#233): the 381-rule
# written language-matching table, the 6 paradigm locales, the 4 match
# variables and the TR35 matching distance (MD).
RSpec.describe "the language matching" do
  describe "language_matching" do
    it "returns the whole record — 381 rules, 6 paradigm locales, 4 variables" do
      data = Rhoella.language_matching
      expect(data["language_match"].length).to eq(381)
      expect(data["language_match"].count { |rule| rule["oneway"] }).to eq(349)
      expect(data["paradigm_locales"]).to eq(%w[en en-GB es es-419 pt-BR pt-PT])
      expect(data["match_variables"].keys).to eq(%w[$americas $cnsar $enUS $maghreb])
      expect(data["match_variable_regions"]["$americas"]).to include("US", "419")
      expect(data["match_variable_regions"]["$enUS"]).to eq(%w[AS CA GU MH MP PH PR UM US VI])
      expect(data["match_variable_regions"]["$cnsar"]).to eq(%w[HK MO])
      expect(data["language_match"].last)
        .to eq("desired" => "*-*-*", "supported" => "*-*-*", "distance" => 4)
    end
  end

  describe "language_match_distance" do
    it "returns 0 for identical locales" do
      expect(Rhoella.language_match_distance("en-AU", "en-AU")).to eq(0)
      expect(Rhoella.language_match_distance("en", "en")).to eq(0)
    end

    it "matches the cluster and paradigm distances" do
      expect(Rhoella.language_match_distance("en-AU", "en-GB")).to eq(3)
      expect(Rhoella.language_match_distance("en-US", "en-GB")).to eq(5)
      expect(Rhoella.language_match_distance("en-US", "en-AU")).to eq(5)
      expect(Rhoella.language_match_distance("es-419", "es-AR")).to eq(4)
      expect(Rhoella.language_match_distance("es-419", "es-ES")).to eq(5)
      expect(Rhoella.language_match_distance("zh-HK", "zh-MO")).to eq(4)
      expect(Rhoella.language_match_distance("sr-Latn", "sr-Cyrl")).to eq(5)
    end

    it "sums the per-subtag distances (language, script, region)" do
      expect(Rhoella.language_match_distance("en", "fr")).to eq(84)
      expect(Rhoella.language_match_distance("zh-Hant", "zh-Hans")).to eq(54)
      expect(Rhoella.language_match_distance("zh-CN", "zh-TW")).to eq(54)
      expect(Rhoella.language_match_distance("nb", "no")).to eq(1)
    end

    it "applies the oneway rules in the desired -> supported direction only" do
      expect(Rhoella.language_match_distance("ja-Hrkt", "ja-Jpan")).to eq(5)
      expect(Rhoella.language_match_distance("ja-Jpan", "ja-Hrkt")).to eq(50)
    end

    it "keeps und unmaximized and takes the default wildcard distances" do
      expect(Rhoella.language_match_distance("und", "en")).to eq(134)
      expect(Rhoella.language_match_distance("en", "und")).to eq(134)
      expect(Rhoella.language_match_distance("und", "und")).to eq(0)
    end
  end

  it "returns frozen data (the package is sealed)" do
    expect(Rhoella.language_matching).to be_frozen
    expect { Rhoella.language_matching["language_match"] << {} }
      .to raise_error(FrozenError)
  end
end
