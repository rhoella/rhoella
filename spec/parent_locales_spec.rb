# frozen_string_literal: true

require "spec_helper"

# The parent locales (rhoella/rhoella#206): the CLDR parentLocale overrides
# — parent_locale (the TR35 inheritance parent) and collation_parent (the
# collation-component overrides).
RSpec.describe "the parent locales" do
  describe "parent_locale" do
    it "returns the explicit parentLocale override when one is registered" do
      expect(Rhoella.parent_locale("en-AU")).to eq("en-001")
      expect(Rhoella.parent_locale("en-GB")).to eq("en-001")
      expect(Rhoella.parent_locale("en-150")).to eq("en-001")
      expect(Rhoella.parent_locale("es-419")).to eq("es")
      expect(Rhoella.parent_locale("es-AR")).to eq("es-419")
      expect(Rhoella.parent_locale("pt-AO")).to eq("pt-PT")
      expect(Rhoella.parent_locale("hi-Latn")).to eq("en-IN")
      expect(Rhoella.parent_locale("zh-Hant")).to eq("und")
      expect(Rhoella.parent_locale("zh-Hant-MO")).to eq("zh-Hant-HK")
      expect(Rhoella.parent_locale("nb")).to eq("no")
      expect(Rhoella.parent_locale("nn")).to eq("no")
      expect(Rhoella.parent_locale("no-NO")).to eq("no")
    end

    it "applies the nonlikelyScript rule: a non-likely-script locale parents to und" do
      expect(Rhoella.parent_locale("ru-Latn")).to eq("und")
      expect(Rhoella.parent_locale("ja-Latn")).to eq("und")
      expect(Rhoella.parent_locale("fr-Cyrl")).to eq("und")
      expect(Rhoella.parent_locale("ar-Latn")).to eq("und")
      expect(Rhoella.parent_locale("en-Dsrt")).to eq("und")
      expect(Rhoella.parent_locale("ru-latn")).to eq("und")
    end

    it "truncates when the script is the language's likely script" do
      expect(Rhoella.parent_locale("en-Latn")).to eq("en")
      expect(Rhoella.parent_locale("zh-Hans")).to eq("zh")
      expect(Rhoella.parent_locale("yue-Hant")).to eq("yue")
      expect(Rhoella.parent_locale("es-Latn")).to eq("es")
      expect(Rhoella.parent_locale("en-latn")).to eq("en")
    end

    it "truncates the last subtag by default, ending at und" do
      expect(Rhoella.parent_locale("en-US")).to eq("en")
      expect(Rhoella.parent_locale("en_GB")).to eq("en-001")
      expect(Rhoella.parent_locale("en-001")).to eq("en")
      expect(Rhoella.parent_locale("de-CH")).to eq("de")
      expect(Rhoella.parent_locale("zh-Hant-TW")).to eq("zh-Hant")
      expect(Rhoella.parent_locale("zh-Hant-HK")).to eq("zh-Hant")
      expect(Rhoella.parent_locale("sr-Latn-RS")).to eq("sr-Latn")
      expect(Rhoella.parent_locale("en-Latn-US")).to eq("en-Latn")
      expect(Rhoella.parent_locale("en")).to eq("und")
      expect(Rhoella.parent_locale("und")).to eq("und")
      expect(Rhoella.parent_locale("xx-YY")).to eq("xx")
      expect(Rhoella.parent_locale("xx")).to eq("und")
      expect(Rhoella.parent_locale("xx-Latn")).to eq("xx")
    end
  end

  describe "collation_parent" do
    it "returns the collation-component override or nil" do
      expect(Rhoella.collation_parent("yue")).to eq("zh-Hant")
      expect(Rhoella.collation_parent("yue-Hant")).to eq("zh-Hant")
      expect(Rhoella.collation_parent("yue-CN")).to eq("zh-Hans")
      expect(Rhoella.collation_parent("yue-Hans-CN")).to eq("zh-Hans")
      expect(Rhoella.collation_parent("yue-Hant-CN")).to be_nil
      expect(Rhoella.collation_parent("zh")).to be_nil
      expect(Rhoella.collation_parent("en")).to be_nil
      expect(Rhoella.collation_parent("xx")).to be_nil
    end
  end
end
