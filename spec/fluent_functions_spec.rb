# frozen_string_literal: true

require "json"
require "spec_helper"

# The Fluent function contracts of rhoella/rhoella#441: the extended
# NUMBER options (style, notation, significant digits, numbering
# system, signDisplay) and the DATETIME builtin, plus the oracle
# replay of testsuite/semantics/expected/fluent-functions.json — the
# matrix every leg port replays.
RSpec.describe "the Fluent NUMBER and DATETIME builtins" do
  def format(pattern, vars = {})
    Rhoella::Bundle.new.add_resource("m = #{pattern}").format("m", vars)
  end

  describe "NUMBER: the extended options" do
    it "formats percent, currency and unit styles" do
      expect(format('{ NUMBER($n, style: "percent") }', "n" => "0.5")).to eq("50%")
      expect(format('{ NUMBER($n, style: "percent") }', "n" => "0.1234")).to eq("12%")
      expect(format('{ NUMBER($n, style: "currency", currency: "USD") }', "n" => "1234.5"))
        .to eq("$1,234.50")
      expect(format('{ NUMBER($n, style: "currency", currency: "USD") }', "n" => "-1234.5"))
        .to eq("-$1,234.50")
      expect(format('{ NUMBER($n, style: "currency", currency: "JPY") }', "n" => "1234.5"))
        .to eq("¥1,235")
      expect(format('{ NUMBER($n, style: "currency", currency: "EUR", locale: "de") }',
                    "n" => "1234.5")).to eq("1.234,50\u00a0€")
      expect(format('{ NUMBER($n, style: "currency", currency: "USD", currencyDisplay: "name") }',
                    "n" => "1234.5")).to eq("1,234.50 US dollars")
      expect(format('{ NUMBER($n, style: "currency", currency: "USD", currencyDisplay: "name") }',
                    "n" => "1.00")).to eq("1.00 US dollars")
      expect(format('{ NUMBER($n, style: "unit", unit: "kilometer", unitDisplay: "long") }',
                    "n" => 2)).to eq("2 kilometers")
      expect(format('{ NUMBER($n, style: "unit", unit: "kilometer-per-hour") }', "n" => "12.5"))
        .to eq("12.5 km/h")
      expect(format('{ NUMBER($n, style: "unit", unit: "megabyte", unitDisplay: "narrow") }',
                    "n" => 3)).to eq("3MB")
    end

    it "uses the currency's minor-unit digits and the locale's negative subpattern" do
      expect(format('{ NUMBER($n, style: "currency", currency: "USD") }', "n" => "1.005"))
        .to eq("$1.01")
      expect(format('{ NUMBER($n, style: "currency", currency: "KWD") }', "n" => "1234.5"))
        .to eq("KWD1,234.500")
      # de-CH's currency pattern carries a negative subpattern ("¤-#,##0.00")
      expect(format('{ NUMBER($n, style: "currency", currency: "CHF", locale: "de-CH") }',
                    "n" => "-1234.5")).to eq("CHF-1'234.50")
    end

    it "formats scientific, engineering and compact notation" do
      expect(format('{ NUMBER($n, notation: "scientific") }', "n" => 1234)).to eq("1.234E3")
      expect(format('{ NUMBER($n, notation: "scientific") }', "n" => "0.00123")).to eq("1.23E-3")
      expect(format('{ NUMBER($n, notation: "scientific") }', "n" => 0)).to eq("0E0")
      expect(format('{ NUMBER($n, notation: "engineering") }', "n" => 12345)).to eq("12.345E3")
      expect(format('{ NUMBER($n, notation: "engineering") }', "n" => 1234567)).to eq("1.235E6")
      # hi's bracket-wrapped CLDR 49 pattern "[#E0]" normalises; lo's "#" takes the root "#E0"
      expect(format('{ NUMBER($n, notation: "scientific", locale: "hi") }', "n" => 1234))
        .to eq("1.234E3")
      expect(format('{ NUMBER($n, notation: "scientific", locale: "lo") }', "n" => 1234))
        .to eq("1,234E3")
    end

    it "formats compact notation with the locale's compact patterns" do
      expect(format('{ NUMBER($n, notation: "compact") }', "n" => 1234)).to eq("1.2K")
      expect(format('{ NUMBER($n, notation: "compact") }', "n" => 12345)).to eq("12K")
      expect(format('{ NUMBER($n, notation: "compact") }', "n" => 123456)).to eq("120K")
      expect(format('{ NUMBER($n, notation: "compact", compactDisplay: "long") }', "n" => 1234))
        .to eq("1.2 thousand")
      expect(format('{ NUMBER($n, notation: "compact", locale: "de") }', "n" => 1234))
        .to eq("1.200")
      expect(format('{ NUMBER($n, notation: "compact", locale: "de") }', "n" => 1000000))
        .to eq("1\u00a0Mio.")
      expect(format('{ NUMBER($n, notation: "compact", compactDisplay: "long", locale: "fr") }',
                    "n" => 1000)).to eq("mille")
      expect(format('{ NUMBER($n, notation: "compact", compactDisplay: "long", locale: "ru") }',
                    "n" => 1000)).to eq("1 тысяча")
      expect(format('{ NUMBER($n, notation: "compact", compactDisplay: "long", locale: "de") }',
                    "n" => 1000000)).to eq("1 Million")
      expect(format('{ NUMBER($n, notation: "compact", locale: "ja") }', "n" => 12345))
        .to eq("1.2万")
      expect(format('{ NUMBER($n, notation: "compact", style: "currency", currency: "USD") }',
                    "n" => 1234)).to eq("$1.2K")
      expect(format('{ NUMBER($n, notation: "compact", style: "unit", unit: "kilometer") }',
                    "n" => 1234)).to eq("1.2K km")
    end

    it "rounds significant digits (no trailing-zero overrun) and zero" do
      expect(format("{ NUMBER($n, maximumSignificantDigits: 3) }", "n" => "123456"))
        .to eq("123,000")
      expect(format("{ NUMBER($n, minimumSignificantDigits: 3) }", "n" => "1.5")).to eq("1.50")
      expect(format("{ NUMBER($n, minimumSignificantDigits: 3) }", "n" => 0)).to eq("0.00")
      expect(format("{ NUMBER($n, maximumSignificantDigits: 2) }", "n" => "0.0012345"))
        .to eq("0.0012")
      expect(format("{ NUMBER($n, maximumSignificantDigits: 3, maximumFractionDigits: 1) }",
                    "n" => "123.456")).to eq("123")
    end

    it "applies signDisplay" do
      expect(format('{ NUMBER($n, signDisplay: "always") }', "n" => 5)).to eq("+5")
      expect(format('{ NUMBER($n, signDisplay: "always") }', "n" => 0)).to eq("+0")
      expect(format('{ NUMBER($n, signDisplay: "always") }', "n" => -5)).to eq("-5")
      expect(format('{ NUMBER($n, signDisplay: "never") }', "n" => -5)).to eq("5")
      expect(format('{ NUMBER($n, signDisplay: "exceptZero") }', "n" => 0)).to eq("0")
      expect(format('{ NUMBER($n, signDisplay: "exceptZero") }', "n" => -0.0.to_s)).to eq("-0")
      expect(format('{ NUMBER($n, signDisplay: "exceptZero") }', "n" => 5)).to eq("+5")
    end

    it "maps digits and symbols per numberingSystem" do
      expect(format('{ NUMBER($n, locale: "ar", numberingSystem: "arab") }', "n" => "1234.5"))
        .to eq("١٬٢٣٤٫٥")
      expect(format('{ NUMBER($n, locale: "hi", numberingSystem: "deva") }', "n" => "1234567.5"))
        .to eq("१,२३४,५६७.५")
      expect(format('{ NUMBER($n, locale: "ar", numberingSystem: "latn") }', "n" => "1234.5"))
        .to eq("1,234.5")
      expect(format('{ NUMBER($n, numberingSystem: "roman") }', "n" => "5")).to eq("NUMBER()")
    end

    it "renders the NUMBER() fallback for invalid option values" do
      expect(format('{ NUMBER($n, style: "money") }', "n" => 5)).to eq("NUMBER()")
      expect(format('{ NUMBER($n, notation: "log") }', "n" => 5)).to eq("NUMBER()")
      expect(format('{ NUMBER($n, signDisplay: "bogus") }', "n" => 5)).to eq("NUMBER()")
      expect(format('{ NUMBER($n, maximumFractionDigits: "x") }', "n" => 5)).to eq("NUMBER()")
      expect(format('{ NUMBER($n, style: "currency") }', "n" => 5)).to eq("NUMBER()")
      expect(format('{ NUMBER($n, style: "unit") }', "n" => 5)).to eq("NUMBER()")
      expect { format('{ NUMBER($n, style: "unit", unit: "widget") }', "n" => 5) }
        .to raise_error(Rhoella::CldrError, /no unit "widget"/)
      expect(format('{ NUMBER($n, bogus: "x") }', "n" => 5)).to eq("5")
    end

    it "keeps the package untouched without locale and data-driven options" do
      data = Rhoella::Functions.number_data(nil, Rhoella::Functions.number_options({}))
      expect(data).to equal(Rhoella::NumberFormat::STATIC_EN_DATA)
    end
  end

  describe "DATETIME" do
    it "renders dateStyle and timeStyle from the locale patterns" do
      expect(format("{ DATETIME($d) }", "d" => "2026-12-30")).to eq("12/30/2026")
      expect(format('{ DATETIME($d, dateStyle: "medium") }', "d" => "2026-12-30"))
        .to eq("Dec 30, 2026")
      expect(format('{ DATETIME($d, dateStyle: "full", locale: "de") }', "d" => "2026-12-30"))
        .to eq("Mittwoch, 30. Dezember 2026")
      expect(format('{ DATETIME($d, timeStyle: "short") }', "d" => "2026-12-30T15:04:05"))
        .to eq("3:04\u202fPM")
      expect(format('{ DATETIME($d, timeStyle: "full", locale: "de") }', "d" => "2026-12-30T15:04:05"))
        .to eq("15:04:05 Koordinierte Weltzeit")
      expect(format('{ DATETIME($d, dateStyle: "long", timeStyle: "medium") }',
                    "d" => "2026-12-30T15:04:05")).to eq("December 30, 2026, 3:04:05\u202fPM")
      expect(format('{ DATETIME($d, dateStyle: "medium", timeStyle: "short", locale: "ja") }',
                    "d" => "2026-12-30T15:04:05")).to eq("2026/12/30 15:04")
    end

    it "reads ISO-8601 input, converting an offset to UTC" do
      expect(format('{ DATETIME($d, dateStyle: "short", timeStyle: "short") }',
                    "d" => "2026-12-30T23:30:00-05:00")).to eq("12/31/26, 4:30\u202fAM")
      expect(format('{ DATETIME($d, dateStyle: "medium") }', "d" => "2026-12-30T00:30:00+09:00"))
        .to eq("Dec 29, 2026")
      expect(format('{ DATETIME($d, timeStyle: "medium") }', "d" => "2026-12-30T15:04:05Z"))
        .to eq("3:04:05\u202fPM")
      expect(format('{ DATETIME($d, timeStyle: "short") }', "d" => "2026-12-30T15:04"))
        .to eq("3:04\u202fPM")
    end

    it "renders component options through the CLDR skeletons" do
      expect(format('{ DATETIME($d, weekday: "long", month: "short", day: "numeric") }',
                    "d" => "2026-01-05")).to eq("Monday, Jan 5")
      expect(format('{ DATETIME($d, year: "numeric", month: "long", day: "numeric", locale: "de") }',
                    "d" => "2026-01-05")).to eq("5. Januar 2026")
      expect(format('{ DATETIME($d, year: "numeric", month: "long", day: "numeric", locale: "ja") }',
                    "d" => "2026-01-05")).to eq("2026年1月5日")
      expect(format('{ DATETIME($d, year: "numeric", month: "2-digit", day: "2-digit") }',
                    "d" => "2026-01-05")).to eq("01/05/2026")
      expect(format('{ DATETIME($d, year: "2-digit", month: "numeric", day: "numeric") }',
                    "d" => "2026-01-05")).to eq("1/5/26")
      expect(format('{ DATETIME($d, era: "long", year: "numeric") }', "d" => "2026-01-05"))
        .to eq("2026 Anno Domini")
      expect(format('{ DATETIME($d, hour: "numeric", minute: "numeric") }', "d" => "2026-12-30T15:04:05"))
        .to eq("3:04\u202fPM")
      expect(format('{ DATETIME($d, hour: "numeric", minute: "numeric", locale: "de") }',
                    "d" => "2026-12-30T05:04:05")).to eq("05:04")
      expect(format('{ DATETIME($d, hour: "numeric", minute: "numeric", hour12: "false") }',
                    "d" => "2026-12-30T05:04:05")).to eq("05:04")
      expect(format('{ DATETIME($d, hour: "numeric", minute: "numeric", hourCycle: "h24") }',
                    "d" => "2026-12-30T00:04:05")).to eq("24:04")
      expect(format('{ DATETIME($d, hour: "numeric", minute: "numeric", second: "numeric", fractionalSecondDigits: 3) }',
                    "d" => "2026-12-30T15:04:05.123")).to eq("3:04:05.123\u202fPM")
      expect(format('{ DATETIME($d, hour: "numeric", dayPeriod: "long") }', "d" => "2026-12-30T15:04:05"))
        .to eq("3 in the afternoon")
      expect(format('{ DATETIME($d, month: "short", day: "numeric", hour: "numeric", minute: "numeric") }',
                    "d" => "2026-01-05T15:04:05")).to eq("Jan 5, 3:04\u202fPM")
    end

    it "renders the UTC zone names for timeZoneName" do
      expect(format('{ DATETIME($d, hour: "numeric", minute: "numeric", timeZoneName: "short") }',
                    "d" => "2026-12-30T15:04:05")).to eq("3:04\u202fPM UTC")
      expect(format('{ DATETIME($d, hour: "numeric", minute: "numeric", timeZoneName: "long", locale: "de") }',
                    "d" => "2026-12-30T15:04:05")).to eq("15:04 Koordinierte Weltzeit")
      expect(format('{ DATETIME($d, hour: "numeric", minute: "numeric", timeZoneName: "longOffset") }',
                    "d" => "2026-12-30T15:04:05")).to eq("3:04\u202fPM GMT+00:00")
      expect(format('{ DATETIME($d, hour: "numeric", minute: "numeric", timeZoneName: "shortGeneric") }',
                    "d" => "2026-12-30T15:04:05")).to eq("3:04\u202fPM GMT+0")
      expect(format('{ DATETIME($d, dateStyle: "medium", timeZone: "UTC") }', "d" => "2026-12-30"))
        .to eq("Dec 30, 2026")
    end

    it "renders the DATETIME() fallback for unsupported shapes" do
      expect(format("{ DATETIME($d) }", "d" => "soon")).to eq("DATETIME()")
      expect(format("{ DATETIME($d) }", "d" => "2026-02-30")).to eq("DATETIME()")
      expect(format("{ DATETIME($d) }", "d" => "2026-12-30 15:04")).to eq("DATETIME()")
      expect(format('{ DATETIME($d, dateStyle: "medium", year: "numeric") }', "d" => "2026-12-30"))
        .to eq("DATETIME()")
      expect(format('{ DATETIME($d, hour: "numeric", timeZone: "Europe/Berlin") }',
                    "d" => "2026-12-30T15:04:05")).to eq("DATETIME()")
      expect(format('{ DATETIME($d, second: "numeric", fractionalSecondDigits: 2) }',
                    "d" => "2026-12-30T15:04:05")).to eq("DATETIME()")
      expect(format('{ DATETIME($d, minute: "numeric") }', "d" => "2026-12-30T15:04:05"))
        .to eq("DATETIME()")
    end

    it "raises CldrError for a locale the package lacks" do
      expect { format('{ DATETIME($d, dateStyle: "medium", locale: "xx") }', "d" => "2026-12-30") }
        .to raise_error(Rhoella::CldrError, /no baked calendar symbols for locale "xx"/)
    end
  end

  describe "the testsuite oracle" do
    let(:oracle) do
      JSON.parse(File.read(File.expand_path("../testsuite/semantics/expected/fluent-functions.json", __dir__)))
    end

    it "replays every NUMBER and DATETIME case to the pinned value or error" do
      oracle.each do |family, cases|
        expect(cases).not_to be_empty, family
        cases.each do |id, entry|
          bundle = Rhoella::Bundle.new.add_resource("m = #{entry['pattern']}")
          begin
            value = bundle.format("m", entry["vars"])
          rescue Rhoella::Error => e
            expect(entry["error"]).to eq(e.class.name.split("::").last), "#{family}/#{id}"
            expect(entry["error_message"]).to eq(e.message), "#{family}/#{id}"
          else
            expect(entry["error"]).to be_nil, "#{family}/#{id}"
            expect(value).to eq(entry["expected"]), "#{family}/#{id}"
          end
        end
      end
    end
  end
end
