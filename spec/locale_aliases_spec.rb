# frozen_string_literal: true

require "spec_helper"

# The locale aliases (rhoella/rhoella#215): TR35 Annex C canonical_locale —
# the alias rules loop, the BCP47 legacy rules and the Territory Exception.
RSpec.describe "the locale aliases" do
  describe "canonical_locale" do
    it "applies the language, script, territory and variant alias rules" do
      expect(Rhoella.canonical_locale("iw")).to eq("he")
      expect(Rhoella.canonical_locale("in")).to eq("id")
      expect(Rhoella.canonical_locale("ji")).to eq("yi")
      expect(Rhoella.canonical_locale("iw-IL")).to eq("he-IL")
      expect(Rhoella.canonical_locale("sh")).to eq("sr-Latn")
      expect(Rhoella.canonical_locale("sh-RS")).to eq("sr-Latn-RS")
      expect(Rhoella.canonical_locale("en-UK")).to eq("en-GB")
      expect(Rhoella.canonical_locale("zh-guoyu")).to eq("zh")
      expect(Rhoella.canonical_locale("hy-arevmda")).to eq("hyw")
      expect(Rhoella.canonical_locale("und-Qaai")).to eq("und-Zinh")
      expect(Rhoella.canonical_locale("und-heploc")).to eq("und-alalc97")
      expect(Rhoella.canonical_locale("und-aaland")).to eq("und-AX")
    end

    it "resolves the multi-replacement territories via the Territory Exception" do
      expect(Rhoella.canonical_locale("ru-SU")).to eq("ru-RU")
      expect(Rhoella.canonical_locale("uk-SU")).to eq("uk-UA")
      expect(Rhoella.canonical_locale("en-SU")).to eq("en-RU")
      expect(Rhoella.canonical_locale("en-AN")).to eq("en-CW")
      expect(Rhoella.canonical_locale("pap-AN")).to eq("pap-CW")
    end

    it "applies the ordered rules in sequence (the variant set rule first)" do
      expect(Rhoella.canonical_locale("und-hepburn-heploc")).to eq("und-alalc97")
      expect(Rhoella.canonical_locale("ja-Latn-hepburn-heploc")).to eq("ja-Latn-alalc97")
      expect(Rhoella.canonical_locale("sh-YU")).to eq("sr-Latn-RS")
    end

    it "applies the BCP47 legacy rules" do
      expect(Rhoella.canonical_locale("i-mingo")).to eq("see-x-i-mingo")
      expect(Rhoella.canonical_locale("no-bok")).to eq("nb")
      expect(Rhoella.canonical_locale("zh-cmn-Hans")).to eq("zh-Hans")
      expect(Rhoella.canonical_locale("en-GB-oed")).to eq("en-GB-oxendict")
      expect(Rhoella.canonical_locale("sgn-BE-FR")).to eq("sfb")
    end

    it "canonicalizes the syntax (case, variant order, the initial script subtag)" do
      expect(Rhoella.canonical_locale("EN-us")).to eq("en-US")
      expect(Rhoella.canonical_locale("en_US")).to eq("en-US")
      expect(Rhoella.canonical_locale("ZH-hant-tw")).to eq("zh-Hant-TW")
      expect(Rhoella.canonical_locale("en-scouse-fonipa")).to eq("en-fonipa-scouse")
      expect(Rhoella.canonical_locale("Latn-US")).to eq("und-Latn-US")
      expect(Rhoella.canonical_locale("root")).to eq("root")
      expect(Rhoella.canonical_locale("en")).to eq("en")
      expect(Rhoella.canonical_locale("und")).to eq("und")
    end
  end
end
