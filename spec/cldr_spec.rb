# frozen_string_literal: true

require "rhoella"

# The sealed CLDR package surface: SPELLOUT/ORDINAL/LIST (the default
# registry), the Kaleidl-style module functions, and the package-fed
# plural rules. Goldens are transcribed from real renders and
# cross-checked against twitter_cldr 6.14 (tools/verify_cldr.rb
# --twitter is the full sweep; the evidence lives on rhoella#22).
RSpec.describe Rhoella::Cldr do
  it "reports the pinned release and the baked locale set" do
    expect(described_class.release).to eq("49.1.0")
    expect(described_class.locales).to include("en", "ja", "zh", "zh-Hant")
    expect(described_class.locales.length).to eq(96)
  end

  it "verifies every artifact against the manifest seal" do
    expect(described_class.verify!).to be(true)
  end

  it "resolves locales through the subtag ladder" do
    expect(Rhoella.spellout(1, locale: "en-US")).to eq("one")
    expect(Rhoella.spellout(1, locale: "zh-Hant-TW")).to eq("一")
    expect(Rhoella.ordinal(2, locale: "ja-JP")).to eq("第二")
  end

  describe "spellout" do
    # Cross-checked: twitter_cldr 42.localize(:en).to_rbnf_s("SpelloutRules",
    # "spellout-cardinal") == "forty-two", and the full 0..200+ sweep in
    # tools/verify_cldr.rb is 222/222 byte-identical for en/ja/zh.
    it "spells the citation cardinal per locale" do
      expect(Rhoella.spellout(42, locale: "en")).to eq("forty-two")
      expect(Rhoella.spellout(42, locale: "ja")).to eq("四十二")
      expect(Rhoella.spellout(42, locale: "zh")).to eq("四十二")
      expect(Rhoella.spellout(42, locale: "zh-Hant")).to eq("四十二")
      expect(Rhoella.spellout(1234, locale: "en")).to eq("one thousand two hundred thirty-four")
      expect(Rhoella.spellout(12_345, locale: "ja")).to eq("一万二千三百四十五")
      expect(Rhoella.spellout(12_345, locale: "zh-Hant")).to eq("一萬二千三百四十五")
      # Gendered locales resolve through the artifact's citation role.
      expect(Rhoella.spellout(2000, locale: "ru")).to eq("две тысячи")
      expect(Rhoella.spellout(21, locale: "fr")).to eq("vingt-et-un")
    end

    it "spells negatives through the -x rule" do
      expect(Rhoella.spellout(-42, locale: "en")).to eq("minus forty-two")
    end

    it "renders the $(cardinal,...)$ plural agreement in the rules" do
      expect(Rhoella.spellout(1000, locale: "ru")).to eq("одна тысяча")
      expect(Rhoella.spellout(2000, locale: "ru")).to eq("две тысячи")
    end

    it "addresses explicit rulesets beyond the role" do
      expect(Rhoella.spellout(1, locale: "en", ruleset: "spellout-numbering")).to eq("one")
    end

    it "fails loudly on locales, rulesets and inputs it cannot serve" do
      expect { Rhoella.spellout(1, locale: "xx") }.to raise_error(
        Rhoella::CldrError, %r{no baked rbnf data for locale "xx"}
      )
      expect { Rhoella.ordinal(1, locale: "en", ruleset: "nonexistent") }
        .to raise_error(Rhoella::CldrError, /ruleset "nonexistent" not found/)
      expect(Rhoella.spellout(4.5, locale: "en")).to eq("four point five")
    end
  end

  describe "ordinal" do
    # Cross-checked: twitter_cldr 1..10 ordinals are first..tenth, and
    # tools/verify_cldr.rb sweeps 222/222 byte-identical for en/ja/zh.
    it "renders the citation ordinal per locale" do
      expect(%w[first second third fourth fifth sixth seventh eighth ninth tenth]).to eq(
        (1..10).map { |n| Rhoella.ordinal(n, locale: "en") }
      )
      expect(Rhoella.ordinal(42, locale: "en")).to eq("forty-second")
      expect(Rhoella.ordinal(107, locale: "de")).to eq("ein­hundert­siebte")
      expect(Rhoella.ordinal(3, locale: "ja")).to eq("第三")
      expect(Rhoella.ordinal(3, locale: "zh")).to eq("第三")
    end

    it "renders the TR35 bracket-pipe alternative on even multiples" do
      # [­>>|ste]: 107 takes the left branch, 100 the pipe's right.
      expect(Rhoella.ordinal(100, locale: "de")).to eq("ein­hundertste")
    end
  end

  describe "calendar_symbols" do
    it "returns the gregorian tables (months, days, dayPeriods)" do
      symbols = Rhoella.calendar_symbols("en")
      expect(symbols.dig("months", "format", "wide", "1")).to eq("January")
      expect(symbols.dig("months", "format", "abbreviated", "1")).to eq("Jan")
      expect(symbols.dig("days", "format", "wide", "mon")).to eq("Monday")
      expect(symbols.dig("dayPeriods", "format", "wide", "am")).to eq("AM")
      expect(symbols.dig("dayPeriods", "format", "wide", "pm")).to eq("PM")
      expect(Rhoella.calendar_symbols("ja").dig("dayPeriods", "format", "wide", "am")).to eq("午前")
      # The completion wave: quarters and eras ride the same table.
      expect(Rhoella.calendar_symbols("en").dig("quarters", "wide", "1")).to eq("1st quarter")
      expect(Rhoella.calendar_symbols("en").dig("quarters", "abbreviated", "1")).to eq("Q1")
      expect(Rhoella.calendar_symbols("en").dig("eras", "wide", "0")).to eq("Before Christ")
      expect(Rhoella.calendar_symbols("en").dig("eras", "abbreviated", "1")).to eq("AD")
      expect(Rhoella.calendar_symbols("fr").dig("eras", "narrow", "1")).to eq("ap. J.-C.")
    end

    it "returns frozen data (the package is sealed)" do
      expect(Rhoella.calendar_symbols("en")).to be_frozen
      expect { Rhoella.calendar_symbols("en")["months"]["format"].delete("wide") }
        .to raise_error(FrozenError)
    end

    it "returns nil for locales the package does not carry" do
      expect(Rhoella.calendar_symbols("xx")).to be_nil
    end

    it "reads the sixteen non-gregorian calendars (rhoella#169)" do
      expect(Rhoella::Cldr::CALENDARS.length).to eq(17)
      expect(Rhoella.calendar_symbols("en", calendar: :buddhist).dig("months", "format", "wide", "1"))
        .to eq("January")
      expect(Rhoella.calendar_symbols("en", calendar: :hebrew).dig("months", "format", "wide", "1"))
        .to eq("Tishri")
      expect(Rhoella.calendar_symbols("en", calendar: "islamic").dig("months", "format", "wide", "1"))
        .to eq("Muharram")
      expect(Rhoella.calendar_symbols("en", calendar: :japanese).dig("eras", "abbreviated", "236"))
        .to eq("Reiwa")
      expect(Rhoella.calendar_symbols("zh", calendar: :chinese).dig("months", "format", "wide", "1"))
        .to eq("正月")
      expect(Rhoella.calendar_symbols("en", calendar: :"ethiopic-amete-alem").dig("eras", "wide", "0"))
        .to eq("AA")
      expect(Rhoella.calendar_symbols("ja", calendar: :roc).dig("months", "format", "wide", "1"))
        .to eq("1月")
      # The subtag ladder resolves inherited locales for every calendar.
      expect(Rhoella.calendar_symbols("en-US", calendar: :buddhist).dig("months", "format", "wide", "1"))
        .to eq("January")
      # The default calendar is gregorian: the legacy call is unchanged.
      expect(Rhoella.calendar_symbols("en")).to eq(Rhoella.calendar_symbols("en", calendar: :gregorian))
    end

    it "stays loud for an unknown calendar and quiet for an unknown locale" do
      expect { Rhoella.calendar_symbols("en", calendar: :mayan) }
        .to raise_error(Rhoella::CldrError, /unknown calendar "mayan" \(gregorian, buddhist, /)
      expect(Rhoella.calendar_symbols("xx", calendar: :buddhist)).to be_nil
      expect(Rhoella.calendar_symbols("en", calendar: :chinese)).to be_frozen
    end
  end

  describe "display-name kinds (rhoella#171)" do
    it "reads the setting vocabulary: keys and compound type names" do
      expect(Rhoella.display_name("calendar", locale: "en-US", kind: :key)).to eq("Calendar")
      expect(Rhoella.display_name("cf", locale: "en-US", kind: :key)).to eq("Currency Format")
      expect(Rhoella.display_name("calendar@buddhist", locale: "en-US", kind: :type))
        .to eq("Buddhist Calendar")
      expect(Rhoella.display_name("numbers@arab", locale: "en-US", kind: :type))
        .to eq("Arabic-Indic Digits")
    end

    it "reads the code patterns — the {0} stays the host's" do
      expect(Rhoella.code_pattern(:language, "en-US")).to eq("Language: {0}")
      expect(Rhoella.code_pattern("script", "en-US")).to eq("Script: {0}")
      expect(Rhoella.code_pattern("territory", "en-US")).to eq("Region: {0}")
    end

    it "treats unknown codes and a malformed compound as quiet lookups" do
      expect(Rhoella.display_name("nosuch", locale: "en-US", kind: :key)).to be_nil
      expect(Rhoella.display_name("calendar@nosuch", locale: "en-US", kind: :type)).to be_nil
      expect(Rhoella.display_name("no-at-sign", locale: "en-US", kind: :type)).to be_nil
      expect(Rhoella.code_pattern("language", "no")).to be_nil
    end

    it "stays loud for an unknown kind" do
      expect { Rhoella.display_name("x", locale: "en-US", kind: :font) }
        .to raise_error(Rhoella::CldrError, /unknown display-name kind/)
      expect { Rhoella.code_pattern(:font, "en-US") }
        .to raise_error(Rhoella::CldrError, /unknown code pattern kind/)
    end
  end

  describe "list styles (rhoella#167)" do
    it "joins across the width variants" do
      expect(Rhoella::Cldr.list(%w[A B C], locale: "en-US", style: "standard"))
        .to eq("A, B, and C")
      expect(Rhoella::Cldr.list(%w[A B C], locale: "en-US", style: "short"))
        .to eq("A, B, & C")
      expect(Rhoella::Cldr.list(%w[A B C], locale: "en-US", style: "narrow"))
        .to eq("A, B, C")
      expect(Rhoella::Cldr.list(%w[A B C], locale: "ja", style: "short"))
        .to eq("A、B、C")
      expect(Rhoella::Cldr.list(%w[A B], locale: "ja", conj: "or"))
        .to eq("AまたはB")
      expect(Rhoella::Cldr.list(%w[A B], locale: "de", conj: "unit", style: "short"))
        .to eq("A, B")
    end

    it "stays loud for an unknown style and conjunction" do
      expect { Rhoella::Cldr.list(%w[A], style: "compact") }
        .to raise_error(Rhoella::CldrError,
                        /unknown list style "compact" \(standard, short, narrow\)/)
      expect { Rhoella::Cldr.list(%w[A], conj: "nor") }
        .to raise_error(Rhoella::CldrError, /unknown list conjunction "nor"/)
    end

    it "falls back gracefully: base type, then the bare join" do
      # The ladder miss joins with ", " at every style.
      expect(Rhoella::Cldr.list(%w[A B], locale: "no", style: "short")).to eq("A, B")
      expect(Rhoella::Cldr.list(%w[A B], locale: "no", style: "narrow")).to eq("A, B")
    end
  end

  describe "date intervals (rhoella#166)" do
    it "returns the skeleton greatest-difference maps" do
      patterns = Rhoella.date_interval_patterns("en-US", "yMMMd")
      expect(patterns["d"]).to eq("MMM d\u{2009}–\u{2009}d, y")
      expect(patterns["M"]).to eq("MMM d\u{2009}–\u{2009}MMM d, y")
      expect(Rhoella.date_interval_patterns("ja", "yMMMd")["d"]).to eq("y年M月d日～d日")
      expect(Rhoella.date_interval_patterns("en-US", "yMMMd")).to be_frozen
    end

    it "composes the pattern for a greatest difference, fallback on a miss" do
      expect(Rhoella.date_interval_pattern("en-US", "yMMMd", "d"))
        .to eq("MMM d\u{2009}–\u{2009}d, y")
      expect(Rhoella.date_interval_pattern("en-US", "yMMMd", "q"))
        .to eq("{0}\u{2009}–\u{2009}{1}")
      expect(Rhoella.date_interval_pattern("ja", "yMMMd", "q")).to eq("{0}～{1}")
    end

    it "carries the intervalFormatFallback templates" do
      expect(Rhoella.interval_format_fallback("en-US")).to eq("{0}\u{2009}–\u{2009}{1}")
      expect(Rhoella.interval_format_fallback("ja")).to eq("{0}～{1}")
    end

    it "resolves through the subtag ladder" do
      expect(Rhoella.date_interval_pattern("en-AU", "yMMMd", "d"))
        .to eq(Rhoella.date_interval_pattern("en-AU", "yMMMd", "d"))
      expect(Rhoella.date_interval_patterns("en-AU", "yMMMd"))
        .to eq(Rhoella.date_interval_patterns("en-AU", "yMMMd"))
    end

    it "returns nil for locales and skeletons the package does not carry" do
      expect(Rhoella.date_interval_patterns("no", "yM")).to be_nil
      expect(Rhoella.date_interval_patterns("en-US", "nosuch")).to be_nil
      expect(Rhoella.date_interval_pattern("en-US", "nosuch", "d")).to be_nil
      expect(Rhoella.interval_format_fallback("no")).to be_nil
    end
  end

  describe "delimiters (rhoella#93)" do
    it "returns the four quotation marks per locale" do
      expect(Rhoella.delimiters("en")).to eq(
        "quotation_start" => "\u201C", "quotation_end" => "\u201D",
        "alternate_quotation_start" => "\u2018", "alternate_quotation_end" => "\u2019"
      )
      expect(Rhoella.delimiters("de")["quotation_start"]).to eq("\u201E")
      expect(Rhoella.delimiters("ja")["quotation_start"]).to eq("\u300C")
      expect(Rhoella.delimiters("ja")["alternate_quotation_end"]).to eq("\u300F")
      expect(Rhoella.delimiters("zh-Hant")["quotation_start"]).to eq("\u300C")
    end

    it "resolves through the subtag ladder" do
      expect(Rhoella.delimiters("en-AU")).to eq(Rhoella.delimiters("en"))
      expect(Rhoella.delimiters("zh-Hant-TW")).to eq(Rhoella.delimiters("zh-Hant"))
    end

    it "returns nil for locales the package does not carry" do
      expect(Rhoella.delimiters("no")).to be_nil
    end

    it "returns frozen data (the package is sealed)" do
      expect(Rhoella.delimiters("en")).to be_frozen
    end
  end

  describe "LIST" do
    it "joins with the baked listPatterns" do
      expect(Rhoella.list(["a", "b", "c"])).to eq("a, b, and c")
      expect(Rhoella.list(["a", "b", "c"], conj: "or")).to eq("a, b, or c")
      expect(Rhoella.list(["a", "b"], conj: "unit")).to eq("a, b")
      expect(Rhoella.list(["a", "b", "c"], locale: "ja")).to eq("a、b、c")
      expect(Rhoella.list(["a", "b", "c"], locale: "zh")).to eq("a、b和c")
      expect(Rhoella.list(["a", "b", "c", "d"], locale: "ru")).to eq("a, b, c и d")
    end

    it "falls back to the bare join for locales the package lacks" do
      expect(Rhoella.list(["a", "b"], locale: "xx")).to eq("a, b")
    end

    it "raises on unknown conjunctions and styles" do
      expect { Rhoella.list(["a"], conj: "nor") }.to raise_error(Rhoella::CldrError, /conjunction/)
      expect { Rhoella.list(["a"], style: "compact") }
        .to raise_error(Rhoella::CldrError, /unknown list style "compact" \(standard, short, narrow\)/)
      # rhoella#167: the width variants are valid styles now.
      expect(Rhoella.list(["a", "b"], style: "narrow")).to eq("a, b")
      expect(Rhoella.list(["a", "b"], style: "short")).to eq("a & b")
    end
  end

  describe "number_symbols (rhoella#25)" do
    it "serves the sealed symbol record per locale" do
      record = Rhoella.number_symbols("en")
      expect(record.dig("symbols", "decimal")).to eq(".")
      expect(record.dig("symbols", "group")).to eq(",")
      expect(record.dig("symbols", "plusSign")).to eq("+")
      expect(record.dig("symbols", "minusSign")).to eq("-")
      expect(record.dig("symbols", "percentSign")).to eq("%")
      expect(record["minimum_grouping_digits"]).to eq("1")
      expect(record["decimal_pattern"]).to eq("#,##0.###")
    end

    it "serves the plurimath migration set (rhoella-cldr#1)" do
      expect(Rhoella.number_symbols("de").dig("symbols", "decimal")).to eq(",")
      expect(Rhoella.number_symbols("de").dig("symbols", "group")).to eq(".")
      expect(Rhoella.number_symbols("de-CH").dig("symbols", "group")).to eq("'")
      # CLDR 49 bakes the ASCII apostrophe for it-CH/de-CH (plurimath's
      # hand table carries ’ — the migration's normative-source delta).
      expect(Rhoella.number_symbols("it-CH").dig("symbols", "group")).to eq("'")
      expect(Rhoella.number_symbols("pt-PT").dig("symbols", "group")).to eq(" ")
      expect(Rhoella.number_symbols("sr-Cyrl-ME").dig("symbols", "decimal")).to eq(",")
      expect(Rhoella.number_symbols("en-IN").dig("symbols", "group")).to eq(",")
    end

    it "resolves through the subtag ladder" do
      expect(Rhoella.number_symbols("en-US")["symbols"])
        .to eq(Rhoella.number_symbols("en")["symbols"])
    end

    it "returns nil for locales the package does not carry" do
      expect(Rhoella.number_symbols("xx")).to be_nil
    end
  end

  describe "number_format (rhoella#35)" do
    it "serves the config with the grouping read off the pattern" do
      expect(Rhoella.number_format("en")).to eq(
        "cldr_release" => "49.1.0",
        "locale" => "en",
        "default_numbering_system" => "latn",
        "symbols" => {
          "decimal" => ".", "group" => ",", "plusSign" => "+",
          "minusSign" => "-", "percentSign" => "%",
        },
        "minimum_grouping_digits" => 1,
        "patterns" => { "decimal" => "#,##0.###", "percent" => "#,##0%", "currency" => "¤#,##0.00" },
        "grouping" => { "primary" => 3, "secondary" => nil },
      )
    end

    it "reads the secondary size off the Indian grouping pattern" do
      expect(Rhoella.number_format("hi")["grouping"]).to eq("primary" => 3, "secondary" => 2)
      expect(Rhoella.number_format("en-IN")["grouping"]).to eq("primary" => 3, "secondary" => 2)
    end

    it "normalizes minimumGroupingDigits to an Integer" do
      expect(Rhoella.number_format("es")["minimum_grouping_digits"]).to eq(2)
      expect(Rhoella.number_format("es")["grouping"]).to eq("primary" => 3, "secondary" => nil)
    end

    it "keeps every record key but the pattern, which moves under patterns" do
      expect(Rhoella.number_format("de").keys.sort)
        .to eq((Rhoella.number_symbols("de").keys - %w[decimal_pattern percent_pattern currency_pattern] +
                ["grouping", "patterns"]).sort)
      expect(Rhoella.number_format("en-US")["grouping"]).to eq(Rhoella.number_format("en")["grouping"])
    end

    it "returns nil for locales the package does not carry" do
      expect(Rhoella.number_format("xx")).to be_nil
    end
  end

  describe "the registered functions" do
    it "ships NUMBER, DATETIME, SPELLOUT, ORDINAL and LIST in the default registry" do
      expect(Rhoella::Functions::DEFAULT.keys).to contain_exactly(
        "NUMBER", "DATETIME", "SPELLOUT", "ORDINAL", "LIST"
      )
    end

    it "formats them through catalog messages" do
      bundle = Rhoella::Bundle.new.add_resource(<<~FTL)
        clause = Clause { SPELLOUT($n) }
        annex = Annex { ORDINAL($n) }
        refs = See { LIST($items) }
      FTL
      expect(bundle.format("clause", "n" => 2)).to eq("Clause two")
      expect(bundle.format("annex", "n" => 1)).to eq("Annex first")
      expect(bundle.format("refs", "items" => ["A", "B", "C"])).to eq("See A, B, and C")
    end

    # The registered functions carry the reference-locale default, not
    # the bundle locale — the callable receives only rendered arguments
    # and named options (the registry contract). Locale-specific
    # catalogs pass locale: explicitly (below) or through term
    # attributes; bundle-locale injection is a ports-pass seam.
    it "renders locale-specific catalogs through explicit options" do
      bundle = Rhoella::Bundle.new.add_resource(<<~FTL)
        clause = Clause { SPELLOUT($n, locale: "ja") }
        refs = See { LIST($items, locale: "ja") }
      FTL
      expect(bundle.format("clause", "n" => 2)).to eq("Clause 二")
      expect(bundle.format("refs", "items" => ["A", "B", "C"])).to eq("See A、B、C")
    end

    it "renders the argument-error fallback for non-numeric input" do
      bundle = Rhoella::Bundle.new.add_resource("bad = { SPELLOUT($n) }")
      expect(bundle.format("bad", "n" => "soon")).to eq("SPELLOUT()")
    end

    it "joins array variables the fluent way (', '-joined)" do
      expect(Rhoella.format("{ $items }", { "items" => %w[a b] }, {}, use_isolating: false))
        .to eq("a, b")
    end

    it "keeps locale-specific surfaces addressable through options" do
      bundle = Rhoella::Bundle.new.add_resource("word = { SPELLOUT($n, locale: \"ja\") }")
      expect(bundle.format("word", "n" => 12)).to eq("十二")
    end
  end

  describe "package-fed plural rules" do
    # The 0.1.4 byte-identity law: the packaged en rules must evaluate
    # exactly like the previously vendored strings.
    VENDORED_0_1_4_EN = { "one" => "i = 1 and v = 0" }.freeze

    it "carries the vendored en rule verbatim in the package" do
      expect(Rhoella::Cldr.plural_rules("en")).to include(VENDORED_0_1_4_EN)
    end

    it "evaluates identically to the 0.1.4 vendored rules across the corpus" do
      corpus = ((0..150).to_a + [1.0, 1.5, 2.0, 21, 101, 111, 1001, 1_000_000]).map(&:to_s)
      corpus.each do |n|
        operands = Rhoella::PluralRules.operands_for(n)
        vendored = VENDORED_0_1_4_EN.find { |cat, rule| Rhoella::PluralRules.rule_match?(rule, operands) }
        expect(Rhoella.plural_category(n, "en")).to eq(vendored ? vendored[0] : "other")
      end
    end

    it "serves the ordinal table too" do
      expect(Rhoella.plural_category(3, "en", :ordinal)).to eq("few")
      expect(Rhoella.plural_category(11, "en", :ordinal)).to eq("other")
      expect(Rhoella.plural_category(1, "ja", :ordinal)).to eq("other")
    end

    it "falls back to other for locales outside the package" do
      expect(Rhoella.plural_category(1, "xx")).to eq("other")
    end

    it "honors the RULES override table" do
      stub_const("Rhoella::PluralRules::RULES", { "en" => { "one" => "i = 0" } })
      expect(Rhoella.plural_category(0, "en")).to eq("one")
      expect(Rhoella.plural_category(1, "en")).to eq("other")
    end

    # rhoella/rhoella#462 — the three #455 findings.
    it "uses the absolute value for n (TR35)" do
      expect(Rhoella::PluralRules.operands_for("-1")["n"]).to eq(1)
      expect(Rhoella::PluralRules.operands_for("-1.5")["n"]).to eq(Rational(3, 2))
      expect(Rhoella.plural_category(-1, "en", :ordinal)).to eq("one")
      expect(Rhoella.plural_category(-2, "en", :ordinal)).to eq("two")
      expect(Rhoella.plural_category(-3, "en", :ordinal)).to eq("few")
      expect(Rhoella.plural_category("-21", "en", :ordinal)).to eq("one")
      expect(Rhoella.plural_category(-1, "en")).to eq("one")
      expect(Rhoella.plural_category("-0.5", "en")).to eq("other")
    end

    it "matches a..b ranges against integer-valued operands only" do
      # be few: n % 10 = 2..4 — 3.5 is outside the integer range.
      expect(Rhoella.plural_category("3", "be")).to eq("few")
      expect(Rhoella.plural_category("3.5", "be")).to eq("other")
      # lt many: f != 0 for 3.5; few does not match the range.
      expect(Rhoella.plural_category("3.5", "lt")).to eq("many")
      # ak one: n = 0..1 — 0.5 is not an integer.
      expect(Rhoella.plural_category("1", "ak")).to eq("one")
      expect(Rhoella.plural_category("0.5", "ak")).to eq("other")
      # shi: i = 0,1 still matches 0.5 (an integer operand); n = 2..10 does not match 2.5.
      expect(Rhoella.plural_category("0.5", "shi")).to eq("one")
      expect(Rhoella.plural_category("2.5", "shi")).to eq("other")
    end

    it "resolves the full locale through the CLDR subtag ladder" do
      expect(Rhoella::Cldr.plural_rules("pt-PT")["one"]).to eq("i = 1 and v = 0")
      expect(Rhoella.plural_category("0", "pt-PT")).to eq("other")
      expect(Rhoella.plural_category("1", "pt-PT")).to eq("one")
      expect(Rhoella.plural_category("1.5", "pt-PT")).to eq("other")
      expect(Rhoella.plural_category("0", "pt")).to eq("one")
      expect(Rhoella.plural_category("0.5", "pt")).to eq("one")
      # a region without its own table falls back to the language.
      expect(Rhoella.plural_category("1", "en-US")).to eq("one")
      expect(Rhoella.plural_category("1", "en-US", :ordinal)).to eq("one")
    end

    it "tries the RULES override under the full locale before the language" do
      stub_const("Rhoella::PluralRules::RULES", { "pt-PT" => { "one" => "n = 5" } })
      expect(Rhoella.plural_category(5, "pt-PT")).to eq("one")
      expect(Rhoella.plural_category(5, "pt")).to eq("other")
    end
  end
end
