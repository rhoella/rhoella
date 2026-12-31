# frozen_string_literal: true

require "spec_helper"

# CLDR transforms (rhoella/rhoella#445): the rule-driven transliteration
# engine over the sealed transforms.json rules and the
# unicode-properties.json tables.
RSpec.describe "CLDR transforms" do
  describe "Rhoella.transliterate" do
    it "transliterates the common scripts both ways" do
      expect(Rhoella.transliterate("Привет мир", "Cyrillic-Latin")).to eq("Privet mir")
      expect(Rhoella.transliterate("Privet mir", "Latin-Cyrillic")).to eq("Привет мир")
      expect(Rhoella.transliterate("Ελλάδα", "Greek-Latin")).to eq("Elláda")
      expect(Rhoella.transliterate("Βιολογία-Φυσιολογία", "Greek-Latin"))
        .to eq("Biología-Physiología")
      expect(Rhoella.transliterate("საქართველო", "Georgian-Latin")).to eq("sakartvelo")
      expect(Rhoella.transliterate("Москва", "Russian-Latin/BGN")).to eq("Moskva")
    end

    it "transliterates CJK, Hangul and the Indic/Arabic/Hebrew scripts" do
      expect(Rhoella.transliterate("こんにちは", "Hiragana-Latin")).to eq("kon'nichiha")
      expect(Rhoella.transliterate("コンニチハ", "Katakana-Latin")).to eq("kon'nichiha")
      expect(Rhoella.transliterate("中国文化", "Han-Latin")).to eq("zhōng guó wén huà")
      expect(Rhoella.transliterate("안녕하세요", "Hangul-Latin")).to eq("annyeonghaseyo")
      expect(Rhoella.transliterate("नमस्ते", "Devanagari-Latin")).to eq("namastē")
      expect(Rhoella.transliterate("مرحبا", "Arabic-Latin")).to eq("mrḥbạ")
      expect(Rhoella.transliterate("שלום", "Hebrew-Latin")).to eq("şlwm")
    end

    it "evaluates the ICU builtin full/half-width transforms (with kana composition)" do
      expect(Rhoella.transliterate("ＡＢＣａｂｃ１２３", "Fullwidth-Halfwidth")).to eq("ABCabc123")
      expect(Rhoella.transliterate("アイウガ", "Fullwidth-Halfwidth")).to eq("ｱｲｳｶﾞ")
      expect(Rhoella.transliterate("ABCabc123", "Halfwidth-Fullwidth")).to eq("ＡＢＣａｂｃ１２３")
      expect(Rhoella.transliterate("ｱｲｳｶﾞ", "Halfwidth-Fullwidth")).to eq("アイウガ")
    end

    it "runs the predefined Unicode operations" do
      expect(Rhoella.transliterate("e\u0301", "NFC")).to eq("é")
      expect(Rhoella.transliterate("é", "NFD")).to eq("e\u0301")
      expect(Rhoella.transliterate("Hello", "Lower")).to eq("hello")
      expect(Rhoella.transliterate("straße", "Upper")).to eq("STRASSE")
    end

    it "titlecases like ICU's Any-Title (first cased letter of each word, rest lowercase)" do
      expect(Rhoella.transliterate("hello world. can't stop", "Any-Title"))
        .to eq("Hello World. Can't Stop")
      expect(Rhoella.transliterate("ǆungla", "Title")).to eq("ǅungla")
      expect(Rhoella.transliterate("ijsselmeer en ijsland", "nl-t-d0-title"))
        .to eq("IJsselmeer En IJsland")
      expect(Rhoella.transliterate("het IJsselmeer", "nl-t-d0-title"))
        .to eq("Het IJsselmeer")
    end

    it "evaluates UnicodeSet string elements ({abc}) in sets and keys" do
      expect(Rhoella.transliterate("ԵՎ", "Armenian-Latin/BGN")).to eq("YEV")
      expect(Rhoella.transliterate("Եվ", "Armenian-Latin/BGN")).to eq("Yev")
      expect(Rhoella.transliterate("Հայաստան", "Armenian-Latin/BGN")).to eq("Hayastan")
      expect(Rhoella.transliterate("ሁለቱም", "am-fonipa-t-am")).to eq("hu.lə.tu.mɨ")
      expect(Rhoella.transliterate("i", "cy-fonipa-t-cy")).to eq("ˈiː")
      expect(Rhoella.transliterate("zhōng guó", "und-pinyin-t-d0-npinyin"))
        .to eq("zhong1 guo2")
    end

    it "matches a set containing the text boundary in the key (the aether)" do
      # fa-fonipa-t-fa: the key is the alef, the tanwin and one element
      # of $BOUNDARY ([^[:L:][:M:][:N:]]), whose complement contains the
      # aether at the end of the text.
      expect(Rhoella.transliterate("اً", "fa-fonipa-t-fa")).to eq("æn")
      expect(Rhoella.transliterate("بَعْداً", "fa-fonipa-t-fa")).to eq("bæʔdæn")
    end

    it "parses the CLDR rule escapes: \\xHH, quoted backslashes, the width inverse, Title chains" do
      expect(Rhoella.transliterate("ኢትዮጵያ", "Ethiopic-Latin/ES3842")).to eq("ityopya")
      expect(Rhoella.transliterate("፨ ፠ ፧", "Ethiopic-Latin/ES3842")).to eq("# + ?")
      expect(Rhoella.transliterate("ＴＥＳＴ ﹨ ﹩", "und-t-und-latn-d0-ascii"))
        .to eq("TEST \\ $")
      expect(Rhoella.transliterate("φ ꞎ", "IPA-XSampa")).to eq("p\\ K`")
      expect(Rhoella.transliterate("zhong guo.", "Spacedhan-Han"))
        .to eq("ｚｈｏｎｇ　ｇｕｏ．")
    end

    it "leaves unrelated scripts untouched and resolves the inverse alias" do
      expect(Rhoella.transliterate("あア", "Hiragana-Latin")).to eq("aア")
      expect(Rhoella.transliterate("Elláda", "Latin-Greek")).to eq("Ἐλλάδα")
    end

    it "raises a named error for an unknown or unsupported id" do
      expect { Rhoella.transliterate("x", "No-Such-Transform") }
        .to raise_error(Rhoella::Transforms::UnknownTransformError)
      expect { Rhoella.transliterate("x", "Thai-Latin") }
        .to raise_error(Rhoella::Transforms::UnsupportedTransformError, /Any-BreakInternal/)
    end
  end

  describe "Rhoella.transform_lookup" do
    it "resolves forward, backward and BCP 47 aliases through the baked index" do
      expect(Rhoella.transform_lookup("Cyrillic-Latin"))
        .to eq("transform" => "Cyrillic-Latin", "direction" => "forward", "supported" => true)
      expect(Rhoella.transform_lookup("Latin-Cyrillic"))
        .to eq("transform" => "Cyrillic-Latin", "direction" => "backward", "supported" => true)
      expect(Rhoella.transform_lookup("und-Latn-t-und-cyrl"))
        .to eq("transform" => "Cyrillic-Latin", "direction" => "forward", "supported" => true)
      expect(Rhoella.transform_lookup("Katakana-Latin"))
        .to eq("transform" => "Latin-Katakana", "direction" => "backward", "supported" => true)
    end

    it "resolves the CLDR script short names and the predefined operations" do
      expect(Rhoella.transform_lookup("Hira-Latin")["transform"]).to eq("Hiragana-Latin")
      expect(Rhoella.transform_lookup("Kana-Latin")["transform"]).to eq("Latin-Katakana")
      expect(Rhoella.transform_lookup("Hani-Latn")["transform"]).to eq("Han-Latin")
      expect(Rhoella.transform_lookup("cyrillic-latin")["transform"]).to eq("Cyrillic-Latin")
      expect(Rhoella.transform_lookup("NFD"))
        .to eq("transform" => "NFD", "direction" => "forward", "supported" => true)
      expect(Rhoella.transform_lookup("Any-Lower")["transform"]).to eq("Lower")
      expect(Rhoella.transform_lookup("Title")["supported"]).to be(true)
      expect(Rhoella.transform_lookup("Any-Title"))
        .to eq("transform" => "Title", "direction" => "forward", "supported" => true)
    end

    it "returns nil for an unknown id" do
      expect(Rhoella.transform_lookup("Nope-Unknown")).to be_nil
    end
  end

  describe "Rhoella.transforms" do
    it "lists the 380 baked transforms with metadata and the supported flag" do
      list = Rhoella.transforms
      expect(list.length).to eq(380)
      expect(list.map { |r| r["id"] }).to eq(list.map { |r| r["id"] }.sort)
      rec = list.find { |r| r["id"] == "Cyrillic-Latin" }
      expect(rec).to include("direction" => "both", "visibility" => "external",
                             "source" => "Cyrl", "target" => "Latn", "supported" => true)
      expect(rec["aliases"]).to include("Cyrillic-Latin")
      expect(rec["backward_aliases"]).to include("Latin-Cyrillic")
      expect(list.find { |r| r["id"] == "Thai-Latin" }["supported"]).to be(false)
      expect(list.count { |r| r["supported"] }).to eq(285)
    end
  end
end
