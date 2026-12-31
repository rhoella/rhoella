# frozen_string_literal: true

require "tmpdir"
require "spec_helper"

# Unicode text segmentation (rhoella/rhoella#442): UAX #29 grapheme
# clusters, word and sentence boundaries and UAX #14 line-break
# opportunities over the sealed CLDR 49.1 rule chains and UCD 18.0.0
# property tables. Offsets are Unicode code point indices.
RSpec.describe "Unicode text segmentation" do
  describe "Rhoella.grapheme_boundaries" do
    it "breaks between code points except where UAX #29 forbids" do
      expect(Rhoella.grapheme_boundaries("ab")).to eq([0, 1, 2])
      expect(Rhoella.grapheme_boundaries("\r\n")).to eq([0, 2])       # GB3 CR × LF
      expect(Rhoella.grapheme_boundaries("a\r\nb")).to eq([0, 1, 3, 4])
      expect(Rhoella.grapheme_boundaries("a\u0301b")).to eq([0, 2, 3]) # GB9 × Extend
    end

    it "spans the extended grapheme rules" do
      expect(Rhoella.grapheme_boundaries("क्ष")).to eq([0, 3]) # GB9c Indic conjunct (baked rule 9.3)
      # Unicode 18.0.0 GB9c revision (rhoella-cldr 0.2.54 override):
      # Linker Extend* × Consonant, no leading consonant required
      expect(Rhoella.grapheme_boundaries("\u094D\u0915")).to eq([0, 2])
      expect(Rhoella.grapheme_boundaries("\u094D\u0301\u0915")).to eq([0, 3])
      expect(Rhoella.grapheme_boundaries("\u094D\u200D\u0915")).to eq([0, 3])
      expect(Rhoella.grapheme_boundaries("देवनागरी")).to eq([0, 2, 3, 5, 6, 8])
      expect(Rhoella.grapheme_boundaries("👨‍👩‍👧‍👦x")).to eq([0, 7, 8]) # GB11 emoji ZWJ sequence
      expect(Rhoella.grapheme_boundaries("👍🏽")).to eq([0, 2])       # GB9 Extend modifier
      expect(Rhoella.grapheme_boundaries("1️⃣")).to eq([0, 3])        # keycap (VS16 + enclosing)
      expect(Rhoella.grapheme_boundaries("🇺🇸🇫🇷🇩")).to eq([0, 2, 4, 5]) # GB12/13 RI pairs
    end

    it "counts astral characters as one code point" do
      expect(Rhoella.grapheme_boundaries("𝕳𝖊𝖑𝖑𝖔")).to eq([0, 1, 2, 3, 4, 5])
    end

    it "returns [0] for the empty text" do
      expect(Rhoella.grapheme_boundaries("")).to eq([0])
    end
  end

  describe "Rhoella.word_boundaries" do
    it "breaks between words, punctuation and whitespace — the default word rules" do
      expect(Rhoella.word_boundaries("Hello, world!")).to eq([0, 5, 6, 7, 12, 13])
      expect(Rhoella.word_boundaries("don't")).to eq([0, 5])        # WB6/7 MidNumLetQ
      expect(Rhoella.word_boundaries("3.14")).to eq([0, 4])         # WB11/12 Numeric
      expect(Rhoella.word_boundaries("1,000")).to eq([0, 5])
      expect(Rhoella.word_boundaries("a1b2")).to eq([0, 4])         # WB9/10
      expect(Rhoella.word_boundaries("foo_bar")).to eq([0, 7])      # WB13a/b ExtendNumLet
      expect(Rhoella.word_boundaries("カタカナ")).to eq([0, 4])     # WB13 Katakana
      expect(Rhoella.word_boundaries("  ")).to eq([0, 2])           # WB3d WSegSpace
      expect(Rhoella.word_boundaries("foo\nbar")).to eq([0, 3, 4, 7])
      expect(Rhoella.word_boundaries("U.S.A.")).to eq([0, 5, 6])    # WB6/7 don't join the trailing period
    end

    it "collapses attached ignore characters into their base (WB4)" do
      expect(Rhoella.word_boundaries("a\u0301b")).to eq([0, 3])
      expect(Rhoella.word_boundaries("\u0301abc")).to eq([0, 1, 4]) # leading Extend is its own segment
      expect(Rhoella.word_boundaries("👍\u200D👩")).to eq([0, 3])   # WB3c ZWJ × ExtPict
      expect(Rhoella.word_boundaries("שלום\"עולם\"")).to eq([0, 9, 10]) # WB7.2/7.3
    end

    it "applies the ja and en-US-POSIX word overrides through the ladder" do
      expect(Rhoella.word_boundaries("これはテストです", locale: "ja")).to eq([0, 3, 6, 8])
      expect(Rhoella.word_boundaries("これはテストです", locale: "ja-JP")).to eq([0, 3, 6, 8])
      expect(Rhoella.word_boundaries("これはテストです")).to eq([0, 1, 2, 3, 6, 7, 8])
      expect(Rhoella.word_boundaries("foo.bar")).to eq([0, 7])
      expect(Rhoella.word_boundaries("foo.bar", locale: "en-US-POSIX")).to eq([0, 3, 4, 7])
      expect(Rhoella.word_boundaries("3.14", locale: "en-US-POSIX")).to eq([0, 4])
    end
  end

  describe "Rhoella.sentence_boundaries" do
    it "splits sentences after terminators and keeps closing punctuation and spaces" do
      expect(Rhoella.sentence_boundaries("Hello world. How are you? Fine!"))
        .to eq([0, 13, 26, 31])
      expect(Rhoella.sentence_boundaries("Wait... What?! Yes.")).to eq([0, 8, 15, 19])
      expect(Rhoella.sentence_boundaries("Line1\nLine2")).to eq([0, 6, 11]) # ParaSep
    end

    it "applies the ATerm abbreviation guards" do
      expect(Rhoella.sentence_boundaries("Dr. Smith went home. He slept."))
        .to eq([0, 4, 21, 30])
      expect(Rhoella.sentence_boundaries("a. b")).to eq([0, 4]) # SB8 lowercase continuation
      expect(Rhoella.sentence_boundaries("A. B")).to eq([0, 3, 4])
    end

    it "applies the el sentence override (Greek ; as a terminator) through the ladder" do
      expect(Rhoella.sentence_boundaries("Το κείμενο; Ναί.", locale: "el")).to eq([0, 12, 16])
      expect(Rhoella.sentence_boundaries("Το κείμενο; Ναί.", locale: "el-GR")).to eq([0, 12, 16])
      expect(Rhoella.sentence_boundaries("Το κείμενο; Ναί.")).to eq([0, 16])
      expect(Rhoella.sentence_boundaries("Το κείμενο; Ναί.", locale: "xx")).to eq([0, 16])
    end
  end

  describe "Rhoella.line_break_opportunities" do
    it "lists break positions in (0, n] — no start offset, the end included" do
      expect(Rhoella.line_break_opportunities("ab cd")).to eq([3, 5])
      expect(Rhoella.line_break_opportunities("a\nb")).to eq([2, 3])
      expect(Rhoella.line_break_opportunities("a\r\nb")).to eq([3, 4])
      expect(Rhoella.line_break_opportunities("")).to eq([])
    end

    it "honours glue, spacing and hyphen classes" do
      expect(Rhoella.line_break_opportunities("a\u00A0b")).to eq([3])         # NBSP GL
      expect(Rhoella.line_break_opportunities("word\u200Bbreak")).to eq([5, 10]) # ZWSP
      expect(Rhoella.line_break_opportunities("hyphen\u00ADation")).to eq([7, 12]) # soft hyphen
      expect(Rhoella.line_break_opportunities("a — b")).to eq([2, 4, 5])
      expect(Rhoella.line_break_opportunities("$100")).to eq([4])
      expect(Rhoella.line_break_opportunities("10/20/30")).to eq([8])         # LB25 numeric runs
    end

    it "follows the CJK line rules and the ja override (CJ folded into ID)" do
      expect(Rhoella.line_break_opportunities("「引用」")).to eq([2, 4])
      expect(Rhoella.line_break_opportunities("あいうえお")).to eq([1, 2, 3, 4, 5])
      expect(Rhoella.line_break_opportunities("あいうえお", locale: "ja")).to eq([1, 2, 3, 4, 5])
      expect(Rhoella.line_break_opportunities("「引用」", locale: "zh-Hant")).to eq([2, 4])
    end
  end

  describe "Rhoella.segment" do
    it "cuts the text at the kind's boundaries" do
      expect(Rhoella.segment("héllo", :grapheme)).to eq(%w[h é l l o])
      expect(Rhoella.segment("Hello, world! It's 3.14.", :word))
        .to eq(["Hello", ",", " ", "world", "!", " ", "It's", " ", "3.14", "."])
      expect(Rhoella.segment("Hello world. How are you? Fine!", :sentence))
        .to eq(["Hello world. ", "How are you? ", "Fine!"])
      expect(Rhoella.segment("ab cd", :line)).to eq(["ab ", "cd"])
      expect(Rhoella.segment("ab cd", "line")).to eq(["ab ", "cd"])
      expect(Rhoella.segment("あいうえお", "lines", locale: "ja")).to eq(%w[あ い う え お])
    end

    it "returns [] for the empty text" do
      expect(Rhoella.segment("", :grapheme)).to eq([])
      expect(Rhoella.segment("", :line)).to eq([])
    end

    it "raises ArgumentError for an unknown kind" do
      expect { Rhoella.segment("abc", :wordlike) }
        .to raise_error(ArgumentError, /unknown segmentation kind :wordlike/)
    end
  end

  describe "the loader and the Context" do
    it "compiles independently per context and accepts the explicit context: seam" do
      ctx = Rhoella::Context.new
      expect(Rhoella.word_boundaries("Hello, world!", context: ctx))
        .to eq([0, 5, 6, 7, 12, 13])
      expect(Rhoella.line_break_opportunities("ab cd", context: ctx)).to eq([3, 5])
      expect(Rhoella.segment("héllo", :grapheme, context: ctx)).to eq(%w[h é l l o])
    end

    it "raises the named install hint when no package resolves" do
      fixture = Rhoella::Data.explicit_path(:cldr)
      Rhoella::Cldr.data_path = File.join(Dir.mktmpdir("rhoella-absent"), "none")
      expect { Rhoella.grapheme_boundaries("ab") }
        .to raise_error(Rhoella::CldrError, /no CLDR data package found/)
    ensure
      Rhoella::Cldr.data_path = fixture
    end

    it "exposes the raw artifacts through Cldr" do
      rules = Rhoella::Cldr.segmentation_rules
      expect(rules["rulesets"].keys).to eq(%w[grapheme word sentence line])
      expect(rules["locales"].keys).to eq(%w[el en-US-POSIX ja zh zh-Hant])
      props = Rhoella::Cldr.unicode_properties
      expect(props["unicode_version"]).to eq("18.0.0")
      expect(props["properties"].keys).to include("Line_Break", "Indic_Conjunct_Break",
                                                  "Extended_Pictographic")
    end
  end
end
