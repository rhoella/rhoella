# frozen_string_literal: true

require "json"
require "spec_helper"

# The ICU MessageFormat 1 → MessageFormat 2 / Fluent migration
# (rhoella/rhoella#465): the parser, both converters, the loss report,
# and the corpus replay of testsuite/fuzz/icu-mf1-corpus.json — the
# converted messages must format to the committed expectation (the
# FormatJS-verified ICU MF1 semantics, modulo the documented losses)
# through Rhoella.mf2_format and Rhoella::Bundle.
RSpec.describe "Rhoella::Migrate (ICU MF1 → MF2 / FTL)" do
  corpus = JSON.parse(File.read(File.expand_path("../testsuite/fuzz/icu-mf1-corpus.json", __dir__)))

  def mf2(source)
    Rhoella::Migrate.icu_mf1(source, format: :mf2)
  end

  def ftl(source, **opts)
    Rhoella::Migrate.icu_mf1(source, format: :ftl, **opts)
  end

  def format_mf2(result, params, locale: "en-US")
    mapped = params.each_with_object({}) { |(k, v), out| out[result.arguments[k] || k] = v }
    errors = []
    out = Rhoella.mf2_format(result.text, mapped, locale: locale, errors: errors, bidi_isolation: :none)
    [out, errors]
  end

  def format_ftl(result, params, locale: "en-US")
    mapped = params.each_with_object({}) { |(k, v), out| out[result.arguments[k] || k] = v.to_s }
    bundle = Rhoella::Bundle.new(locales: [locale])
    bundle.add_resource(result.text)
    [bundle.format(result.id, mapped), bundle.errors]
  end

  describe "the committed corpus" do
    it "covers the ICU MF1 feature matrix" do
      expect(corpus["cases"].length).to eq(59)
      names = corpus["cases"].map { |c| c["name"] }
      expect(names).to include(
        "plain/string", "number/default", "number/skeleton-currency", "date/full", "time/long",
        "plural/offset-one", "plural/nested-plural-inner-hash", "selectordinal/two",
        "select/basic", "select+plural/plural-with-nested-select", "spellout", "ordinal"
      )
    end

    corpus["cases"].each do |entry|
      it "replays #{entry['name']}" do
        locale = entry["locale"] || "en-US"
        params = entry["params"] || {}
        mf2_result = Rhoella::Migrate.icu_mf1(entry["icu"], format: :mf2)
        mf2_out, mf2_errors = format_mf2(mf2_result, params, locale: locale)
        expect(mf2_errors).to eq([])
        expect(mf2_out).to eq(entry.dig("expect", "mf2"))
        expect(mf2_result.losses.map(&:category)).to eq(entry.dig("losses", "mf2") || [])

        ftl_result = Rhoella::Migrate.icu_mf1(entry["icu"], format: :ftl, id: "m",
                                              locale: (locale == "en-US" ? nil : locale))
        ftl_out, ftl_errors = format_ftl(ftl_result, params, locale: locale)
        expect(ftl_errors).to eq([])
        expect(ftl_out).to eq(entry.dig("expect", "ftl"))
        expect(ftl_result.losses.map(&:category)).to eq(entry.dig("losses", "ftl") || [])
      end
    end
  end

  describe "API surface" do
    it "returns a Result with text, format, arguments and losses" do
      result = mf2("Hello, {name}! You have {count, plural, one {# item} other {# items}}.")
      expect(result.format).to eq(:mf2)
      expect(result.id).to be_nil
      expect(result.arguments).to eq("name" => "name", "count" => "count")
      expect(result.losses?).to be(false)
      expect(result.to_h).to include("format" => "mf2", "text" => result.text, "losses" => [])
    end

    it "validates the format and the FTL id" do
      expect { Rhoella::Migrate.icu_mf1("x", format: :xml) }.to raise_error(ArgumentError, /format/)
      expect { Rhoella::Migrate.icu_mf1("x", format: :ftl, id: "bad id") }.to raise_error(ArgumentError, /FTL message id/)
      expect { Rhoella::Migrate.icu_mf1("x", format: :ftl, id: "-term") }.to raise_error(ArgumentError, /FTL message id/)
      expect(ftl("Hello", id: "greeting").text).to eq("greeting = Hello\n")
    end

    it "maps numeric and non-identifier argument names to valid variables" do
      r = mf2("{0} {1} {first.name} {arg0}")
      expect(r.arguments).to eq("0" => "arg0", "1" => "arg1", "first.name" => "first_name", "arg0" => "arg0_2")
      expect(r.text).to eq("{$arg0} {$arg1} {$first_name} {$arg0_2}")
    end
  end

  describe "the ICU MF1 parser" do
    def parse(source)
      Rhoella::Migrate::Parser.new(source).parse
    end

    it "parses text, plain arguments and typed arguments" do
      nodes = parse("a {name} {n, number, percent} b")
      expect(nodes.map(&:class)).to eq([Rhoella::Migrate::Text, Rhoella::Migrate::Argument,
                                        Rhoella::Migrate::Text, Rhoella::Migrate::Argument,
                                        Rhoella::Migrate::Text])
      expect(nodes[1].name).to eq("name")
      expect(nodes[3].to_h).to include(name: "n", type: "number", style: "percent")
    end

    it "applies the ICU apostrophe rules" do
      expect(mf2("It''s {x}").text).to eq("It's {$x}")
      expect(mf2("'{x}' {x}").text).to eq("\\{x\\} {$x}")
      expect(mf2("don't {x}").text).to eq("don't {$x}")
      expect(mf2("a '{' b").text).to eq("a \\{ b")
      result = mf2("unterminated '{ {x}")
      expect(result.text).to eq("unterminated \\{ \\{x\\}")
      expect(result.losses.map(&:category)).to eq(["unterminated-quote"])
    end

    it "keeps a stray } as literal text with a note" do
      result = mf2("a } b")
      expect(result.text).to eq("a \\} b")
      expect(result.losses.map(&:category)).to eq(["stray-brace"])
    end

    it "reports malformed messages as SyntaxError" do
      expect { parse("hello {name") }.to raise_error(Rhoella::Migrate::SyntaxError, /unterminated argument/)
      expect { parse("hello {}") }.to raise_error(Rhoella::Migrate::SyntaxError, /empty argument name/)
      expect { parse("{n, }") }.to raise_error(Rhoella::Migrate::SyntaxError, /empty argument type/)
      expect { parse("{n, plural, one {x}") }.to raise_error(Rhoella::Migrate::SyntaxError, /unterminated plural/)
      expect { parse("{n, plural, one x}") }.to raise_error(Rhoella::Migrate::SyntaxError, /expected '\{' after the selector/)
      expect { parse("{n, plural, }") }.to raise_error(Rhoella::Migrate::SyntaxError, /has no arms/)
      expect { parse("{n, plural, one {x") }.to raise_error(Rhoella::Migrate::SyntaxError, /unterminated message arm/)
      expect { parse("{n, number, {x}}") }.to raise_error(Rhoella::Migrate::SyntaxError, /unexpected '\{' in the style/)
      expect { parse("{n, number") }.to raise_error(Rhoella::Migrate::SyntaxError, /unterminated argument/)
    end
  end

  describe "MessageFormat 2 conversion" do
    it "converts a plain message to an MF2 simple pattern and escapes pattern syntax" do
      expect(mf2("Hello, {name}!").text).to eq("Hello, {$name}!")
      expect(mf2("a '{' b '}' c").text).to eq("a \\{ b \\} c")
      expect(mf2("back\\slash").text).to eq("back\\\\slash")
    end

    it "quotes a pattern that would otherwise read as a complex message" do
      expect(mf2(".input {x}").text).to eq("{{.input {$x}}}")
      expect(mf2("ok .input").text).to eq("ok .input")
      out, errors = format_mf2(mf2(".input {x}"), { "x" => "v" })
      expect(out).to eq(".input v")
      expect(errors).to eq([])
    end

    it "converts number styles and skeletons" do
      expect(mf2("{n, number}").text).to eq("{$n :number}")
      expect(mf2("{n, number, integer}").text).to eq("{$n :integer}")
      expect(mf2("{n, number, percent}").text).to eq("{$n :percent}")
      expect(mf2("{n, number, ::currency/USD}").text).to eq("{$n :currency currency=USD}")
      expect(mf2("{n, number, ::.00}").text)
        .to eq("{$n :number minimumFractionDigits=2 maximumFractionDigits=2}")
      expect(mf2("{n, number, ::.## sign-always group-off}").text)
        .to eq("{$n :number maximumFractionDigits=2 signDisplay=always useGrouping=false}")
    end

    it "converts date and time styles with the documented limits" do
      expect(mf2("{d, date, medium}").text).to eq("{$d :date length=medium}")
      expect(mf2("{d, date, long}").text).to eq("{$d :date length=long}")
      expect(mf2("{d, date, full}").text)
        .to eq("{$d :date fields=year-month-day-weekday length=long}")
      expect(mf2("{d, date, full}").losses.map(&:category)).to eq(["date-full-weekday"])
      expect(mf2("{d, date, short}").losses.map(&:category)).to eq(["date-short-year"])
      expect(mf2("{t, time, short}").text).to eq("{$t :time precision=minute}")
      expect(mf2("{t, time, medium}").text).to eq("{$t :time precision=second}")
      expect(mf2("{t, time, long}").losses.map(&:category)).to eq(["time-zone-name"])
      expect(mf2("{d, date, ::yMMMEd}").text)
        .to eq("{$d :date fields=year-month-day-weekday length=medium}")
      expect(mf2("{t, time, ::Hm}").text).to eq("{$t :time precision=minute hour12=false}")
    end

    it "converts plural to .input/.match and # to the selector variable" do
      result = mf2("{count, plural, one {# item} other {# items}}")
      expect(result.text).to eq(
        ".input {$count :number}\n.match $count\none {{{$count} item}}\n* {{{$count} items}}"
      )
    end

    it "converts offset plurals with the original-value exact selector and the offset local" do
      result = mf2("{count, plural, offset:1 =0 {No one} one {# item} other {# items}}")
      expect(result.text).to eq(
        ".input {$count :number}\n" \
        ".local $count_off = {$count :offset subtract=1}\n" \
        ".match $count $count_off\n" \
        "0 * {{No one}}\n" \
        "* one {{{$count_off} item}}\n" \
        "* * {{{$count_off} items}}"
      )
      expect(format_mf2(result, { "count" => 1 })[0]).to eq("0 items")
      expect(format_mf2(result, { "count" => 2 })[0]).to eq("1 item")
      expect(format_mf2(result, { "count" => 0 })[0]).to eq("No one")
    end

    it "converts selectordinal with ordinal selection" do
      result = mf2("{n, selectordinal, one {#st} two {#nd} few {#rd} other {#th}}")
      expect(result.text).to start_with(".input {$n :number select=ordinal}\n.match $n\n")
      expect(format_mf2(result, { "n" => 3 })[0]).to eq("3rd")
      expect(format_mf2(result, { "n" => 11 })[0]).to eq("11th")
    end

    it "converts select with a string selector and quoted keys" do
      expect(mf2("{g, select, male {He} other {They}}").text)
        .to eq(".input {$g :string}\n.match $g\nmale {{He}}\n* {{They}}")
      result = mf2("{g, select, a-b {ab} other {o}}")
      expect(format_mf2(result, { "g" => "a-b" })[0]).to eq("ab")
      # a space ends the selector in ICU MF1 — the arm body cannot follow
      expect { mf2("{g, select, a b {spaced} other {o}}") }
        .to raise_error(Rhoella::Migrate::SyntaxError, /expected '\{' after the selector/)
    end

    it "expands nested selects to multi-selector variants" do
      src = "{g, select, male {{n, plural, one {He has # item} other {He has # items}}} " \
            "other {{n, plural, one {They have # item} other {They have # items}}}}"
      result = mf2(src)
      expect(result.text.lines.first).to include(".input {$g :string}")
      expect(result.text).to include(".match $g $n")
      expect(format_mf2(result, { "g" => "male", "n" => 1 })[0]).to eq("He has 1 item")
      expect(format_mf2(result, { "g" => "other", "n" => 3 })[0]).to eq("They have 3 items")
    end

    it "synthesises an empty catch-all arm when other is missing" do
      result = mf2("{g, select, male {He}}")
      expect(result.losses.map(&:category)).to eq(["missing-other-arm"])
      expect(format_mf2(result, { "g" => "x" })[0]).to eq("")
      expect(format_mf2(result, { "g" => "male" })[0]).to eq("He")
    end

    it "drops unknown plural categories, bad exact keys and duplicate arms with losses" do
      result = mf2("{n, plural, one {a} bogus {b} =x {c} one {d} other {e}}")
      expect(result.losses.map(&:category)).to eq(
        ["unknown-plural-category", "bad-exact-key", "duplicate-arm-key"]
      )
      expect(result.text).to eq(".input {$n :number}\n.match $n\none {{a}}\n* {{e}}")
    end

    it "refuses a select expansion beyond the variant limit" do
      src = "{a, select, 1 {x} 2 {x} 3 {x} 4 {x} other {y}} " \
            "{b, select, 1 {x} 2 {x} 3 {x} 4 {x} other {y}} " \
            "{c, select, 1 {x} 2 {x} 3 {x} 4 {x} other {y}} " \
            "{d, select, 1 {x} 2 {x} 3 {x} 4 {x} other {y}}"
      expect { mf2(src) }.to raise_error(Rhoella::Migrate::ConversionError, /variants \(limit 256\)/)
    end

    it "reports unsupported ICU types and number/currency losses" do
      expect(mf2("{n, duration}").losses.map(&:category)).to eq(["unsupported-type"])
      expect(mf2("{n, number, currency}").losses.map(&:category)).to eq(["currency-without-code"])
      expect(mf2("{n, number, ::compact-short}").losses.map(&:category)).to eq(["notation-unsupported"])
      expect(mf2("{n, number, #,##0.00}").losses.map(&:category)).to eq(["custom-number-pattern"])
      expect(mf2("{n, number, ::compact-short}").text).to eq("{$n :number}")
    end
  end

  describe "Fluent (FTL) conversion" do
    it "converts a plain message to an FTL message" do
      expect(ftl("Hello, {name}!", id: "greeting").text).to eq("greeting = Hello, {$name}!\n")
    end

    it "escapes braces and newlines so the value stays exact" do
      result = ftl("a '{' b '}' c\nd {x}", id: "m")
      expect(result.text).to eq("m = a {\"{\"} b {\"}\"} c{\"\\u000A\"}d {$x}\n")
    end

    it "protects leading whitespace with a literal placeable" do
      result = ftl("  {name}", id: "m")
      expect(result.text).to eq("m = {\" \"}{\" \"}{$name}\n")
      expect(format_ftl(result, { "name" => "Ann" })[0]).to eq("  Ann")
    end

    it "converts plural to an FTL select with NUMBER for #" do
      result = ftl("{count, plural, one {# item} other {# items}}", id: "m")
      expect(result.text).to eq(
        "m = { $count ->\n    [one] { NUMBER($count) } item\n   *[other] { NUMBER($count) } items\n}\n"
      )
      expect(format_ftl(result, { "count" => 2 })[0]).to eq("2 items")
    end

    it "nests selects and keeps the surrounding text" do
      src = "{n, plural, one {{g, select, male {He} other {They}} has one item} " \
            "other {{g, select, male {He} other {They}} has # items}}"
      result = ftl(src, id: "m")
      expect(result.losses).to eq([])
      expect(format_ftl(result, { "n" => 1, "g" => "male" })[0]).to eq("He has one item")
      expect(format_ftl(result, { "n" => 4, "g" => "other" })[0]).to eq("They has 4 items")
      expect(result.text).to include("} has one item")
    end

    it "adds the FTL locale option only when a locale is given" do
      expect(ftl("{n, number}", id: "m").text).to eq("m = { NUMBER($n) }\n")
      expect(ftl("{n, number}", id: "m", locale: "de").text)
        .to eq("m = { NUMBER($n, locale: \"de\") }\n")
      expect(ftl("{d, date, full}", id: "m", locale: "de").text)
        .to eq("m = { DATETIME($d, dateStyle: \"full\", locale: \"de\") }\n")
    end

    it "reports the Fluent losses: offset, ordinal selection, quoted keys" do
      offset = ftl("{count, plural, offset:1 =0 {No one} one {# item} other {# items}}", id: "m")
      expect(offset.losses.map(&:category)).to eq(["plural-offset"])
      expect(format_ftl(offset, { "count" => 2 })[0]).to eq("2 items")

      ord = ftl("{n, selectordinal, one {#st} two {#nd} other {#th}}", id: "m")
      expect(ord.losses.map(&:category)).to eq(["selectordinal-ftl"])

      keyed = ftl("{g, select, male {He} other {They}}", id: "m")
      expect(keyed.losses).to eq([])
    end

    it "keeps multiline arm content working through the Fluent parser" do
      result = ftl("{g, select, male {{n, plural, one {# file} other {# files}}} other {none}}", id: "m")
      expect(result.losses).to eq([])
      expect(format_ftl(result, { "g" => "male", "n" => 1 })[0]).to eq("1 file")
      expect(format_ftl(result, { "g" => "male", "n" => 2 })[0]).to eq("2 files")
      expect(format_ftl(result, { "g" => "x" })[0]).to eq("none")
    end
  end
end
