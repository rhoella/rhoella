# frozen_string_literal: true

require "spec_helper"
require "timeout"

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

  describe "NFC/NFD/NFKC/NFKD over the baked UCD 18.0.0 tables (rhoella/rhoella#470)" do
    before { Rhoella.publish_ractor_state! }

    def ractor_value(probe)
      ractor = Ractor.new(&probe)
      Timeout.timeout(120) do
        defined?(Ractor::Port) ? ractor.value : ractor.take
      end
    end

    def cp_hexes(text)
      text.codepoints.map { |c| format("%04X", c) }
    end

    it "normalizes the four forms from the baked tables in the main Ractor" do
      expect(Rhoella.transliterate("\uFB01", "NFKC")).to eq("fi")
      expect(Rhoella.transliterate("\uFF21\uFF22", "NFKC")).to eq("AB")
      expect(Rhoella.transliterate("\u00A8", "NFKC")).to eq(" \u0308")
      expect(Rhoella.transliterate("\u2460", "NFKC")).to eq("1")
      expect(Rhoella.transliterate("\u3378", "NFKC")).to eq("dm2")
      expect(Rhoella.transliterate("\u01C4", "NFKC")).to eq("D\u017D")
      expect(Rhoella.transliterate("\u0558", "NFKC")).to eq("\u0567")
      expect(Rhoella.transliterate("\u209D", "NFKC")).to eq("w")
      expect(cp_hexes(Rhoella.transliterate("\u01C4", "NFKD"))).to eq(%w[0044 005A 030C])
      expect(cp_hexes(Rhoella.transliterate("\u0385", "NFKD"))).to eq(%w[0020 0308 0301])
      expect(cp_hexes(Rhoella.transliterate("\u00C5", "NFD"))).to eq(%w[0041 030A])
      expect(Rhoella.transliterate("\u212B", "NFC")).to eq("\u00C5")
      expect(Rhoella.transliterate("A\u030A", "NFC")).to eq("\u00C5")
      # U+0958 is Full_Composition_Exclusion: NFC decomposes it to
      # U+0915 U+093C and never recomposes.
      expect(Rhoella.transliterate("\u0958", "NFC")).to eq("\u0915\u093C")
      expect(Rhoella.transliterate("\u0958", "NFKC")).to eq("\u0915\u093C")
      expect(Rhoella.transliterate("\uAC01", "NFC")).to eq("\uAC01")
      expect(cp_hexes(Rhoella.transliterate("a\u05B1\u05B0\u094D\u05C8b", "NFD")))
        .to eq(%w[0061 094D 05B0 05C8 05B1 0062])
    end

    it "serves NFKC/NFKD (and NFC/NFD) identically in a worker Ractor" do
      skip "worker Ractors need Ruby >= 3.1" if RUBY_VERSION < "3.1"

      corpus = ["\uFB01", "\uFF21\uFF22", "\u00A8", "\u2460", "\u3378", "\u01C4",
                "\u0558", "\u209D", "\u212B", "A\u030A", "\u0958", "\u0385",
                "\uAC01", "e\u0301", "\u0958\u093C", "\u3378\u2460"]
      ops = %w[NFC NFD NFKC NFKD]
      main = ops.to_h { |op| [op, corpus.map { |s| Rhoella.transliterate(s, op) }] }
      probe = proc do
        begin
          c = ["\uFB01", "\uFF21\uFF22", "\u00A8", "\u2460", "\u3378", "\u01C4",
               "\u0558", "\u209D", "\u212B", "A\u030A", "\u0958", "\u0385",
               "\uAC01", "e\u0301", "\u0958\u093C", "\u3378\u2460"]
          o = %w[NFC NFD NFKC NFKD]
          [:ok, o.to_h { |op| [op, c.map { |s| Rhoella.transliterate(s, op) }] }]
        rescue Exception => e
          [:err, e.class.name, e.message]
        end
      end
      got = ractor_value(probe)
      expect(got[0]).to eq(:ok), got.inspect
      expect(got[1]).to eq(main)
      expect(got[1]["NFKC"][0]).to eq("fi")
      expect(got[1]["NFKD"][4]).to eq("dm2")
      expect(got[1]["NFC"][8]).to eq("\u00C5")
      expect(Rhoella::Cldr.normalization["unicode_version"]).to eq("18.0.0")
    end

    it "pins the composition-exclusion shadow case (U+212B vs U+00C5)" do
      # Both expand to 0041 030A; U+212B is a Full_Composition_Exclusion
      # code point, so the composition must choose U+00C5.
      expect(Rhoella::Cldr.normalization["composition_exclusions"]).to include("U+212B")
      expect(Rhoella.transliterate("A\u030A", "NFC")).to eq("\u00C5")
      expect(Rhoella.transliterate("\u212B", "NFC")).to eq("\u00C5")
      expect(Rhoella.transliterate("\u212B", "NFD")).to eq("A\u030A")
    end
  end
end
