# frozen_string_literal: true

require "spec_helper"

# The likely subtags (rhoella/rhoella#209): TR35's Add Likely Subtags
# (maximize_locale) and Remove Likely Subtags (minimize_locale).
RSpec.describe "the likely subtags" do
  describe "maximize_locale" do
    it "fills the missing script and region from the likely table" do
      expect(Rhoella.maximize_locale("en")).to eq("en-Latn-US")
      expect(Rhoella.maximize_locale("en-US")).to eq("en-Latn-US")
      expect(Rhoella.maximize_locale("zh")).to eq("zh-Hans-CN")
      expect(Rhoella.maximize_locale("zh-TW")).to eq("zh-Hant-TW")
      expect(Rhoella.maximize_locale("zh-Hant")).to eq("zh-Hant-TW")
      expect(Rhoella.maximize_locale("sr-ME")).to eq("sr-Latn-ME")
      expect(Rhoella.maximize_locale("abq-TR")).to eq("abq-Latn-TR")
    end

    it "resolves und-language ids and strips Zzzz/ZZ before the lookup" do
      expect(Rhoella.maximize_locale("und")).to eq("en-Latn-US")
      expect(Rhoella.maximize_locale("und-TW")).to eq("zh-Hant-TW")
      expect(Rhoella.maximize_locale("und-Arab-AF")).to eq("fa-Arab-AF")
      expect(Rhoella.maximize_locale("und-Latn-US")).to eq("en-Latn-US")
      expect(Rhoella.maximize_locale("en-ZZ")).to eq("en-Latn-US")
      expect(Rhoella.maximize_locale("en-Latn-ZZ")).to eq("en-Latn-US")
      expect(Rhoella.maximize_locale("es-419")).to eq("es-Latn-419")
    end

    it "returns a full three-subtag id unchanged and normalizes case and separators" do
      expect(Rhoella.maximize_locale("en-Latn-US")).to eq("en-Latn-US")
      expect(Rhoella.maximize_locale("de-Latn-DE")).to eq("de-Latn-DE")
      expect(Rhoella.maximize_locale("EN-us")).to eq("en-Latn-US")
      expect(Rhoella.maximize_locale("en_US")).to eq("en-Latn-US")
    end

    it "returns nil when no lookup entry matches" do
      expect(Rhoella.maximize_locale("xx")).to be_nil
      expect(Rhoella.maximize_locale("xx-YY")).to be_nil
    end
  end

  describe "minimize_locale" do
    it "removes the fields maximize would add, region first by default" do
      expect(Rhoella.minimize_locale("en-Latn-US")).to eq("en")
      expect(Rhoella.minimize_locale("de-Latn-DE")).to eq("de")
      expect(Rhoella.minimize_locale("zh-Hant")).to eq("zh-TW")
      expect(Rhoella.minimize_locale("zh-TW")).to eq("zh-TW")
      expect(Rhoella.minimize_locale("zh-Hant-TW")).to eq("zh-TW")
      expect(Rhoella.minimize_locale("sr-ME")).to eq("sr-ME")
      expect(Rhoella.minimize_locale("und")).to eq("en")
    end

    it "favors the script with favor: script" do
      expect(Rhoella.minimize_locale("zh-TW", favor: "script")).to eq("zh-Hant")
      expect(Rhoella.minimize_locale("zh-Hant", favor: "script")).to eq("zh-Hant")
      expect(Rhoella.minimize_locale("zh-Hant-TW", favor: "script")).to eq("zh-Hant")
      expect(Rhoella.minimize_locale("zh", favor: "script")).to eq("zh")
    end

    it "returns nil when the locale has no likely entry" do
      expect(Rhoella.minimize_locale("xx")).to be_nil
      expect(Rhoella.minimize_locale("xx-YY")).to be_nil
    end

    it "stays loud for an unknown favor" do
      expect { Rhoella.minimize_locale("en", favor: "x") }
        .to raise_error(Rhoella::CldrError,
                        'unknown minimize favor "x" (region, script)')
    end
  end
end
