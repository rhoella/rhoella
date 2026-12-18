# frozen_string_literal: true

require "spec_helper"

# The emoji annotations data (rhoella/rhoella#239): the 78 CLDR
# annotation locale maps, the per-emoji records and the per-key ladder
# fallback.
RSpec.describe "the emoji annotations" do
  it "exposes the 78 annotation locales" do
    expect(Rhoella::Cldr.annotation_locales.length).to eq(78)
    expect(Rhoella::Cldr.annotation_locales).to include("en", "de", "en-AU")
  end

  describe "emoji_annotations" do
    it "returns the locale's map through the ladder" do
      expect(Rhoella.emoji_annotations("en").length).to eq(1975)
      expect(Rhoella.emoji_annotations("en-US")).to eq(Rhoella.emoji_annotations("en"))
      expect(Rhoella.emoji_annotations("de-AT")).to eq(Rhoella.emoji_annotations("de"))
      expect(Rhoella.emoji_annotations("ja").length).to eq(1975)
      expect(Rhoella.emoji_annotations("en-AU").length).to eq(310) # the partial override map
      expect(Rhoella.emoji_annotations("en-AU")["😃"]).not_to eq(Rhoella.emoji_annotations("en")["😃"])
    end

    it "is nil for a locale the package lacks annotations for" do
      expect(Rhoella.emoji_annotations("bo")).to be_nil
      expect(Rhoella.emoji_annotations("eo")).to be_nil
      expect(Rhoella.emoji_annotations("nb-NO")).to be_nil
      expect(Rhoella.emoji_annotations("xx")).to be_nil
    end
  end

  describe "emoji_annotation" do
    it "returns the record for one emoji" do
      expect(Rhoella.emoji_annotation("😀")).to eq(
        "default" => %w[cheerful cheery face grin grinning happy laugh nice smile smiling teeth],
        "tts" => ["grinning face"]
      )
      expect(Rhoella.emoji_annotation("👍")).to eq(
        "default" => ["+1", "good", "hand", "like", "thumb", "up", "yes"],
        "tts" => ["thumbs up"]
      )
    end

    it "falls back per key through the parent subtag maps" do
      expect(Rhoella.emoji_annotation("😀", "en-AU")).to eq(Rhoella.emoji_annotation("😀", "en"))
      expect(Rhoella.emoji_annotation("😃", "en-AU")).not_to eq(Rhoella.emoji_annotation("😃", "en"))
      expect(Rhoella.emoji_annotation("😀", "de-AT")).to eq(Rhoella.emoji_annotation("😀", "de"))
    end

    it "is nil for an unknown emoji or a locale without annotation data" do
      expect(Rhoella.emoji_annotation("x")).to be_nil
      expect(Rhoella.emoji_annotation("😀", "xx")).to be_nil
      expect(Rhoella.emoji_annotation("😀", "nb-NO")).to be_nil
    end
  end

  it "returns frozen data (the package is sealed)" do
    expect(Rhoella.emoji_annotations("en")).to be_frozen
    expect { Rhoella.emoji_annotations("en")["😀"]["default"] << "x" }
      .to raise_error(FrozenError)
  end
end
