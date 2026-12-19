# frozen_string_literal: true

require "spec_helper"

# The cldr-misc families (rhoella/rhoella#255-#259): exemplar
# characters, context transforms, character labels, typographic names
# and the locale layout.
RSpec.describe "the cldr-misc families" do
  describe "locale_layout" do
    it "returns the locale's text direction facts" do
      expect(Rhoella.locale_layout("en")).to eq(
        "character_order" => "left-to-right", "line_order" => "top-to-bottom"
      )
      expect(Rhoella.locale_layout("ar")["character_order"]).to eq("right-to-left")
      expect(Rhoella.locale_layout("he")["character_order"]).to eq("right-to-left")
      expect(Rhoella.locale_layout("fa")["character_order"]).to eq("right-to-left")
      expect(Rhoella.locale_layout("ur")["character_order"]).to eq("right-to-left")
    end

    it "resolves a subtag locale through the ladder and misses unknown locales" do
      expect(Rhoella.locale_layout("en-US")).to eq(Rhoella.locale_layout("en"))
      expect(Rhoella.locale_layout("fr-FR")).to eq(Rhoella.locale_layout("fr"))
      expect(Rhoella.locale_layout("xx")).to be_nil
    end
  end

  describe "context_transforms / context_transform" do
    it "returns the locale's usage -> context -> transform map" do
      usages = Rhoella.context_transforms("fr")
      expect(usages.dig("languages", "ui_list_or_menu")).to eq("titlecase-firstword")
      expect(Rhoella.context_transform("fr", "languages", "ui_list_or_menu"))
        .to eq("titlecase-firstword")
      expect(Rhoella.context_transform("de", "typographic_names", "stand_alone"))
        .to eq("titlecase-firstword")
      expect(Rhoella.context_transforms("ja")).to eq({})
      expect(Rhoella.context_transform("ja", "languages", "stand_alone")).to be_nil
      expect(Rhoella.context_transform("en", "languages", "bogus")).to be_nil
      expect(Rhoella.context_transform("en", "bogus", "stand_alone")).to be_nil
      expect(Rhoella.context_transforms("xx")).to be_nil
    end
  end

  describe "character_labels / character_label / character_label_pattern" do
    it "returns the locale's labels and patterns" do
      labels = Rhoella.character_labels("en")
      expect(labels["labels"]["digits"]).to eq("digit")
      expect(labels["patterns"]["all"]).to eq("{0} — all")
      expect(Rhoella.character_label("en", "digits")).to eq("digit")
      expect(Rhoella.character_label("de", "digits")).to eq("Ziffern")
      expect(Rhoella.character_label_pattern("en", "strokes_count_one")).to eq("{0} stroke")
      expect(Rhoella.character_label("en", "bogus")).to be_nil
      expect(Rhoella.character_label_pattern("en", "bogus")).to be_nil
      expect(Rhoella.character_labels("xx")).to be_nil
    end
  end

  describe "typographic_names / typographic_name" do
    it "returns the locale's typographic names" do
      names = Rhoella.typographic_names("en")
      expect(names["axis_names"]["ital"]).to eq("italic")
      expect(names["style_names"]["ital-subtype-1"]).to eq("cursive")
      expect(names["feature_names"]["frac"]).to eq("diagonal fractions")
      expect(Rhoella.typographic_name("en", "ital")).to eq("italic")
      expect(Rhoella.typographic_name("en", "ital-subtype-1")).to eq("cursive")
      expect(Rhoella.typographic_name("en", "frac")).to eq("diagonal fractions")
      expect(Rhoella.typographic_name("de", "ital")).to eq("Kursivstellung")
      expect(Rhoella.typographic_name("en", "bogus")).to be_nil
      expect(Rhoella.typographic_names("xx")).to be_nil
    end
  end

  describe "exemplar_characters" do
    it "returns the locale's character sets" do
      chars = Rhoella.exemplar_characters("en")
      expect(chars["exemplar_characters"])
        .to eq("[a b c d e f g h i j k l m n o p q r s t u v w x y z]")
      expect(chars.keys).to include("auxiliary", "index", "numbers", "punctuation")
      expect(Rhoella.exemplar_characters("en-US")).to eq(chars)
      expect(Rhoella.exemplar_characters("xx")).to be_nil
    end
  end

  it "returns frozen data (the package is sealed)" do
    expect(Rhoella.locale_layout("en")).to be_frozen
    expect { Rhoella.locale_layout("en")["line_order"] << "x" }.to raise_error(FrozenError)
    expect(Rhoella.context_transforms("ja")).to be_frozen
  end
end
