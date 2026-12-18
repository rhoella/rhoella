# frozen_string_literal: true

require "spec_helper"

# The extension surfaces (rhoella/rhoella#248-#251): the -u- keyword
# parser, the segmentations, the units grammatical variants and the
# derived emoji annotations.
RSpec.describe "the extension surfaces" do
  describe "locale_keywords" do
    it "parses the -u- extension of a locale id" do
      expect(Rhoella.locale_keywords("de-u-co-phonebk")).to eq("co" => "phonebk")
      expect(Rhoella.locale_keywords("en-US-u-ca-gregory-nu-latn"))
        .to eq("ca" => "gregory", "nu" => "latn")
      expect(Rhoella.locale_keywords("en-u-ca-islamic-civil")).to eq("ca" => "islamic-civil")
      expect(Rhoella.locale_keywords("de-u-kr")).to eq("kr" => true)
      expect(Rhoella.locale_keywords("en-u")).to eq({})
      expect(Rhoella.locale_keywords("en")).to be_nil
      expect(Rhoella.locale_keywords("en-x-u-foo")).to be_nil
    end
  end

  describe "segmentations / sentence_suppressions" do
    it "returns the segmentation record and the SentenceBreak suppressions" do
      expect(Rhoella.sentence_suppressions("en")).to include("L.P.", "Alt.", "E.G.")
      expect(Rhoella.sentence_suppressions("en").length).to eq(151)
      expect(Rhoella.sentence_suppressions("de-AT").length).to eq(241)
      expect(Rhoella.sentence_suppressions("en-US")).to eq(Rhoella.sentence_suppressions("en"))
      expect(Rhoella.sentence_suppressions("ja")).to be_nil
      expect(Rhoella.sentence_suppressions("xx")).to be_nil
      expect(Rhoella.segmentations("en")["SentenceBreak"]["standard"]).to be_a(Array)
      expect(Rhoella.segmentations("ja").keys).to include("LineBreak", "WordBreak")
      expect(Rhoella.segmentations("xx")).to be_nil
    end
  end

  describe "unit_gender / unit_grammatical_pattern" do
    it "returns the unit's gender and case-qualified patterns" do
      expect(Rhoella.unit_gender("length-kilometer", "de")).to eq("masculine")
      expect(Rhoella.unit_gender("duration-hour", "de")).to eq("feminine")
      expect(Rhoella.unit_gender("length-kilometer", "en")).to be_nil
      expect(Rhoella.unit_grammatical_pattern("length-kilometer", count: "other",
                                                locale: "de", grammatical_case: "dative"))
        .to eq("{0} Kilometern")
      expect(Rhoella.unit_grammatical_pattern("length-kilometer", count: "other",
                                                locale: "de", grammatical_case: "genitive"))
        .to eq("{0} Kilometer")
      expect(Rhoella.unit_grammatical_pattern("length-kilometer", count: "one",
                                                locale: "de", grammatical_case: "genitive"))
        .to eq("{0} Kilometers")
      expect(Rhoella.unit_grammatical_pattern("length-kilometer", count: "other",
                                                locale: "de", grammatical_case: "nope"))
        .to be_nil
      expect(Rhoella.unit_grammatical_pattern("length-kilometer", count: "other",
                                                locale: "en", grammatical_case: "genitive"))
        .to be_nil
    end
  end

  describe "emoji_derived_annotation / emoji_derived_annotations" do
    it "returns the derived annotation records" do
      expect(Rhoella.emoji_derived_annotations("en").length).to eq(2386)
      expect(Rhoella.emoji_derived_annotations("en-AU").length).to eq(670)
      expect(Rhoella.emoji_derived_annotations("xx")).to be_nil
      expect(Rhoella.emoji_derived_annotation("👋🏻")).to eq(
        "default" => ["bye", "cya", "g2g", "greetings", "gtg", "hand", "hello", "hey",
                      "hi", "later", "light skin tone", "outtie", "ttfn", "ttyl",
                      "wave", "yo", "you"],
        "tts" => ["waving hand: light skin tone"]
      )
      expect(Rhoella.emoji_derived_annotation("👋🏻", "en-AU")).not_to be_nil
      expect(Rhoella.emoji_derived_annotation("😀")).to be_nil
      expect(Rhoella.emoji_derived_annotation("👋🏻", "xx")).to be_nil
    end
  end

  it "returns frozen data (the package is sealed)" do
    expect(Rhoella.segmentations("en")).to be_frozen
    expect { Rhoella.segmentations("en")["SentenceBreak"]["standard"] << "x" }
      .to raise_error(FrozenError)
  end
end
