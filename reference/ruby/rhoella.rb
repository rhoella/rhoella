# frozen_string_literal: true

module Rhoella
  class Error < StandardError; end
  class ParseError < Error; end
  class ResolutionError < Error; end
  # Raised by a registered function when its arguments are invalid
  # (wrong arity, non-numeric input). The formatter renders the
  # function-name fallback `FN()` (no braces — upstream's argument-error
  # shape, distinct from the `{FN()}` unknown-function fallback); any
  # other exception propagates, because it is a bug in the callable.
  class FunctionError < Error; end
  # Raised by the sealed CLDR package when it cannot serve a request
  # (a locale or ruleset the package does not carry, a checksum
  # mismatch against the manifest seal) — loud, never silently wrong.
  class CldrError < Error; end

  # A function callable frozen/shareable for Ractors. Ruby 4.0+ can
  # share a Method object; earlier Rubies reject it with Ractor::Error,
  # and the CRuby 4.0 parallel-Ractor abort that motivated Method
  # wrappers (rhoella/rhoella#306) is a 4.0 defect, so they keep a
  # shareable lambda.
  def self.shareable_callable(name, owner = self)
    Ractor.make_shareable(owner.method(name))
  rescue Ractor::Error
    key = name.to_sym
    mod = owner
    Ractor.make_shareable(
      lambda { |*args, **opts| mod.public_send(key, *args, **opts) },
    )
  end

  # The default function registry a Bundle starts with: the ISO-style
  # set the fleet needs first. Registration is explicit — a Bundle's
  # registry is the ONLY source of function behavior (the resolver has
  # no hard-coded builtins), and an unregistered name keeps the
  # `{FN()}` fallback. Hosts add their own with Bundle#register.
  module Functions
    # NUMBER: fluent NUMBER semantics over decimal-string math (the
    # value is an exact Rational — no Float artifacts) with the Intl
    # option subset Fluent carries (rhoella/rhoella#441):
    #
    #   locale, minimumIntegerDigits, minimumFractionDigits,
    #   maximumFractionDigits, useGrouping (auto / always / min2 /
    #   never, plus the legacy "true"/"false"), signDisplay (auto /
    #   always / never / exceptZero), notation (standard / scientific /
    #   engineering / compact), compactDisplay (short / long),
    #   style (decimal / percent / currency / unit), currency +
    #   currencyDisplay (symbol / narrowSymbol / code / name), unit +
    #   unitDisplay (short / long / narrow), minimumSignificantDigits /
    #   maximumSignificantDigits, numberingSystem.
    #
    # Unknown option NAMES are ignored (Fluent's contract); a bad value
    # for a known option raises FunctionError (the NUMBER() fallback),
    # as does a non-numeric value. `locale:` looks the symbols up in
    # the sealed package and an unknown locale raises CldrError; without
    # `locale:` (and without a data-driven option) the package is never
    # touched. The formatting engine is Rhoella::NumberFormat.fluent_format;
    # a currency or unit the package does not carry is a loud CldrError.
    # The builtins are module methods wrapped as shareable Method
    # objects. A shareable Proc called concurrently from several Ractors
    # aborts CRuby 4.0 (rhoella/rhoella#306); a shareable Method does not.
    def self.number(value, **opts)
      match = /\A(-?)(\d+)(?:\.(\d+))?\z/.match(value.to_s.strip)
      raise FunctionError, "NUMBER expects a number, got #{value.inspect}" unless match
    
      options = number_options(opts)
      data = number_data(opts["locale"], options)
      digits = match[2] + (match[3] ? ".#{match[3]}" : "")
      rational = Rational(digits)
      negative_zero = match[1] == "-" && rational.zero?
      rational = -rational if match[1] == "-"
      NumberFormat.fluent_format(rational, options, data, negative_zero: negative_zero)
    end
    NUMBER = Rhoella.shareable_callable(:number, self)

    # SPELLOUT: RBNF-backed number spelling over the sealed CLDR
    # package — `SPELLOUT($n, locale: "ja", ruleset: "spellout-cardinal")`.
    # The ruleset defaults to the locale's citation cardinal (the
    # artifact's role: spellout-cardinal, or the CLDR-marked citation
    # form — masculine/sinokorean where the locale genders them); any
    # other baked ruleset name is addressable. Invalid number arguments
    # raise FunctionError (the `SPELLOUT()` fallback, like NUMBER); a
    # locale or ruleset the package lacks, or rule syntax the evaluator
    # does not implement, raises CldrError — loud, never silently wrong.
    def self.spellout(value, **opts)
      raise FunctionError, "SPELLOUT expects a number, got #{value.inspect}" unless number?(value)

      Cldr.spellout(integer!(value),
                    locale: opts.fetch("locale", "en-US"),
                    ruleset: opts.fetch("ruleset", "spellout-cardinal"))
    end
    SPELLOUT = Rhoella.shareable_callable(:spellout, self)

    # ORDINAL: the spellout-ordinal surface ("1st"→"first", ja "第…"),
    # defaulting to the locale's citation ordinal role; per-label key
    # overrides flow from catalogs as term attributes.
    def self.ordinal(value, **opts)
      raise FunctionError, "ORDINAL expects a number, got #{value.inspect}" unless number?(value)

      Cldr.ordinal(integer!(value),
                   locale: opts.fetch("locale", "en-US"),
                   ruleset: opts.fetch("ruleset", "spellout-ordinal"))
    end
    ORDINAL = Rhoella.shareable_callable(:ordinal, self)

    # LIST: fluent's list-conjunction builtin over the baked CLDR
    # listPatterns — `LIST($items, conj: "and"/"or"/"unit")` joins
    # already-localized items with the locale's start/middle/end/"2"
    # pairs (the host localizes; rhoella only joins). Items arrive as a
    # Fluent list variable (rendered ", "-joined — see Formatter) or a
    # literal string of the same shape; locales the package lacks fall
    # back to the bare ", " join (the plurals fallback law).
    def self.list(value, **opts)
      items = value.is_a?(Array) ? value.map(&:to_s) : value.to_s.split(", ")
      Cldr.list(items,
                locale: opts.fetch("locale", "en-US"),
                conj: opts.fetch("conj", "and"),
                style: opts.fetch("style", "standard"))
    end
    LIST = Rhoella.shareable_callable(:list, self)

    # DATETIME: fluent's DATETIME builtin (rhoella/rhoella#441) over the
    # sealed CLDR date patterns/skeletons and calendar symbols:
    # `DATETIME("2026-12-30", dateStyle: "medium")` /
    # `DATETIME($ts, year: "numeric", month: "long", day: "numeric")` /
    # `DATETIME($ts, timeStyle: "short", timeZone: "UTC")`.
    #
    # Input: an ISO-8601 date ("YYYY-MM-DD") or date-time
    # ("YYYY-MM-DDTHH:MM[:SS[.fff]][Z|±HH:MM]"). An offset converts the
    # instant to UTC; a value without an offset is read as UTC (the
    # sealed package carries zone names, not transition rules, so UTC
    # is the only representable zone — timeZone: accepts "UTC" alone).
    # Anything else raises FunctionError (the DATETIME() fallback).
    #
    # Options (unknown names ignored; a bad value raises FunctionError):
    #   locale, dateStyle / timeStyle (full long medium short),
    #   weekday / era (long short narrow), year (numeric 2-digit),
    #   month (numeric 2-digit long short narrow), day / hour / minute /
    #   second (numeric 2-digit), fractionalSecondDigits (1 2 3; needs
    #   second), dayPeriod (narrow short long; needs hour), hour12
    #   (true false), hourCycle (h11 h12 h23 h24), timeZoneName (short
    #   long shortOffset longOffset shortGeneric longGeneric; needs a
    #   time component), timeZone ("UTC" / "Etc/UTC").
    # dateStyle/timeStyle cannot combine with component options; a
    # skeleton the locale's availableFormats does not carry (after
    # width normalisation) is a FunctionError. The engine is
    # Rhoella::DateFormat.format_intl; docs/dates.md is the contract.
    def self.datetime(value, **opts)
      components = parse_iso_instant(value.to_s.strip)
      unless components
        raise FunctionError, "DATETIME expects an ISO-8601 date or date-time, got #{value.inspect}"
      end

      options = datetime_options(opts)
      locale = opts["locale"] || "en-US"
      if Cldr.calendar_symbols(locale).nil?
        raise CldrError, "no baked calendar symbols for locale #{locale.inspect} " \
                         "(package carries: #{Cldr.locales.join(', ')})"
      end
      DateFormat.format_intl(components, options, locale)
    end
    DATETIME = Rhoella.shareable_callable(:datetime, self)

    # The option tables are Ractor-shareable trees (deep-frozen): the
    # registered functions run inside worker Ractors, and a non-shareable
    # constant raises Ractor::IsolationError there (rhoella#306/#362).
    def self.shareable_tree(value)
      Ractor.make_shareable(value)
    rescue StandardError
      value.freeze
    end

    NUMBER_SIGNS = shareable_tree({ "auto" => :auto, "always" => :always, "never" => :never,
                                    "exceptZero" => :except_zero })
    NUMBER_NOTATIONS = shareable_tree({ "standard" => :standard, "scientific" => :scientific,
                                        "engineering" => :engineering, "compact" => :compact })
    NUMBER_COMPACT_DISPLAYS = shareable_tree({ "short" => :short, "long" => :long })
    NUMBER_STYLES = shareable_tree({ "decimal" => :decimal, "percent" => :percent,
                                     "currency" => :currency, "unit" => :unit })
    NUMBER_CURRENCY_DISPLAYS = shareable_tree({ "symbol" => :symbol, "narrowSymbol" => :narrow_symbol,
                                                "code" => :code, "name" => :name })
    NUMBER_UNIT_DISPLAYS = shareable_tree({ "short" => :short, "long" => :long, "narrow" => :narrow })
    NUMBER_USE_GROUPING = shareable_tree({ "auto" => :auto, "always" => :always, "true" => :always,
                                           "never" => :never, "false" => :never, "min2" => :min2 })

    DATETIME_STYLES = shareable_tree(%w[full long medium short])
    DATETIME_COMPONENT_VALUES = shareable_tree({
      "weekday" => %w[long short narrow],
      "era" => %w[long short narrow],
      "year" => %w[numeric 2-digit],
      "month" => %w[numeric 2-digit long short narrow],
      "day" => %w[numeric 2-digit],
      "hour" => %w[numeric 2-digit],
      "minute" => %w[numeric 2-digit],
      "second" => %w[numeric 2-digit]
    })
    DATETIME_HOUR_CYCLES = shareable_tree(%w[h11 h12 h23 h24])
    DATETIME_DAY_PERIODS = shareable_tree(%w[narrow short long])
    DATETIME_TIME_ZONE_NAMES = shareable_tree(%w[short long shortOffset longOffset shortGeneric longGeneric])
    DATETIME_TIME_ZONES = shareable_tree(%w[UTC Etc/UTC])
    ISO_INSTANT_RE = /\A(\d{4})-(\d{2})-(\d{2})(?:T(\d{2}):(\d{2})(?::(\d{2})(?:\.(\d{1,9}))?)?(?:(Z)|([+-])(\d{2}):(\d{2}))?)?\z/.freeze

    def self.number_option(opts, name, map, default)
      raw = opts[name]
      return default if raw.nil?

      value = map[raw.to_s]
      return value if value

      raise FunctionError, "NUMBER option #{name} does not accept #{raw.inspect} " \
                           "(expected one of: #{map.keys.join(', ')})"
    end

    def self.number_digit_option(opts, name)
      raw = opts[name]
      return nil if raw.nil?

      text = raw.to_s.strip
      return Integer(text, 10) if text.match?(/\A\d+\z/)

      raise FunctionError, "NUMBER option #{name} expects a non-negative integer, got #{raw.inspect}"
    end

    def self.number_options(opts)
      style = number_option(opts, "style", NUMBER_STYLES, :decimal)
      currency = nil
      unit = nil
      if style == :currency
        raw = opts["currency"].to_s
        unless raw.match?(/\A[A-Za-z]{3}\z/)
          raise FunctionError, "NUMBER style currency needs the currency option " \
                               "(a 3-letter ISO 4217 code), got #{opts['currency'].inspect}"
        end
        currency = raw.upcase
      end
      if style == :unit
        raw = opts["unit"].to_s
        unless raw.match?(/\A[A-Za-z][A-Za-z0-9-]*\z/)
          raise FunctionError, "NUMBER style unit needs the unit option " \
                               "(a CLDR unit identifier), got #{opts['unit'].inspect}"
        end
        unit = raw
      end
      {
        style: style,
        notation: number_option(opts, "notation", NUMBER_NOTATIONS, :standard),
        compact_display: number_option(opts, "compactDisplay", NUMBER_COMPACT_DISPLAYS, :short),
        sign_display: number_option(opts, "signDisplay", NUMBER_SIGNS, :auto),
        use_grouping: number_option(opts, "useGrouping", NUMBER_USE_GROUPING, :auto),
        currency: currency,
        currency_display: number_option(opts, "currencyDisplay", NUMBER_CURRENCY_DISPLAYS, :symbol),
        unit: unit,
        unit_display: number_option(opts, "unitDisplay", NUMBER_UNIT_DISPLAYS, :short),
        numbering_system: opts["numberingSystem"],
        locale: opts["locale"],
        minimum_integer_digits: number_digit_option(opts, "minimumIntegerDigits"),
        minimum_fraction_digits: number_digit_option(opts, "minimumFractionDigits"),
        maximum_fraction_digits: number_digit_option(opts, "maximumFractionDigits"),
        minimum_significant_digits: number_digit_option(opts, "minimumSignificantDigits"),
        maximum_significant_digits: number_digit_option(opts, "maximumSignificantDigits")
      }
    end

    # The formatting data for a NUMBER call: the static en-US defaults
    # when no option needs the sealed package (the rhoella-cldr#1 law:
    # without `locale:` the package is never touched), otherwise the
    # package's number-symbol record (the numbering system's record when
    # numberingSystem is named, with its digit table) plus the locale's
    # scientific pattern. A locale the package lacks raises CldrError.
    def self.number_data(locale, options)
      needs_package = !locale.nil? || options[:style] == :currency || options[:style] == :unit ||
                      options[:notation] == :compact || !options[:numbering_system].nil?
      return NumberFormat::STATIC_EN_DATA if needs_package == false

      loc = locale || "en-US"
      base = nil
      if locale
        base = Cldr.number_symbols(locale) or
          raise CldrError, "no baked number symbols for locale #{locale.inspect} " \
                           "(package carries: #{Cldr.locales.join(', ')})"
      end
      digits = nil
      if (ns = options[:numbering_system])
        system = Cldr.numbering_system(ns.to_s)
        unless system && system["type"] == "numeric" && system["digits"]
          raise FunctionError, "NUMBER numberingSystem #{ns.inspect} is not a numeric " \
                               "numbering system the package carries"
        end
        record = Cldr.number_symbols_for(loc, ns.to_s) || base || Cldr.number_symbols("en-US")
        digits = system["digits"]
      else
        record = base || Cldr.number_symbols("en-US")
      end
      symbols = record["symbols"] || {}
      decimal_pattern = record["decimal_pattern"] || "#,##0.###"
      min_grouping = record["minimum_grouping_digits"].to_i
      {
        decimal: symbols["decimal"] || ".",
        group: symbols["group"] || ",",
        plus: symbols["plusSign"] || "+",
        minus: symbols["minusSign"] || "-",
        percent: symbols["percentSign"] || "%",
        decimal_pattern: decimal_pattern,
        percent_pattern: record["percent_pattern"] || "#,##0%",
        currency_pattern: record["currency_pattern"] || "¤#,##0.00",
        group_size: NumberFormat.primary_group_size(decimal_pattern),
        min_grouping: min_grouping.positive? ? min_grouping : 1,
        locale: loc,
        digits: digits,
        scientific_pattern: (Cldr.number_patterns(loc) || {})["scientific_pattern"] || "#E0"
      }
    end

    def self.datetime_enum(opts, name, allowed)
      raw = opts[name]
      return nil if raw.nil?

      text = raw.to_s
      return text if allowed.include?(text)

      raise FunctionError, "DATETIME option #{name} does not accept #{raw.inspect} " \
                           "(expected one of: #{allowed.join(', ')})"
    end

    def self.datetime_options(opts)
      options = {}
      date_style = datetime_enum(opts, "dateStyle", DATETIME_STYLES)
      time_style = datetime_enum(opts, "timeStyle", DATETIME_STYLES)
      DATETIME_COMPONENT_VALUES.each do |name, allowed|
        value = datetime_enum(opts, name, allowed)
        options[name.to_sym] = value if value
      end
      if (fsd = opts["fractionalSecondDigits"])
        unless %w[1 2 3].include?(fsd.to_s)
          raise FunctionError, "DATETIME option fractionalSecondDigits does not accept " \
                               "#{fsd.inspect} (expected one of: 1, 2, 3)"
        end
        options[:fractional_second_digits] = fsd.to_s.to_i
      end
      if (dp = datetime_enum(opts, "dayPeriod", DATETIME_DAY_PERIODS))
        options[:day_period] = dp
      end
      if (tzn = datetime_enum(opts, "timeZoneName", DATETIME_TIME_ZONE_NAMES))
        options[:time_zone_name] = tzn
      end
      if (tz = opts["timeZone"])
        unless DATETIME_TIME_ZONES.include?(tz.to_s)
          raise FunctionError, "DATETIME timeZone only supports UTC (the sealed package " \
                               "carries no zone transitions), got #{tz.inspect}"
        end
      end
      if (h12 = opts["hour12"])
        options[:hour_cycle] =
          case h12.to_s
          when "true", "1" then :h12
          when "false", "0" then :h23
          else
            raise FunctionError, "DATETIME option hour12 does not accept #{h12.inspect} " \
                                 "(expected true or false)"
          end
      elsif (hc = datetime_enum(opts, "hourCycle", DATETIME_HOUR_CYCLES))
        options[:hour_cycle] = hc.to_sym
      end

      component_used = (DATETIME_COMPONENT_VALUES.keys +
                        %w[fractionalSecondDigits dayPeriod hour12 hourCycle timeZoneName]).any? do |name|
        opts.key?(name)
      end
      if date_style || time_style
        raise FunctionError, "DATETIME dateStyle/timeStyle cannot combine with component options" if component_used

        options[:date_style] = date_style if date_style
        options[:time_style] = time_style if time_style
        return options
      end

      if options[:fractional_second_digits] && options[:second].nil?
        raise FunctionError, "DATETIME fractionalSecondDigits needs the second option"
      end
      if options[:day_period] && options[:hour].nil?
        raise FunctionError, "DATETIME dayPeriod needs the hour option"
      end
      if options[:time_zone_name] && !(options[:hour] || options[:minute] || options[:second])
        raise FunctionError, "DATETIME timeZoneName needs a time component (hour, minute or second)"
      end

      if options.values_at(:weekday, :era, :year, :month, :day, :hour, :minute, :second).all?(&:nil?)
        # Intl's default: year, month and day numeric (skeleton "yMd").
        options[:year] = "numeric"
        options[:month] = "numeric"
        options[:day] = "numeric"
      end
      options
    end

    # An ISO-8601 date or date-time as UTC components (an explicit
    # offset converts the instant to UTC); nil for any other shape.
    def self.parse_iso_instant(text)
      m = ISO_INSTANT_RE.match(text)
      return nil unless m

      year = m[1].to_i
      month = m[2].to_i
      day = m[3].to_i
      hour = m[4] ? m[4].to_i : 0
      minute = m[5] ? m[5].to_i : 0
      second = m[6] ? m[6].to_i : 0
      return nil unless year >= 1 && month.between?(1, 12) && day.between?(1, days_in_month(year, month))
      return nil unless hour <= 23 && minute <= 59 && second <= 59

      offset = 0
      if m[9]
        oh = m[10].to_i
        om = m[11].to_i
        return nil unless oh <= 23 && om <= 59

        offset = (oh * 3600) + (om * 60)
        offset = -offset if m[9] == "-"
      end
      millis = m[7] ? m[7][0, 3].ljust(3, "0").to_i : 0
      instant = Time.utc(year, month, day, hour, minute, second) - offset
      { y: instant.year, mo: instant.month, d: instant.day,
        h: instant.hour, mi: instant.min, s: instant.sec, ms: millis }
    end

    def self.days_in_month(year, month)
      return 29 if month == 2 && (year % 4).zero? && (!(year % 100).zero? || (year % 400).zero?)

      [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1]
    end

    def self.number?(value)
      value.to_s.strip.match?(/\A-?\d+(\.\d+)?\z/)
    end

    def self.integer!(value)
      Integer(value.to_s.strip, 10)
    rescue ArgumentError
      raise FunctionError, "expects an integer, got #{value.inspect}"
    end

    DEFAULT = {
      "NUMBER" => NUMBER,
      "SPELLOUT" => SPELLOUT,
      "ORDINAL" => ORDINAL,
      "LIST" => LIST,
      "DATETIME" => DATETIME,
    }.freeze
  end

  # The sealed CLDR data package (the optional rhoella-cldr companion
  # gem — resolved by explicit path, the installed gem, or
  # ENV["RHOELLA_CLDR_DATA"]) and the RBNF evaluator: lazy,
  # checksum-verified loads of the baked locale data — spellout,
  # ordinals, calendar symbols, list patterns, plural rules. Only the
  # locale surfaces (and the numeric plural SELECT arm) read it;
  # resolution without them never touches the package.
  autoload :Cldr, "rhoella/cldr"
  autoload :Rbnf, "rhoella/rbnf"

  # CLDR cardinal plural rules (package-fed compact rule strings, no
  # ICU): the selector engine resolves [one]/[other]-style variant keys
  # against the bundle locale.
  autoload :PluralRules, "rhoella/plural_rules"

  # The UTS#10 collation comparator (rhoella#27) over the sealed root
  # table: Rhoella::Collation.compare / sort_key — data resolves via
  # the rhoella-cldr gem's sealed package (explicit path, gem, or
  # ENV["RHOELLA_COLLATION_DATA"]).
  autoload :Collation, "rhoella/collation"

  # The punctuation profiles (rhoella#90): construct-typed l10n CONFIG —
  # quote kinds, terminator placement, nesting by content, boundary-class
  # spacing — sealed under profiles/punctuation/. rhoella holds no
  # punctuation algorithm: a renderer reads the profile and owns the text.
  autoload :Punctuation, "rhoella/punctuation"

  # Unicode text segmentation (rhoella/rhoella#442): the UAX #29
  # grapheme-cluster, word and sentence boundaries and the UAX #14
  # line-break opportunities over the sealed CLDR rule chains
  # (rhoella-cldr segmentation-rules.json + unicode-properties.json).
  autoload :Segmentation, "rhoella/segmentation"

  # The shared Unicode set and property machinery of the CLDR-driven
  # engines: the UnicodeSet range algebra and the \p{...} property
  # resolver over the sealed unicode-properties.json artifact.
  autoload :UnicodeSet, "rhoella/unicode_set"
  autoload :UnicodeProperties, "rhoella/unicode_set"

  # CLDR transforms (transliteration) — rhoella/rhoella#445: the
  # rule-driven transform engine over the sealed CLDR 49 transform
  # rules (rhoella-cldr transforms.json + unicode-properties.json).
  autoload :Transforms, "rhoella/transforms"

  # Locale-aware Unicode 18.0.0 case mapping — rhoella/rhoella#496: the
  # SpecialCasing / CaseFolding / simple mappings over the sealed
  # casing.json tables and the Unicode properties (rhoella-cldr 0.2.58).
  autoload :CaseMap, "rhoella/case_map"

  # The localization workflow toolkit — rhoella/rhoella#497: catalog QA
  # (qa_catalog), catalog diff (diff_catalog) and pseudo-localization
  # (pseudo_localize) over the Fluent parser and the plural rules.
  autoload :Catalog, "rhoella/catalog"

  # CLDR unit conversion — rhoella/rhoella#445: the factor/offset
  # conversion tables (rhoella-cldr unit-conversion.json) and the
  # locale unit preferences applied to pick the preferred unit.
  autoload :UnitConversion, "rhoella/unit_conversion"

  # The Rust-core binding (magnus, the owner ruling 2026-12-05): the
  # engine when the extension is installed; RHOELLA_ENGINE=ruby forces
  # the reference above (the conformance-vector generator does).
  autoload :Native, "rhoella/native"
  autoload :VERSION, "rhoella/version"

  # The Context architecture (owner ruling 2026-12-23): global
  # read-only content is shared — one deep-frozen, shareable object per
  # artifact that every Ractor reads by identity (Rhoella::Data, fed by
  # the surfaces); context information is NOT shared unless explicitly
  # useful and safe — each thread of execution owns a Rhoella::Context
  # (compiled state and its own copies), and Rhoella::Bundle is the
  # explicit Fluent context.
  autoload :Data, "rhoella/data"
  autoload :Context, "rhoella/context"

  # Canonical setup

  # Publish the main Ractor's resolved package directories and seed the
  # native core so non-main Ractors can use the engine. Call in the main
  # Ractor before spawning worker Ractors (e.g. from a compile seal).
  # Also materializes every lazily loaded public-API constant
  # (eager_load_for_ractors!): Ruby < 3.4 forbids an autoload or require
  # from a non-main Ractor (rhoella/rhoella#371).
  def self.publish_ractor_state!
    return unless Ractor.current == Ractor.main

    Native.publish_ractor_state!
    eager_load_for_ractors!
    nil
  end
  autoload :CLI, "rhoella/cli"
  autoload :MF2, "rhoella/mf2"
  autoload :NumberFormat, "rhoella/number_format"
  autoload :DateFormat, "rhoella/date_format"
  autoload :CST, "rhoella/cst"
  autoload :Record, "rhoella/record"

  # ICU MessageFormat 1 → MessageFormat 2 / Fluent migration
  # (rhoella/rhoella#465): the MF1 parser and the two converters, with
  # the loss report. A pure function of the source — Ractor-safe.
  autoload :Migrate, "rhoella/migrate"

  # XLIFF 2.2 round-trip (rhoella/rhoella#464): FTL / MessageFormat 2
  # export to an XLIFF 2.2 document (with the Plural, Gender, and
  # Select module `pgs:1.0`) and import back to message source — a
  # pure function of the source and the document — Ractor-safe.
  autoload :Xliff, "rhoella/xliff"

  # The constants a worker Ractor may reach through the public API.
  # CLI is left out: optparse stays lazy and the command line is a
  # process-entry surface, not a worker API.
  RACTOR_EAGER_CONSTANTS = %i[Cldr Rbnf PluralRules Collation Punctuation
                              Segmentation UnicodeSet UnicodeProperties
                              Transforms UnitConversion Native VERSION Data
                              Context MF2 NumberFormat DateFormat CST
                              Record Migrate Xliff CaseMap Catalog].freeze

  # Force every lazily loaded public-API constant in the main Ractor —
  # the "global read-only content" half of the Context architecture is
  # fully materialized before worker Ractors spawn, because Ruby < 3.4
  # forbids an autoload (Ractor::UnsafeError) and any require (RubyGems'
  # activation monitor) from a non-main Ractor. Covers the nested
  # Collation::NFD_DECOMPOSITIONS autoload and Digest::SHA256, which the
  # digest gem requires lazily (digest/sha2) on first reference.
  def self.eager_load_for_ractors!
    return unless Ractor.current == Ractor.main

    require "digest"
    RACTOR_EAGER_CONSTANTS.each { |name| const_get(name) }
    # The references materialize the nested autoload and the lazy digest
    # require; bind them so ruby -w sees no void-context constant.
    _ = [Collation::NFD_DECOMPOSITIONS, Digest::SHA256]
    nil
  end

  # ---------------------------------------------------------------------------
  # The CLDR engine API (Kaleidl-style module functions): the audited
  # surface every consumer of the twitter_cldr replacement calls.
  # ---------------------------------------------------------------------------

  # RBNF-backed number spelling: Rhoella.spellout(42, locale: "ja") →
  # "四十二". `ruleset:` selects a baked ruleset ("spellout-cardinal" is
  # the locale's citation cardinal; "spellout-ordinal" and friends are
  # addressable). Raises Rhoella::CldrError for locales or rulesets the
  # package lacks and for rule syntax beyond the evaluator's documented
  # subset — never silently wrong.
  def self.spellout(number, locale: "en-US", ruleset: "spellout-cardinal")
    return Native.spellout(number, locale, ruleset) if Native.active?

    Cldr.spellout(number, locale: locale, ruleset: ruleset)
  end

  # The ordinal surface: Rhoella.ordinal(1) → "first"; ja/zh ordinate
  # forms come from their baked roles. `ruleset:` selects a baked
  # ruleset (default "spellout-ordinal", the citation ordinal).
  def self.ordinal(number, locale: "en-US", ruleset: "spellout-ordinal")
    return Native.ordinal(number, locale, ruleset) if Native.active?

    Cldr.ordinal(number, locale: locale, ruleset: ruleset)
  end

  # The RBNF discovery surface: the public rulesets a locale's baked
  # groups carry — the names `spellout`/`ordinal` accept — and the
  # roles map (the bake's citation cardinal/ordinal). Raises
  # Rhoella::CldrError for a locale the package lacks.
  def self.rbnf_rulesets(locale = "en-US")
    return Native.rbnf_rulesets(locale) if Native.active?

    Cldr.rbnf_rulesets(locale)
  end

  # The symbol tables for a calendar in a locale: months, days,
  # dayPeriods, quarters, eras — gregorian by default (rhoella/rhoella#169
  # adds the sixteen non-gregorian CLDR calendars via `calendar:`). nil
  # for a locale the package lacks; an unknown calendar name is a loud
  # CldrError.
  def self.calendar_symbols(locale, calendar: :gregorian)
    return Native.calendar_symbols(locale, calendar) if Native.active?

    Cldr.calendar_symbols(locale, calendar: calendar)
  end

  # The display name for a code (language, script or territory) in a
  # locale (rhoella#39): Rhoella.display_name("de", locale: "fr") →
  # "allemand"; kind: :language / :script / :territory. nil for a code
  # or locale the package lacks — the locale-function fallback law.
  def self.display_name(code, locale: "en-US", kind: :language)
    return Native.display_name(code, locale, kind: kind) if Native.active?

    Cldr.display_name(code, locale, kind: kind)
  end

  # The code pattern for a display-name kind (rhoella/rhoella#171):
  # "Language: {0}" — the {0} stays the host's to fill.
  def self.code_pattern(kind, locale = "en-US")
    return Native.code_pattern(kind, locale) if Native.active?

    Cldr.code_pattern(kind, locale)
  end

  # The locale display pattern (rhoella/rhoella#437): the three CLDR
  # patterns that compose localized display names — locale_pattern
  # ("{0} ({1})"), locale_separator ("{0}, {1}") and
  # locale_key_type_pattern ("{0}: {1}"). nil for a locale the package
  # lacks.
  def self.locale_display_pattern(locale = "en-US")
    return Native.locale_display_pattern(locale) if Native.active?

    Cldr.locale_display_pattern(locale)
  end

  # The subdivision display names (rhoella/rhoella#435): the locale's
  # CLDR cldr-subdivisions-full record — names (code → display name:
  # "gbeng" → "England"), locale, inherited_from. English carries the
  # full table; the other locales the localized entries they define.
  # nil for a locale the package carries none for.
  def self.subdivision_names(locale = "en-US")
    return Native.subdivision_names(locale) if Native.active?

    Cldr.subdivision_names(locale)
  end

  # One subdivision display name (rhoella/rhoella#435): nil for an
  # unknown code or locale.
  def self.subdivision_name(code, locale = "en-US")
    return Native.subdivision_name(code, locale) if Native.active?

    Cldr.subdivision_name(code, locale)
  end

  # The per-locale CLDR delimiters (rhoella#93): the four quotation marks
  # the sealed package bakes from cldr-misc-full — quotation_start/end,
  # alternate_quotation_start/end. nil for a locale the package lacks
  # through the subtag ladder; for normative publication the punctuation
  # profiles (rhoella#90) are the tradition-exact surface, this is the
  # quick CLDR set across the whole baked locale list.
  def self.delimiters(locale)
    return Native.delimiters(locale) if Native.active?

    Cldr.delimiters(locale)
  end

  # The date interval formats (rhoella/rhoella#166):
  # Rhoella.date_interval_patterns("en-US", "yMMMd") → the skeleton's
  # greatest-difference map ({"d" => "MMM d – d, y", …}); nil for a
  # locale or skeleton the package lacks.
  def self.date_interval_patterns(locale, skeleton)
    return Native.date_interval_patterns(locale, skeleton) if Native.active?

    Cldr.date_interval_patterns(locale, skeleton)
  end

  # The interval pattern for two datetimes whose greatest difference is
  # +greatest_difference+ ("y"/"M"/"d"/"H"/"m"/"a"/…): the skeleton's
  # pattern for that component, or the locale's intervalFormatFallback
  # when the skeleton lacks the component. The {0}/{1} placeholders stay
  # the host's to fill.
  def self.date_interval_pattern(locale, skeleton, greatest_difference)
    return Native.date_interval_pattern(locale, skeleton, greatest_difference) if Native.active?

    Cldr.date_interval_pattern(locale, skeleton, greatest_difference)
  end

  # The locale's intervalFormatFallback template ("{0} – {1}").
  def self.interval_format_fallback(locale)
    return Native.interval_format_fallback(locale) if Native.active?

    Cldr.interval_format_fallback(locale)
  end

  # The unit vocabulary (the units-domain model): the localized display
  # names, per-count patterns and compound patterns a renderer needs to
  # localize a measurement — the number itself renders in plurimath
  # (rhoella#36); rhoella owns the vocabulary and substitutes nothing, a
  # pattern's {0} (and {1}) is the host's to fill. nil for a locale the
  # package lacks — the locale-function fallback law; loud CldrErrors
  # for an unknown form/compound/category and a unit the package does
  # not carry (no English fallback).
  def self.unit_name(unit, locale: "en-US", form: "long")
    return Native.unit_name(unit, locale, form: form) if Native.active?

    Cldr.unit_name(unit, locale, form: form)
  end

  def self.unit_pattern(unit, count:, locale: "en-US", form: "long")
    return Native.unit_pattern(unit, count, locale, form: form) if Native.active?

    Cldr.unit_pattern(unit, count: count, locale: locale, form: form)
  end

  def self.unit_compound_pattern(compound, count: nil, locale: "en-US", form: "long")
    return Native.unit_compound_pattern(compound, count, locale, form: form) if Native.active?

    Cldr.unit_compound_pattern(compound, count: count, locale: locale, form: form)
  end

  # The mixed-unit composition (rhoella/rhoella#168, TR35 Unit
  # Sequences): join already-localized unit quantities with the
  # locale's unit listPattern at the width `form` names (long → unit,
  # short → unit-short, narrow → unit-narrow); the list law's ", "
  # join is the locale-miss fallback.
  def self.unit_sequence(items, locale: "en-US", form: "long")
    return Native.unit_sequence(items, locale, form: form) if Native.active?

    Cldr.unit_sequence(items, locale: locale, form: form)
  end

  # The durationUnit pattern (rhoella/rhoella#168): the CLDR
  # durationUnitPattern for a duration type — "hm" → "h:mm", "hms" →
  # "h:mm:ss", "ms" → "m:ss". nil for a locale the package lacks.
  def self.duration_pattern(type, locale = "en-US")
    return Native.duration_pattern(type, locale) if Native.active?

    Cldr.duration_pattern(type, locale)
  end

  # The coordinate-unit display name and direction patterns
  # (rhoella/rhoella#168) per form.
  def self.coordinate_unit_name(locale = "en-US", form: "long")
    return Native.coordinate_unit_name(locale, form: form) if Native.active?

    Cldr.coordinate_unit_name(locale, form: form)
  end

  def self.coordinate_unit_pattern(direction, locale = "en-US", form: "long")
    return Native.coordinate_unit_pattern(direction, locale, form: form) if Native.active?

    Cldr.coordinate_unit_pattern(direction, locale, form: form)
  end

  # The currency vocabulary (cldr-numbers-full): display names, the
  # standard and narrow symbols, and the per-plural-category amount
  # patterns composed as "{0} <name>" — the units family's contract
  # (rhoella#36: the {0} stays the host's to fill). nil through the
  # subtag ladder for a locale the package lacks; loud CldrError for an
  # unknown form or category and a currency the package does not carry.
  def self.currency_name(code, locale = "en-US")
    return Native.currency_name(code, locale) if Native.active?

    Cldr.currency_name(code, locale)
  end

  def self.currency_symbol(code, locale = "en-US", form: "standard")
    return Native.currency_symbol(code, locale, form: form) if Native.active?

    Cldr.currency_symbol(code, locale, form: form)
  end

  def self.currency_pattern(code, count:, locale: "en-US")
    return Native.currency_pattern(code, count, locale) if Native.active?

    Cldr.currency_pattern(code, count: count, locale: locale)
  end

  # The date/time format patterns (cldr-dates-full's gregorian): the
  # twelve standard patterns (date/time/datetime × full/long/medium/
  # short) and the availableFormats skeleton map. Rhoella owns the
  # PATTERNS — a datetime pattern composes through {1}/{0}, which stay
  # the host's to fill. nil through the subtag ladder for a locale the
  # package lacks; loud CldrError for an unknown kind or width.
  def self.date_pattern(locale = "en-US", kind: "date", format: "long")
    return Native.date_pattern(locale, kind, format) if Native.active?

    Cldr.date_pattern(locale, kind: kind, format: format)
  end

  def self.date_skeleton(locale = "en-US", skeleton)
    return Native.date_skeleton(locale, skeleton) if Native.active?

    Cldr.date_skeleton(locale, skeleton)
  end

  # The relative-date vocabulary (cldr-dates-full's fields): field
  # display names, the exact relatives, and the future/past relative-
  # time patterns. Rhoella owns the PATTERNS — a relative-time
  # pattern's {0} stays the host's to fill. nil through the subtag
  # ladder for a locale the package lacks; loud CldrError for an
  # unknown field, category or direction; an offset the locale lacks an
  # exact form for is a lookup miss.
  def self.date_field_name(field, locale = "en-US")
    return Native.date_field_name(field, locale) if Native.active?

    Cldr.date_field_name(field, locale)
  end

  def self.relative_date(field, offset, locale = "en-US")
    return Native.relative_date(field, offset, locale) if Native.active?

    Cldr.relative_date(field, offset, locale)
  end

  def self.relative_time_pattern(field, count:, locale: "en-US", direction: :future)
    return Native.relative_time_pattern(field, count, locale, direction) if Native.active?

    Cldr.relative_time_pattern(field, count: count, locale: locale, direction: direction)
  end

  # The time zone names vocabulary (rhoella/rhoella#184): the localized
  # zone name (the zone's own table name when the locale carries one,
  # else its current metazone's name), the exemplar city, the metazone
  # name, the locale's format templates, and the derived zone → metazone
  # map. nil through the subtag ladder and for unknown zones/metazones;
  # loud for an unknown width or kind.
  def self.time_zone_name(zone, locale = "en-US", width: "long", kind: "generic")
    return Native.time_zone_name(zone, locale, width: width, kind: kind) if Native.active?

    Cldr.time_zone_name(zone, locale, width: width, kind: kind)
  end

  def self.time_zone_exemplar_city(zone, locale = "en-US")
    return Native.time_zone_exemplar_city(zone, locale) if Native.active?

    Cldr.time_zone_exemplar_city(zone, locale)
  end

  def self.metazone_name(metazone, locale = "en-US", width: "long", kind: "generic")
    return Native.metazone_name(metazone, locale, width: width, kind: kind) if Native.active?

    Cldr.metazone_name(metazone, locale, width: width, kind: kind)
  end

  def self.time_zone_formats(locale = "en-US")
    return Native.time_zone_formats(locale) if Native.active?

    Cldr.time_zone_formats(locale)
  end

  def self.time_zone_metazone(zone)
    return Native.time_zone_metazone(zone) if Native.active?

    Cldr.time_zone_metazone(zone)
  end

  # The CLDR plural category for a number in a locale (delegates to the
  # package-fed evaluator behind the plural selectors). `type:` selects
  # the CLDR table: :cardinal (default) or :ordinal.
  def self.plural_category(number, locale = "en-US", type = :cardinal)
    PluralRules.category(number, locale, type)
  end

  # The CLDR plural category for a range (rhoella#187): the plural-ranges
  # table maps a <start, end> plural-category pair to the category of
  # the range; each of start/stop is a number (the category derives) or
  # a category name; a missing pair falls to the TR35 default (the end
  # category).
  def self.plural_range(start, stop, locale = "en-US")
    return Native.plural_range(start, stop, locale) if Native.active?

    Cldr.plural_range(start, stop, locale)
  end

  # The week vocabulary for a locale (rhoella#190): the resolved weekData
  # record — region, first_day, min_days, weekend_start, weekend_end and
  # week_of_preference. nil for a locale the package lacks.
  def self.week_data(locale = "en-US")
    return Native.week_data(locale) if Native.active?

    Cldr.week_data(locale)
  end

  # The measurement vocabulary for a locale (rhoella#212): the resolved
  # record — region, measurement_system, temperature_system, paper_size.
  # nil for a locale the package lacks.
  def self.measurement_data(locale = "en-US")
    return Native.measurement_data(locale) if Native.active?

    Cldr.measurement_data(locale)
  end

  # The currency fraction metadata for a code (rhoella#193): the resolved
  # record — digits, rounding, cash_digits, cash_rounding. A code the
  # table does not list falls to the default record; never nil.
  def self.currency_fraction(code)
    return Native.currency_fraction(code) if Native.active?

    Cldr.currency_fraction(code)
  end

  # The calendar preference list for a locale (rhoella#196): the
  # territory's ordered list of commonly used CLDR calendars. nil for a
  # locale the package lacks.
  def self.calendar_preference(locale = "en-US")
    return Native.calendar_preference(locale) if Native.active?

    Cldr.calendar_preference(locale)
  end

  # The hour-cycle preference record for a locale (rhoella#196):
  # {"preferred" => "h", "allowed" => ["h", "hb", "H", "hB"]}. nil for a
  # locale the package lacks.
  def self.time_data(locale = "en-US")
    return Native.time_data(locale) if Native.active?

    Cldr.time_data(locale)
  end

  # The day-period rule tables for a locale (rhoella#199): the
  # {"format" => {...}, "selection" => {...}} record. nil for a locale
  # the package lacks.
  def self.day_period_rules(locale = "en-US")
    return Native.day_period_rules(locale) if Native.active?

    Cldr.day_period_rules(locale)
  end

  # The day period for a time of day (rhoella#199): a "HH:MM" 24-hour
  # time mapped through the locale's rule table — the fixed `at` points
  # first, then the covering interval; a locale without a rule table
  # (or an unknown locale) falls back to am/pm per TR35.
  def self.day_period(time, locale = "en-US", type: :format)
    return Native.day_period(time, locale, type) if Native.active?

    Cldr.day_period(time, locale, type: type)
  end

  # The unit preference record for a locale (rhoella#202): the
  # territory's resolved {category => {usage => ranked unit list}}
  # record. nil for a locale the package lacks.
  def self.unit_preferences(locale = "en-US")
    return Native.unit_preferences(locale) if Native.active?

    Cldr.unit_preferences(locale)
  end

  # The ranked unit preference list for a category and usage
  # (rhoella#202): the TR35 usage truncation falls back through the
  # "-" segments to "default". nil for a locale the package lacks; an
  # unknown category is loud.
  def self.unit_preference(category, locale = "en-US", usage: "default")
    return Native.unit_preference(category, locale, usage) if Native.active?

    Cldr.unit_preference(category, locale, usage: usage)
  end

  # --- CLDR unit conversion (rhoella/rhoella#445) ------------------------

  # Convert a value between two CLDR unit ids (rhoella/rhoella#445),
  # e.g. Rhoella.convert_unit(1, from: "kilometer", to: "mile") — the
  # conversion tables of the sealed unit-conversion.json artifact over
  # the TR35 unit-id grammar (prefixes, powers, unit constants, per,
  # the deprecated unit aliases resolved first). The result is a plain
  # decimal string: exact when it terminates, else rounded half-up to
  # 15 significant digits (12 for the floating-point beaufort scale).
  # Unknown unit ids raise UnitConversion::UnknownUnitError,
  # non-convertible ones UnitConversion::IncompatibleUnitsError.
  def self.convert_unit(value, from:, to:)
    UnitConversion.convert(value, from, to)
  end

  # Decompose a value into a chain of target units (a mixed unit id
  # such as "foot-and-inch", or an Array of unit ids): every part but
  # the last is the truncated integer count, the last carries the
  # remaining exact value. Returns an Array of { "unit", "value" }.
  def self.convert_unit_to_parts(value, from:, to:)
    UnitConversion.convert_to_parts(value, from, to)
  end

  # Convert a value to the locale's preferred unit for the input
  # unit's quantity and the usage (TR35 unit preferences): the ranked
  # candidate list of the baked unit_preference, the geq thresholds
  # compared in base units against the absolute value; a mixed
  # candidate ("foot-and-inch") is returned decomposed. Returns
  # { "unit" => chosen unit id, "parts" => [{ "unit", "value" }, ...] }.
  # With no preference record for the locale or quantity the base unit
  # of the input measure is returned.
  def self.convert_unit_to_preferred(value, from:, locale: "en-US", usage: "default")
    UnitConversion.convert_to_preferred(value, from, locale: locale, usage: usage)
  end

  # The quantity (CLDR unit category) of a unit id — "length" for
  # "kilometer", "speed" for "mile-per-hour" — or nil for an unknown
  # unit or a unit with no quantity.
  def self.unit_quantity(unit)
    UnitConversion.quantity(unit)
  end

  # --- CLDR transforms (rhoella/rhoella#445) -----------------------------

  # The CLDR transform catalogue: one record per baked transform
  # (rhoella-cldr transforms.json, all 380), sorted by id, carrying the
  # metadata (aliases, backward_aliases, source, target, direction,
  # visibility, variant, draft) and the `supported` flag — its rule
  # text compiles and every transform it invokes is supported.
  def self.transforms
    Transforms.listing
  end

  # Resolve a transform id through the baked alias index — CLDR ids,
  # the BCP 47-style aliases, the backward aliases, the predefined
  # operations (NFC, NFD, Lower, ... and Fullwidth-Halfwidth /
  # Halfwidth-Fullwidth) and the CLDR script-name aliases (Hira-Latin):
  # { "transform" => canonical id, "direction" => "forward" or
  # "backward", "supported" => bool }, or nil for an unknown id.
  def self.transform_lookup(id)
    Transforms.lookup(id)
  end

  # Apply a CLDR transform to text (rhoella/rhoella#445): the rule
  # text evaluated over the sealed transforms.json rules and the
  # unicode-properties.json tables. Unknown ids raise
  # Transforms::UnknownTransformError; a known transform outside the
  # engine's scope raises Transforms::UnsupportedTransformError.
  def self.transliterate(text, id)
    Transforms.transliterate(text, id)
  end

  # The CLDR parent of a locale (rhoella#206): the explicit parentLocale
  # override when present, else the nonlikelyScript rule, else the default
  # truncation. Always a string (the chain ends at und).
  def self.parent_locale(locale = "en-US")
    return Native.parent_locale(locale) if Native.active?

    Cldr.parent_locale(locale)
  end

  # The collation-component parent of a locale (rhoella#206): the CLDR
  # parentLocale overrides for collation data, or nil.
  def self.collation_parent(locale = "en-US")
    return Native.collation_parent(locale) if Native.active?

    Cldr.collation_parent(locale)
  end

  # The CLDR likely subtags maximized (rhoella#209): TR35's Add Likely
  # Subtags — the most likely full lang-Script-Region form, or nil when
  # no lookup entry matches.
  def self.maximize_locale(locale = "en-US")
    return Native.maximize_locale(locale) if Native.active?

    Cldr.maximize_locale(locale)
  end

  # The CLDR likely subtags minimized (rhoella#209): TR35's Remove Likely
  # Subtags. favor: "region" (default) or "script"; an unknown favor is
  # loud; nil when the locale has no likely entry.
  def self.minimize_locale(locale = "en-US", favor: "region")
    return Native.minimize_locale(locale, favor) if Native.active?

    Cldr.minimize_locale(locale, favor: favor)
  end

  # The canonicalized locale id (rhoella#215): TR35 Annex C — the alias
  # rules canonicalization (iw -> he, sh -> sr-Latn, en-UK -> en-GB, ...).
  def self.canonical_locale(locale = "en-US")
    return Native.canonical_locale(locale) if Native.active?

    Cldr.canonical_locale(locale)
  end

  # The numbering-system registry record for a code (rhoella#218):
  # {"type" => "numeric", "digits" => "0123456789"} or
  # {"type" => "algorithmic", "rules" => "roman-upper"}. nil for an
  # unknown code.
  def self.numbering_system(code)
    return Native.numbering_system(code) if Native.active?

    Cldr.numbering_system(code)
  end

  # The whole numbering-system registry (rhoella#218): code → record over
  # the 97 CLDR numbering systems (78 numeric, 19 algorithmic).
  def self.numbering_systems
    return Native.numbering_systems if Native.active?

    Cldr.numbering_systems
  end

  # The locale's default numbering system (rhoella#218): the
  # defaultNumberingSystem id — bn → beng, my → mymr, ar → latn. nil for
  # a locale the package lacks.
  def self.default_numbering_system(locale = "en-US")
    return Native.default_numbering_system(locale) if Native.active?

    Cldr.default_numbering_system(locale)
  end

  # The locale's alternative numbering systems (rhoella#218): the
  # otherNumberingSystems map — native / traditional / finance (zh →
  # {"native" => "hanidec", "traditional" => "hans", "finance" =>
  # "hansfin"}). nil for a locale the package lacks.
  def self.other_numbering_systems(locale = "en-US")
    return Native.other_numbering_systems(locale) if Native.active?

    Cldr.other_numbering_systems(locale)
  end

  # The territory containment record for a code (rhoella#221): the
  # container record — "contains", the "grouping" / "deprecated" status
  # lists and "is_grouping" on the six grouping containers. nil for an
  # unknown code.
  def self.territory_containment(code)
    return Native.territory_containment(code) if Native.active?

    Cldr.territory_containment(code)
  end

  # The codes a territory container contains (rhoella#221): the record's
  # "contains" list — 001 → 019 002 150 142 009. nil for an unknown code.
  def self.territory_contains(code)
    return Native.territory_contains(code) if Native.active?

    Cldr.territory_contains(code)
  end

  # The containers a territory code is contained in (rhoella#221): the
  # inverse of the containment map — US → ["021", "UN"], 005 →
  # ["019", "419"]. Sorted; empty for a code no container carries.
  def self.territory_containers(code)
    return Native.territory_containers(code) if Native.active?

    Cldr.territory_containers(code)
  end

  # The Windows time zone mapping for a Windows zone id (rhoella#224): the
  # IANA time zone ids for the territory — the territory's entry when
  # present, else the 001 default. nil for an unknown Windows zone name.
  def self.windows_zone(windows_id, territory = "001")
    return Native.windows_zone(windows_id, territory) if Native.active?

    Cldr.windows_zone(windows_id, territory)
  end

  # The whole Windows time zone mapping registry (rhoella#224): Windows
  # zone name → {territory → [IANA ids]} over the 142 zones.
  def self.windows_zones
    return Native.windows_zones if Native.active?

    Cldr.windows_zones
  end

  # The Windows zone name of an IANA time zone id (rhoella#224): the
  # reverse of the mapping — America/New_York → Eastern Standard Time.
  # nil for an unknown IANA id.
  def self.windows_zone_name(iana_id)
    return Native.windows_zone_name(iana_id) if Native.active?

    Cldr.windows_zone_name(iana_id)
  end

  # The subdivision containment record for a code (rhoella#227): the
  # container code's contained subdivision codes. nil for an unknown code.
  def self.subdivision_contains(code)
    return Native.subdivision_contains(code) if Native.active?

    Cldr.subdivision_contains(code)
  end

  # The container of a subdivision code (rhoella#227): the reverse of the
  # containment map — usak → US; azbab → aznx. nil for an unknown
  # subdivision code.
  def self.subdivision_container(code)
    return Native.subdivision_container(code) if Native.active?

    Cldr.subdivision_container(code)
  end

  # The whole subdivision containment registry (rhoella#227): container
  # code → [subdivision codes] over the 413 containers.
  def self.subdivision_containment
    return Native.subdivision_containment if Native.active?

    Cldr.subdivision_containment
  end

  # The character fallback record for a code point (rhoella#230): the
  # ordered substitute strings for a U+XXXX code point — U+00AD → ["-"];
  # U+2015 → ["—", "-"]. nil for an unknown code point.
  def self.character_fallback(code)
    return Native.character_fallback(code) if Native.active?

    Cldr.character_fallback(code)
  end

  # The whole character fallback registry (rhoella#230): the 169 code
  # points → ordered substitute strings.
  def self.character_fallbacks
    return Native.character_fallbacks if Native.active?

    Cldr.character_fallbacks
  end

  # The language-matching data record (rhoella#233): the whole baked
  # language-matching resource — paradigm_locales, match_variables,
  # match_variable_regions and the 381 language_match rules.
  def self.language_matching
    return Native.language_matching if Native.active?

    Cldr.language_matching
  end

  # The language-matching distance (rhoella#233): TR35's matching
  # distance (MD) between a desired and a supported locale over the
  # written language-matching table. An Integer.
  def self.language_match_distance(desired, supported)
    return Native.language_match_distance(desired, supported) if Native.active?

    Cldr.language_match_distance(desired, supported)
  end

  # The grammatical-features data record (rhoella#236): the whole baked
  # grammatical-features resource — the 61 nominal-target locale records,
  # the three derivation records (und, de, fr) and the 55-locale
  # person-list gender policy.
  def self.grammatical_data
    return Native.grammatical_data if Native.active?

    Cldr.grammatical_data
  end

  # The nominal grammatical-feature record for a locale (rhoella#236):
  # the grammatical features the language's nominals inflect, through
  # the locale ladder. nil for a locale the package lacks.
  def self.grammatical_features(locale = "en-US")
    return Native.grammatical_features(locale) if Native.active?

    Cldr.grammatical_features(locale)
  end

  # The grammatical derivation rules for a locale (rhoella#236): the
  # derive_compound / derive_component rules — the locale's own record
  # where CLDR carries one (de, fr), else the root und record.
  def self.grammatical_derivations(locale = "en-US")
    return Native.grammatical_derivations(locale) if Native.active?

    Cldr.grammatical_derivations(locale)
  end

  # The person-list gender policy for a locale (rhoella#236):
  # neutral / mixedNeutral / maleTaints, through the locale ladder.
  def self.person_list_gender(locale = "en-US")
    return Native.person_list_gender(locale) if Native.active?

    Cldr.person_list_gender(locale)
  end

  # The whole BCP 47 extension keyword registry (rhoella#242).
  def self.bcp47_keywords
    return Native.bcp47_keywords if Native.active?

    Cldr.bcp47_keywords
  end

  # The BCP 47 keyword record for a key (rhoella#242).
  def self.bcp47_keyword(key)
    return Native.bcp47_keyword(key) if Native.active?

    Cldr.bcp47_keyword(key)
  end

  # The subdivision alias record for a code (rhoella#242).
  def self.subdivision_alias(code)
    return Native.subdivision_alias(code) if Native.active?

    Cldr.subdivision_alias(code)
  end

  # The time zone alias record for a zone id (rhoella#242).
  def self.zone_alias(zone_id)
    return Native.zone_alias(zone_id) if Native.active?

    Cldr.zone_alias(zone_id)
  end

  # The person-names record for a locale (rhoella#245).
  def self.person_names(locale = "en-US")
    return Native.person_names(locale) if Native.active?

    Cldr.person_names(locale)
  end

  # The locale's default name order (rhoella#245): "givenFirst" or
  # "surnameFirst".
  def self.person_name_order(locale = "en-US")
    return Native.person_name_order(locale) if Native.active?

    Cldr.person_name_order(locale)
  end

  # One person-name pattern from the locale's graph (rhoella#245):
  # order / length / usage / formality default to the locale's own.
  def self.person_name_pattern(locale = "en-US", order: nil, length: nil, usage: nil, formality: nil)
    if Native.active?
      return Native.person_name_pattern(locale, order, length, usage, formality)
    end

    Cldr.person_name_pattern(locale, order: order, length: length,
                                      usage: usage, formality: formality)
  end

  # The Unicode locale extension (-u-) keywords of a locale id
  # (rhoella#248).
  def self.locale_keywords(locale = "en-US")
    return Native.locale_keywords(locale) if Native.active?

    Cldr.locale_keywords(locale)
  end

  # The segmentation metadata for a locale (rhoella#249).
  def self.segmentations(locale = "en-US")
    return Native.segmentations(locale) if Native.active?

    Cldr.segmentations(locale)
  end

  # The SentenceBreak suppression list for a locale (rhoella#249).
  def self.sentence_suppressions(locale = "en-US")
    return Native.sentence_suppressions(locale) if Native.active?

    Cldr.sentence_suppressions(locale)
  end

  # The UAX #29 extended grapheme-cluster boundaries of text
  # (rhoella/rhoella#442), as Unicode code point offsets into the text
  # (an astral character counts as one; text[0...offset] slices at a
  # boundary), always including 0 and the text length — [0] for the
  # empty text. `locale:` selects a baked CLDR locale rule override
  # through the subtag ladder (the ja word and line rules, the zh /
  # zh-Hant line rules, ...); nil (the default) evaluates the root
  # ruleset, as does a locale with no override.
  def self.grapheme_boundaries(text, locale: nil)
    Segmentation.boundaries(:grapheme, text, locale: locale)
  end

  # The UAX #29 word boundaries of text, as code point offsets.
  def self.word_boundaries(text, locale: nil)
    Segmentation.boundaries(:word, text, locale: locale)
  end

  # The UAX #29 sentence boundaries of text, as code point offsets.
  # The CLDR abbreviation suppressions (sentence_suppressions) are a
  # separate vocabulary the caller applies.
  def self.sentence_boundaries(text, locale: nil)
    Segmentation.boundaries(:sentence, text, locale: locale)
  end

  # The UAX #14 line-break opportunities of text, as code point
  # offsets (including the implicit start and end breaks). Mandatory
  # breaks (after BK, CR, LF and NL) are included among the
  # opportunities.
  def self.line_break_opportunities(text, locale: nil)
    Segmentation.boundaries(:line, text, locale: locale)
  end

  # The segments of text cut at its boundaries: the substrings between
  # consecutive offsets of the kind's boundary list. kind is :grapheme,
  # :word, :sentence or :line (strings accepted).
  def self.segment(text, kind, locale: nil)
    Segmentation.segments(kind, text, locale: locale)
  end

  # The unit's grammatical gender (rhoella#250).
  def self.unit_gender(unit, locale = "en-US", form: "long")
    return Native.unit_gender(unit, locale, form: form) if Native.active?

    Cldr.unit_gender(unit, locale, form: form)
  end

  # The case-qualified unit pattern for a count (rhoella#250).
  def self.unit_grammatical_pattern(unit, count:, locale: "en-US", form: "long", grammatical_case:)
    if Native.active?
      return Native.unit_grammatical_pattern(unit, count, locale, form: form,
                                                               grammatical_case: grammatical_case)
    end

    Cldr.unit_grammatical_pattern(unit, count: count, locale: locale, form: form,
                                        grammatical_case: grammatical_case)
  end

  # The derived emoji annotation record for one emoji (rhoella#251).
  def self.emoji_derived_annotation(emoji, locale = "en-US")
    return Native.emoji_derived_annotation(emoji, locale) if Native.active?

    Cldr.emoji_derived_annotation(emoji, locale)
  end

  # The derived emoji annotation map for a locale (rhoella#251).
  def self.emoji_derived_annotations(locale = "en-US")
    return Native.emoji_derived_annotations(locale) if Native.active?

    Cldr.emoji_derived_annotations(locale)
  end

  # The emoji annotation record for one emoji (rhoella#239):
  # {"default" => [keywords…], "tts" => [name]} — the locale's own
  # annotation map first, then its parent subtag maps (en-AU → en);
  # nil when no candidate carries the key.
  def self.emoji_annotation(emoji, locale = "en-US")
    return Native.emoji_annotation(emoji, locale) if Native.active?

    Cldr.emoji_annotation(emoji, locale)
  end

  # The emoji annotation map for a locale (rhoella#239): through the
  # subtag ladder; nil for a locale the package lacks.
  def self.emoji_annotations(locale = "en-US")
    return Native.emoji_annotations(locale) if Native.active?

    Cldr.emoji_annotations(locale)
  end

  # The locale layout facts (rhoella#259): character_order
  # (left-to-right / right-to-left) and line_order (top-to-bottom),
  # through the subtag ladder; nil for a locale the package lacks.
  def self.locale_layout(locale = "en-US")
    return Native.locale_layout(locale) if Native.active?

    Cldr.locale_layout(locale)
  end

  # The context transforms for a locale (rhoella#256): the
  # usage → context → transform map; {} for a locale whose ladder
  # declares none; nil for a locale the package lacks.
  def self.context_transforms(locale = "en-US")
    return Native.context_transforms(locale) if Native.active?

    Cldr.context_transforms(locale)
  end

  # One context transform (rhoella#256): the transform for a usage in a
  # context ("stand_alone" / "ui_list_or_menu"); nil when unlisted.
  def self.context_transform(locale, usage, context)
    return Native.context_transform(locale, usage, context) if Native.active?

    Cldr.context_transform(locale, usage, context)
  end

  # The character labels for a locale (rhoella#257): the
  # {"labels" => …, "patterns" => …} record; nil unknown locale.
  def self.character_labels(locale = "en-US")
    return Native.character_labels(locale) if Native.active?

    Cldr.character_labels(locale)
  end

  # One character label for a locale (rhoella#257); nil unknown key.
  def self.character_label(locale, key)
    return Native.character_label(locale, key) if Native.active?

    Cldr.character_label(locale, key)
  end

  # One character-label pattern for a locale (rhoella#257); nil unknown.
  def self.character_label_pattern(locale, key)
    return Native.character_label_pattern(locale, key) if Native.active?

    Cldr.character_label_pattern(locale, key)
  end

  # The typographic names for a locale (rhoella#258): the axis_names /
  # style_names / feature_names record; nil unknown locale.
  def self.typographic_names(locale = "en-US")
    return Native.typographic_names(locale) if Native.active?

    Cldr.typographic_names(locale)
  end

  # One typographic name for a locale (rhoella#258): an axis, style or
  # feature code; nil unknown code.
  def self.typographic_name(locale, code)
    return Native.typographic_name(locale, code) if Native.active?

    Cldr.typographic_name(locale, code)
  end

  # The exemplar character sets for a locale (rhoella#255): the
  # characters record; nil unknown locale.
  def self.exemplar_characters(locale = "en-US")
    return Native.exemplar_characters(locale) if Native.active?

    Cldr.exemplar_characters(locale)
  end

  # The compact decimal patterns for a locale (rhoella#254): the
  # short/long magnitude maps; nil unknown locale.
  def self.compact_decimal_formats(locale = "en-US")
    return Native.compact_decimal_formats(locale) if Native.active?

    Cldr.compact_decimal_formats(locale)
  end

  # One compact decimal pattern (rhoella#254); nil unknown.
  def self.compact_decimal_pattern(locale, magnitude, count: "other", style: "short")
    if Native.active?
      return Native.compact_decimal_pattern(locale, magnitude, count: count, style: style)
    end

    Cldr.compact_decimal_pattern(locale, magnitude, count: count, style: style)
  end

  # The currency spacing rules for a locale (rhoella#260); nil unknown.
  def self.currency_spacing(locale = "en-US")
    return Native.currency_spacing(locale) if Native.active?

    Cldr.currency_spacing(locale)
  end

  # The per-numbering-system symbol record for a locale (rhoella#262);
  # nil unknown.
  def self.number_symbols_for(locale, numbering_system = "latn")
    return Native.number_symbols_for(locale, numbering_system) if Native.active?

    Cldr.number_symbols_for(locale, numbering_system)
  end

  # The CLDR regional-grouping scope table (rhoella#261): the ordered
  # rgPath declarations; frozen.
  def self.rg_scope
    return Native.rg_scope if Native.active?

    Cldr.rg_scope
  end

  # Join already-localized items with the locale's baked listPattern
  # (the host localizes; rhoella only joins).
  def self.list(items, locale: "en-US", conj: "and", style: "standard")
    return Native.list(items, locale, conj: conj, style: style) if Native.active?

    Cldr.list(items, locale: locale, conj: conj, style: style)
  end

  # The number-symbol record for a locale (rhoella#25): decimal/group/
  # plus/minus/percent signs, minimumGroupingDigits and the decimal
  # pattern — the per-locale symbol set number formatting needs (the
  # plurimath surface). nil for locales the package lacks; CldrError
  # when no package is installed.
  def self.number_symbols(locale)
    return Native.number_symbols(locale) if Native.active?

    Cldr.number_symbols(locale)
  end

  # The number config for a locale (rhoella#35): the symbol record
  # plus "patterns" (the decimal pattern) and "grouping" (primary /
  # secondary sizes read off it) with minimumGroupingDigits as an
  # Integer — the l10n config the number renderer (plurimath)
  # consumes. nil for locales the package lacks; CldrError when no
  # package is installed.
  def self.number_format(locale)
    return Native.number_format(locale) if Native.active?

    Cldr.number_format(locale)
  end

  # The remaining number config for a locale (rhoella/rhoella#436): the
  # scientific format pattern, the rational (fraction) patterns and the
  # misc patterns (approximately / atLeast / atMost / range) — beside
  # the decimal/percent/currency patterns of number_format. nil for a
  # locale the package lacks.
  def self.number_patterns(locale = "en-US")
    return Native.number_patterns(locale) if Native.active?

    Cldr.number_patterns(locale)
  end

  # --- The adjacent-use-case surfaces (rhoella/rhoella#495) --------------

  # Locale-aware Unicode 18.0.0 case mapping (rhoella/rhoella#496):
  # `Rhoella.case_map(text, "upper", locale: "tr")` — type is upper,
  # lower, title or fold (strings or symbols); the locale's language
  # subtag selects the SpecialCasing language entries (tr, az, lt).
  # The full mappings come from the sealed casing.json tables (simple
  # mappings, unconditional and conditional SpecialCasing entries, full
  # case folding) and the conditional rules read the sealed Unicode
  # properties; no host upcase/lowercase is consulted. An unknown type
  # raises ArgumentError.
  def self.case_map(text, type, locale: nil)
    CaseMap.apply(text, type, locale: locale)
  end

  # Catalog QA (rhoella/rhoella#497): compare an FTL translation catalog
  # with its source — parser diagnostics of both sides, missing and
  # extra messages and attributes, missing and extra variables and
  # terms, plural arms missing for the target locale's CLDR categories,
  # values identical to the source. Returns the deterministic finding
  # list (Records with code, entry, attribute, detail, side). See
  # docs/catalog-qa.md.
  def self.qa_catalog(source_text, target_text, source_locale: nil, target_locale: nil)
    Catalog.qa_catalog(source_text, target_text,
                       source_locale: source_locale, target_locale: target_locale)
  end

  # Catalog diff (rhoella/rhoella#497): the deterministic change records
  # between two FTL catalog versions — added and removed entries, and
  # per entry the value and attribute changes and the variable, term and
  # plural-arm differences. See docs/catalog-qa.md.
  def self.diff_catalog(old_text, new_text)
    Catalog.diff_catalog(old_text, new_text)
  end

  # Pseudo-localization (rhoella/rhoella#497): map the ASCII letters of
  # text to their accented counterparts (the fixed map of
  # Rhoella::Catalog::PSEUDO_MAP); everything else is unchanged.
  def self.pseudo_localize(text)
    Catalog.pseudo_localize(text)
  end

  # The CLDR supplementary register (rhoella/rhoella#498): plain code
  # lookups over the sealed supplement artifacts — the canonical CLDR
  # code or nil (no ladder, no fallback).

  # The script metadata record for a script code (Latn): rank, age,
  # sample_char, id_usage, rtl, lb_letters, has_case, shaping_req, ime,
  # density, origin_country, likely_language.
  def self.script_metadata(script)
    Cldr.script_metadata(script)
  end

  # The territory info record for a territory code (DE): population,
  # gdp, literacy_percent and the per-language records.
  def self.territory_info(territory)
    Cldr.territory_info(territory)
  end

  # The primary IANA time zone of a territory, or nil.
  def self.primary_zone(territory)
    Cldr.primary_zone(territory)
  end

  # The calendar data record for a calendar id (gregorian): calendar
  # system, inherited eras and the eras array.
  def self.calendar_data(calendar)
    Cldr.calendar_data(calendar)
  end

  # The territory or currency code mappings record (AD, ALL), or nil.
  def self.code_mappings(code)
    Cldr.code_mappings(code)
  end

  # The member languages and subgroups of a language group (gem), or nil.
  def self.language_group(group)
    Cldr.language_group(group)
  end

  # The language groups a language code belongs to (en → ["gmw"]), or nil.
  def self.language_groups(language)
    Cldr.language_groups(language)
  end

  # The punctuation profile for a locale (rhoella#90): the construct-typed
  # l10n config — marks, terminator placement, nesting by content,
  # boundary-class spacing — deep-frozen. `variant:` selects one of the
  # locale's traditions (`Rhoella.punctuation("ja", variant: :koumbun)`);
  # the default is the profile's own default variant. Raises
  # Rhoella::Punctuation::Error for a locale or variant the profiles lack,
  # naming what is available. Config only: the renderer realizes the text.
  def self.punctuation(locale, variant: nil, overrides: nil)
    Punctuation.profile(locale, variant: variant, overrides: overrides)
  end

  # MessageFormat 2 BESIDE the Fluent engine (rhoella/rhoella#269):
  # separate entry points, no change to the Fluent path.
  # `mf2_format(source, params = {}, locale: "en-US", functions: nil,
  # errors: nil, bidi_isolation: :default)` formats a message and
  # `mf2_format_parts(...)` returns its structured parts; `errors:`
  # collects the recoverable errors emitted (Rhoella::MF2::Issue). See
  # Rhoella::MF2 for the syntax, the default functions, the fallbacks
  # and the Default Bidi Strategy.
  def self.mf2_format(source, params = {}, locale: "en-US", functions: nil, errors: nil,
                      bidi_isolation: :default)
    MF2.format(source, params, locale: locale, functions: functions, errors: errors,
                                bidi_isolation: bidi_isolation)
  end

  def self.mf2_format_parts(source, params = {}, locale: "en-US", functions: nil, errors: nil,
                            bidi_isolation: :default)
    MF2.format_parts(source, params, locale: locale, functions: functions, errors: errors,
                                      bidi_isolation: bidi_isolation)
  end

  # Rhoella — a minimal Fluent (FTL) engine for Metanorma (Greek rhoia: the flow).
  #
  # Supported syntax (the Fluent subset Metanorma needs):
  # * messages: `id = pattern`, ids are [A-Za-z][A-Za-z0-9_-]*, terms are
  #   ids with a leading `-`; message attributes `id.attr = pattern`
  # * multiline patterns: continuation lines indented relative to the id
  #   line; the common indent is stripped and lines join with "\n"
  # * placeables: `{ $var }`, message references `{ id }`, member
  #   references `{ id.attr }`, term references `{ -term }` and
  #   `{ -term(key: $v) }`, function references `{ FN($v) }`, string
  #   literals `{"text"}`, number literals `{1.5}`, and selectors
  #   `{ $var -> [key] pattern ... *[other] pattern }` with exact
  #   string matching on the selector value and a mandatory default arm
  # * escapes in string literals: `\"`, `\\`, `\uXXXX` and `\UXXXXXX`;
  #   text has no escape sequences (backslash is literal), matching the
  #   Fluent grammar
  #
  # Fluent semantics preserved (per the upstream resolution fixtures):
  # a missing variable renders as {$name}; a reference to an unknown
  # message or attribute renders as its own literal {id} / {id.attr};
  # a function call resolves through the bundle's registry — the
  # default registry carries NUMBER, hosts register more with
  # Bundle#register, and an unregistered name renders {FN()} (name
  # only, per upstream); term parameters bind WITHOUT the outer
  # variables (only call arguments are visible inside a term); cyclic
  # references fall back to their source form and resolution
  # continues; the number of placeable resolutions per format is
  # bounded. Formats a raw pattern string directly: parses it as a
  # Fluent pattern and resolves it against the variable bag. The entry
  # point for hosts whose catalogs live outside FTL resources (e.g.
  # label vocabularies carrying message values).
  # Options (pass as a final hash): use_isolating (default FALSE —
  # this engine feeds normative publication, and isolation marks in
  # published output are display machinery; hosts that want fluent's
  # bidi isolation pass true), locale (default "en-US"). The options
  # hash keeps the vars bag a trailing literal — a kwargs signature
  # would route it to keywords on Ruby 3+.
  def self.format(pattern, vars = {}, messages = {}, options = {})
    if Native.active? && native_format_options?(options) && native_format_data?(pattern, vars, messages)
      return Native.format(pattern, vars, messages, options.fetch(:locale, "en-US"),
                           use_isolating: options.fetch(:use_isolating, false))
    end

    table = messages.transform_values do |value|
      [Parser.new(value).parse_elements(stop: nil), {}]
    end
    Formatter.new(table, vars, functions: Functions::DEFAULT.dup,
                  locale: options.fetch(:locale, "en-US"),
                  use_isolating: options.fetch(:use_isolating, false),
                  transform: options[:transform]).format_pattern(
      Parser.new(pattern).parse_elements(stop: nil), [])
  end

  # The Rust core's raw-pattern entry point formats with the default
  # registry and the en-US locale; any other option keeps the Ruby path.
  def self.native_format_options?(options)
    options.keys.all? { |key| %i[locale use_isolating].include?(key) }
  end

  # The binding takes UTF-8 strings and scalar variables: array
  # variables stay on the Ruby path, and so does a pattern or catalog
  # value carrying a RAW lone surrogate (the CESU-8 form — it cannot
  # cross the extension boundary as UTF-8). Surrogate ESCAPES are plain
  # ASCII text and cross fine: the core pairs a pair straddling two
  # adjacent literals (rhoella-rs#38, core 0.3.14 — the parse-error
  # message vectors pin the straddle cases through the native lane),
  # so they no longer keep a pattern off the native path.
  def self.native_format_data?(pattern, vars, messages)
    pattern.valid_encoding? &&
      messages.values.all? { |value| value.is_a?(String) && value.valid_encoding? } &&
      vars.values.all? { |value| value.is_a?(String) || value.is_a?(Numeric) }
  end
  private_class_method :native_format_options?, :native_format_data?

  class Bundle
    DEFAULT_LOCALES = ["en-US"].freeze
    # A construction-time error record (fluent-rs's FluentError set):
    # `type` is "Parser" (junk and degenerate entries, recorded as the
    # resource is added) or "Overriding" (a duplicate message or
    # function registration — the first definition wins).
    Error = Struct.new(:type, :desc, keyword_init: true)
    attr_reader :messages, :functions, :locales, :use_isolating, :errors

    # `use_isolating` defaults to FALSE. fluent.js and fluent-rs default
    # to true because they target display surfaces; this engine feeds
    # NORMATIVE publication (metanorma documents; kaleidl label
    # catalogs resolve through it), where U+2068/U+2069 marks in the
    # published artifact are wrong — and platform-independent output
    # must not silently change with engine defaults. The 0.1.3 release
    # shipped default-on and broke the downstream kaleidl golden
    # vectors; hosts that want fluent's bidi isolation pass true.
    def initialize(locales: DEFAULT_LOCALES.dup, functions: Functions::DEFAULT.dup,
                   use_isolating: false, transform: nil)
      @messages = {}
      @locales = locales
      @functions = functions
      @use_isolating = use_isolating
      @transform = transform
      @errors = []
    end

    # The bundle-level transform (fluent-rs's transform option): a
    # callable applied to the pattern's TEXT elements at format time —
    # never to string literals, number literals, variables, function
    # results or variant keys. Hosts use it for languages whose display
    # casing differs from the stored form.

    # Register a function callable. Registered functions participate in
    # call expressions `{ FN($x, opt: "v") }`: the callable receives the
    # rendered positional arguments and named options (strings), and
    # returns the rendered string. Argument errors raise FunctionError
    # (rendered as the `FN()` fallback); the registry is per-bundle.
    # A duplicate registration records an Overriding error and keeps
    # the first definition (fluent-rs semantics).
    def register(name, callable)
      if @functions.key?(name)
        @errors << Error.new(type: "Overriding", desc: "function #{name} is already registered")
      else
        @functions[name] = callable
      end
      self
    end

    # A duplicate message id records an Overriding error and keeps the
    # first definition (fluent-rs semantics — the allowOverrides=false
    # default); parser junk and degenerate entries record Parser errors.
    def add_resource(source)
      Parser.parse(source, errors: @errors).each do |message|
        if @messages.key?(message.id)
          @errors << Error.new(type: "Overriding",
                               desc: "message #{message.id} is already defined")
        else
          @messages[message.id] = message
        end
      end
      self
    end

    # Whether a PUBLIC message is present (fluent-rs's has_message):
    # terms never are, and an entry counts only when it carries a
    # parsed value or at least one attribute with a parsed value —
    # junk and the degenerate no-value shapes are not messages.
    def has_message?(id)
      return false if id.start_with?("-")

      message = @messages[id]
      return false unless message
      return true if message.pattern && !message.pattern.empty?

      message.attributes.values.any? { |pattern| pattern && !pattern.empty? }
    end

    def format(id, vars = {}, attribute = nil)
      message = @messages[id]
      raise ResolutionError, "unknown message #{id.inspect}" unless message

      pattern = attribute ? message.attributes[attribute] : message.pattern
      if attribute && pattern.nil?
        raise ResolutionError, "unknown attribute #{attribute.inspect} on #{id.inspect}"
      end
      # The null value ruling: a direct format of a message with no
      # value returns nil — fluent.js and fluent-rs semantics (the
      # ruling is recorded beside the divergence note in
      # tools/run_behavior.rb). Unknown messages, unknown attributes
      # and resolution errors still raise.
      return nil if pattern.nil?

      stack = attribute ? [] : [id]
      Formatter.new(@messages, vars, functions: @functions, locale: @locales.first,
                                    use_isolating: @use_isolating, transform: @transform)
                .format_pattern(pattern, stack)
    end

    Message = Struct.new(:id, :pattern, :attributes, keyword_init: true)
  end

  # Fluent parser v3: spec-shaped line machine with junk recovery.
  #
  # Line terminators are CR, LF and CRLF. A message block is its id
  # line plus the lines that follow it: indented lines, blank lines
  # and — while the pattern has unbalanced braces — any line at all
  # (the placeable stays open across unindented lines). Lines whose
  # first character (after indent) begins a `.attr =` construct open a
  # message attribute section. The block ends at a comment or an id
  # line; an unindented non-blank line with balanced braces ends the
  # block and becomes Junk. Entries whose joined pattern fails to parse
  # become Junk; parsing continues.
  #
  # Placeable grammar per the Fluent spec: `{ $var }` (no calls on
  # variables), `{ id }` and `{ id.attr }`, `{ -term }` and
  # `{ -term.attr }` (term attrs in selectors), function references
  # `{ UPPERCASE(args) }` (lowercase callees with arguments are Junk),
  # string literals with \" \\ \uXXXX \UXXXXXX escapes, number
  # literals, and selectors over any of these expressions. Placeable
  # interiors skip newlines: a placeable may span lines.
  class Parser
    ID_LINE = /\A(-?[A-Za-z][A-Za-z0-9_-]*)[ \t]*=[ \t]?(.*)\z/.freeze
    ATTR_LINE = /\A\.([A-Za-z][A-Za-z0-9_-]*)[ \t]*=[ \t]?(.*)\z/.freeze
    COMMENT = /\A\#{1,3}/.freeze
    UPPERCASE = /\A[A-Z][A-Z0-9_-]*\z/.freeze

    class << self
      # `errors:` is an optional sink collecting Error records for junk
      # and degenerate entries — the bundle's construction-error list.
      def parse(source, errors: nil)
        lines = source.split(/\r\n|\r|\n/, -1)
        lines.pop if lines.last&.empty? && lines.size > 1
        messages = []
        block = nil
        lines.each_with_index do |line, i|
          if (match = ID_LINE.match(line))
            messages.concat(close_block(block, errors))
            block = Block.new(id: match[1], value: [match[2]], attrs: {})
            block.current = :value
          elsif COMMENT.match?(line) || (line.strip.empty? && block.nil?)
            messages.concat(close_block(block, errors))
            block = nil
          elsif line.strip.empty?
            next if block.nil?

            # Lookahead: the blank line is interior to the block when a
            # later line continues it (indented, or the pattern is
            # still unbalanced); otherwise the message ends here.
            j = i + 1
            j += 1 while j < lines.length && lines[j].strip.empty?
            nxt = lines[j]
            if nxt&.match?(/\A[ \t]/) || (nxt && unbalanced?(block))
              block.current_section << ""
            else
              messages.concat(close_block(block, errors))
              block = nil
            end
          elsif block && line =~ /\A[ \t]/ &&
                (attr = ATTR_LINE.match(line.strip))
            # An indented `.attr = value` line opens an attribute
            # section of the current message.
            block.attrs[attr[1]] = [attr[2]]
            block.current = attr[1]
          elsif block && (line =~ /\A[ \t]/ || unbalanced?(block))
            # Continuation: indented lines, and — while the pattern has
            # unbalanced braces — unindented lines too (a placeable
            # stays open across them).
            block.current_section << line
          elsif block
            # An unindented, brace-balanced line ends the block; the
            # line itself is junk outside any message.
            messages.concat(close_block(block, errors))
            record_error(errors, "Parser", "junk line #{line.inspect}")
            block = nil
          else
            # Junk outside any message: consumed, parsing continues.
            record_error(errors, "Parser", "junk line #{line.inspect}")
          end
        end
        messages.concat(close_block(block, errors))
        messages.compact
      end

      def record_error(errors, type, desc)
        errors&.push(Bundle::Error.new(type: type, desc: desc))
      end

      # A block closes into a Message; junk (a value that fails to
      # parse) drops the entry, a broken ATTRIBUTE drops just that
      # attribute (upstream handles partial messages), and the
      # degenerate shapes upstream rejects are kept but recorded.
      def close_block(block, errors)
        return [] if block.nil?

        [build(block, errors)].compact
      end

      def build(block, errors)
        pattern = parse_section(block.value)
        # An attributes-only message has no value (upstream NoValue).
        pattern = nil if block.value.all? { |l| l.strip.empty? }
        attributes = {}
        block.attrs.each do |name, lines|
          begin
            attributes[name] = parse_section(lines)
          rescue Rhoella::Error
            record_error(errors, "Parser",
                         "broken attribute .#{name} on #{block.id}")
          end
        end
        if pattern.nil? && attributes.empty?
          record_error(errors, "Parser", "no value on #{block.id}")
        elsif attributes.values.any?(&:empty?)
          record_error(errors, "Parser", "no attribute value on #{block.id}")
        end
        Bundle::Message.new(id: block.id, pattern: pattern, attributes: attributes)
      rescue Rhoella::Error
        record_error(errors, "Parser", "broken value on #{block.id}")
        nil
      end

      def parse_section(lines)
        prefix = lines.reject(&:empty?)
          .map { |l| l[/\A[ \t]+/, 0]&.length || 0 }.min || 0
        stripped = lines.map { |l| l[prefix..] || "" }
        stripped.shift while stripped.first&.strip&.empty? && stripped.size > 1
        new(stripped.join("\n")).parse_elements(stop: nil)
      end

      def unbalanced?(block)
        raw = (block.value + block.attrs.values.flatten).join("\n")
        open = 0
        in_string = false
        raw.each_char do |ch|
          if in_string
            in_string = false if ch == '"'
          elsif ch == '"'
            in_string = true
          elsif ch == "{"
            open += 1
          elsif ch == "}"
            open -= 1
          end
        end
        open.positive?
      end
    end

    class Block
      attr_accessor :id, :value, :attrs, :current

      def initialize(id:, value:, attrs:)
        @id = id
        @value = value
        @attrs = attrs
        @current = :value
      end

      def current_section
        @current == :value ? @value : @attrs[@current]
      end
    end

    def initialize(raw)
      @raw = raw
      @pos = 0
    end

    # Static analysis: the message and term ids this pattern references
    # (message ids bare, term ids with their leading dash, member
    # attributes stripped), including selectors. Strict hosts walk this
    # against their catalog to fail loudly on unknown references — the
    # engine itself renders unknown references softly, per the upstream
    # fallback fixtures.
    def references
      refs = []
      walk_references = lambda do |elements|
        elements.each do |element|
          case element[0]
          when :message_ref then refs << element[1]
          when :message_attr, :term_attr then refs << element[1]
          when :term_ref then refs << element[1]
          when :select
            walk_references.call([element[1]])
            element[2].each { |(_, arm_elements)| walk_references.call(arm_elements) }
            walk_references.call(element[3])
          end
        end
      end
      walk_references.call(parse_elements(stop: nil))
      refs.uniq
    end

    def parse_elements(stop:)
      elements = []
      buffer = +""
      until @pos >= @raw.length
        if stop == :arm
          scan = @pos
          scan += 1 while @raw[scan] =~ /[ \t\n]/
          if @raw[scan] == "*" || @raw[scan] == "[" || @raw[scan] == "}"
            @pos = scan
            break
          end
        end
        char = @raw[@pos]
        if char == "{"
          flush(buffer, elements)
          buffer = +""
          @pos += 1
          elements << parse_placeable(stop)
        else
          buffer << char
          @pos += 1
        end
      end
      flush(buffer, elements)
      merged = merge_adjacent_text(elements)
      merged
    end

    # Adjacent literal text — including two adjacent string literals
    # each carrying half of a UTF-16 surrogate pair — concatenates.
    # Returns the merged element list (parse_elements' return value).
    def merge_adjacent_text(elements)
      merged = []
      units = nil
      spans = nil
      flush_run = lambda do
        return unless units
        decoded, map = decode_with_map(units)
        if spans.nil? || spans.length == 1 && !spans[0][2]
          merged << [:text, decoded]                      # pure text: untagged
        elsif spans.length == 1 && spans[0][2]
          merged << [:text, decoded, [[0, decoded.length, true]]]  # pure literal
        else
          char_spans = spans.map do |(u_start, u_len, literal)|
            d_start = map[u_start]
            d_end = map[u_start + u_len - 1] + 1
            [d_start, d_end - d_start, literal]
          end
          merged << [:text, decoded, char_spans]          # mixed run
        end
        units = nil
        spans = nil
      end
      elements.each do |element|
        case element[0]
        when :text
          # A zero-length element contributes no units and no span —
          # its span arithmetic has no index (rhoella/rhoella#264: an
          # empty string literal `{ "" }` beside text).
          next if element[1].empty?

          units ||= []
          spans ||= []
          start = units.length
          element[1].each_char { |c| units << c.ord }
          spans << [start, units.length - start, false]
        when :units
          next if element[1].empty?

          units ||= []
          spans ||= []
          start = units.length
          units.concat(element[1])
          spans << [start, element[1].length, true]       # a string-literal segment
        else
          flush_run.call
          merged << element
        end
      end
      flush_run.call
      merged
    end

    # The decode discipline with a unit→char index map: the merged text
    # run's literal spans are recorded in unit space, and the transform
    # needs them in decoded-char space (a surrogate pair may recombine
    # across a text↔literal boundary — the pair belongs to the span it
    # starts in).
    def decode_with_map(units)
      out = +""
      map = []
      i = 0
      while i < units.length
        code = units[i]
        if code.between?(0xD800, 0xDBFF) && units[i + 1] &&
           units[i + 1].between?(0xDC00, 0xDFFF)
          out << (0x10000 + ((code - 0xD800) << 10) +
                  (units[i + 1] - 0xDC00)).chr(Encoding::UTF_8)
          map[i] = map[i + 1] = out.length - 1
          i += 2
        elsif code.between?(0xD800, 0xDFFF) || code > 0x10FFFF
          out << "\u{FFFD}"
          map[i] = out.length - 1
          i += 1
        else
          out << code.chr(Encoding::UTF_8)
          map[i] = out.length - 1
          i += 1
        end
      end
      [out, map]
    end

    def self.decode_units(units)
      out = +""
      i = 0
      while i < units.length
        code = units[i]
        if code.between?(0xD800, 0xDBFF) && units[i + 1] &&
           units[i + 1].between?(0xDC00, 0xDFFF)
          out << (0x10000 + ((code - 0xD800) << 10) +
                  (units[i + 1] - 0xDC00)).chr(Encoding::UTF_8)
          i += 2
        elsif code.between?(0xD800, 0xDFFF) || code > 0x10FFFF
          # Lone surrogates and out-of-range code points decode to
          # U+FFFD (a raw \U escape can exceed the Unicode range).
          out << "\u{FFFD}"
          i += 1
        else
          out << code.chr(Encoding::UTF_8)
          i += 1
        end
      end
      out
    end

    private

    def flush(buffer, elements)
      elements << [:text, buffer] unless buffer.empty?
    end

    def skip_placeable_spaces
      @pos += 1 while @raw[@pos] =~ /[ \t\n]/
    end

    # Placeable := "{" Expression "}"
    def parse_placeable(stop)
      skip_placeable_spaces
      if @raw[@pos] == "{"
        @pos += 1
        inner = parse_placeable(stop)
        skip_placeable_spaces
        expect!("}")
        return inner
      end
      if @raw[@pos] == '"'
        element = parse_string_literal(skip_close: true)
        skip_placeable_spaces
        if @raw[@pos, 2] == "->"
          @pos += 2
          return parse_select(element, stop)
        end
        expect!("}")
        return element
      end
      if @raw[@pos] =~ /[0-9-]/ && @raw[@pos..] =~ /\A-?[0-9]+(\.[0-9]+)?/
        match = /\A(-?[0-9]+(?:\.[0-9]+)?)/.match(@raw[@pos..])
        @pos += match[0].length
        element = [:text, match[1]]
        skip_placeable_spaces
        if @raw[@pos, 2] == "->"
          @pos += 2
          return parse_select(element, stop)
        end
        expect!("}")
        return element
      end
      if @raw[@pos] == "$"
        @pos += 1
        name = ident!
        skip_placeable_spaces
        if @raw[@pos, 2] == "->"
          @pos += 2
          return parse_select([:var, name], stop)
        end
        expect!("}")
        [:var, name]
      elsif (m = /\A([A-Za-z-][A-Za-z0-9_-]*)/.match(@raw[@pos..]))
        name = m[1]
        @pos += name.length
        parse_reference(name, stop)
      else
        raise ParseError, "unsupported placeable at #{context}"
      end
    end

    # Reference expressions: message `{ id }`, member `{ id.attr }`,
    # term `{ -term }` / `{ -term.attr }` (attributes only as
    # selectors), functions `{ FN(...) }` (uppercase callee; any callee
    # with parentheses and a lowercase/message/term-attr shape is Junk
    # per the grammar), with optional call arguments on terms and
    # functions.
    def parse_reference(name, stop)
      attribute = nil
      if @raw[@pos] == "."
        @pos += 1
        attribute = ident!
      end
      skip_placeable_spaces
      has_call = @raw[@pos] == "("
      if name.start_with?("-")
        # Term attributes may carry call arguments (upstream:
        # {-ship.gender(style: "chicago") -> ...}); term values may not
        # be selectors.
        args = has_call ? parse_call_arguments : nil
        skip_placeable_spaces
        if @raw[@pos, 2] == "->"
          raise ParseError, "term value may not be a selector" unless attribute

          @pos += 2
          return parse_select([:term_attr, name, attribute, args], stop)
        end
        expect!("}")
        return attribute ? [:term_attr, name, attribute, args] : [:term_ref, name, args]
      elsif UPPERCASE.match?(name)
        unless has_call
          raise ParseError, "function reference requires call arguments"
        end
        args = parse_call_arguments
        skip_placeable_spaces
        if @raw[@pos, 2] == "->"
          @pos += 2
          return parse_select([:func_ref, name, args], stop)
        end
        expect!("}")
        return [:func_ref, name, args]
      else
        # Message callees are Junk per the grammar.
        raise ParseError, "message is not callable" if has_call
        raise ParseError, "message attribute is not callable" if has_call && attribute

        skip_placeable_spaces
        if @raw[@pos, 2] == "->"
          @pos += 2
          element = attribute ? [:message_attr, name, attribute] : [:message_ref, name]
          return parse_select(element, stop)
        end
        expect!("}")
        return attribute ? [:message_attr, name, attribute] : [:message_ref, name]
      end
    end

    # CallArguments := "(" (positional | named)* ")"
    # Returns { named: {name => element}, positional: [elements] }.
    def parse_call_arguments
      expect!("(")
      named = {}
      positional = []
      loop do
        skip_placeable_spaces
        break if @raw[@pos] == ")"

        if (m = /\A([A-Za-z][A-Za-z0-9_-]*)[ \t]*:[ \t]*/.match(@raw[@pos..]))
          @pos += m[0].length
          named[m[1]] = parse_arg_expression
        else
          positional << parse_arg_expression
        end
        skip_placeable_spaces
        if @raw[@pos] == ","
          @pos += 1
        elsif @raw[@pos] != ")"
          raise ParseError, "expected , or ) in call arguments at #{context}"
        end
      end
      expect!(")")
      { named: named, positional: positional }
    end

    # Argument values: string/number literals, variables and
    # references — parsed to the same element shape as placeables.
    def parse_arg_expression
      skip_placeable_spaces
      if @raw[@pos] == '"'
        return parse_string_literal(skip_close: true)
      end
      if @raw[@pos] =~ /[0-9-]/ && @raw[@pos..] =~ /\A-?[0-9]+(\.[0-9]+)?/
        match = /\A(-?[0-9]+(?:\.[0-9]+)?)/.match(@raw[@pos..])
        @pos += match[0].length
        return [:text, match[1]]
      end
      if @raw[@pos] == "$"
        @pos += 1
        [:var, ident!]
      elsif (m = /\A[A-Za-z-][A-Za-z0-9_-]*/.match(@raw[@pos..]))
        @pos += m[0].length
        # Function calls nest in arguments ({ IDENTITY(IDENTITY(1)) });
        # member references resolve ({ IDENTITY(foo.attr) }); a
        # lowercase callee with parentheses stays Junk via the caller.
        if UPPERCASE.match?(m[0]) && @raw[@pos] == "("
          [:func_ref, m[0], parse_call_arguments]
        elsif @raw[@pos] == "."
          @pos += 1
          [:message_attr, m[0], ident!]
        else
          [:message_ref, m[0]]
        end
      else
        raise ParseError, "unsupported argument at #{context}"
      end
    end

    # String literals decode as UTF-16 code units — Fluent semantics:
    # a surrogate pair may straddle two adjacent string literals
    # ({"\uD83D"}{"\uDE02"} is the astral emoji), so the literal keeps
    # its units and adjacent text merges below. Escapes: \" \\ \uXXXX
    # and \UXXXXXX (six hex digits).
    def parse_string_literal(skip_close: false)
      @pos += 1 # opening quote
      units = []
      loop do
        raise ParseError, "unterminated string literal" if @pos >= @raw.length

        char = @raw[@pos]
        if char == '"'
          @pos += 1
          break
        elsif char == "\\"
          esc = @raw[@pos + 1]
          if esc == "u"
            hex = @raw[@pos + 2, 4]
            raise ParseError, "bad unicode escape" unless hex =~ /\A[0-9A-Fa-f]{4}\z/
            units << hex.to_i(16)
            @pos += 6
          elsif esc == "U"
            hex = @raw[@pos + 2, 6]
            raise ParseError, "bad unicode escape" unless hex =~ /\A[0-9A-Fa-f]{6}\z/
            units << hex.to_i(16)
            @pos += 8
          elsif @raw[@pos + 1] && "{}\\\"".include?(esc)
            units << esc.ord
            @pos += 2
          else
            raise ParseError, "bad escape in string literal"
          end
        else
          units << char.ord
          @pos += 1
        end
      end
      skip_placeable_spaces
      expect!("}") unless skip_close
      [:units, units]
    end

    # SelectExpression := expression "->" variants; the default arm is
    # mandatory. Variant keys are matched as raw strings.
    def parse_select(selector, _stop)
      skip_placeable_spaces
      variants = []
      default = nil
      loop do
        skip_placeable_spaces
        default_arm = @raw[@pos] == "*"
        @pos += 1 if default_arm
        unless @raw[@pos] == "["
          raise ParseError, "selector arm expected at #{context}"
        end
        @pos += 1
        close = @raw.index("]", @pos) || raise(ParseError, "unclosed arm key")
        key = @raw[@pos...close].strip
        @pos = close + 1
        skip_placeable_spaces
        elements = parse_elements(stop: :arm)
        variants << [key, elements]
        default = elements if default_arm
        skip_placeable_spaces
        if @raw[@pos] == "}"
          @pos += 1
          break
        end
      end
      raise ParseError, "selector without default arm" if default.nil?

      [:select, selector, variants, default]
    end

    def ident!
      unless (m = /\A[A-Za-z-][A-Za-z0-9_-]*/.match(@raw[@pos..]))
        raise ParseError, "identifier expected at #{context}"
      end
      @pos += m[0].length
      m[0]
    end

    def expect!(char)
      raise ParseError, "expected #{char.inspect} at #{context}" unless @raw[@pos] == char

      @pos += 1
    end

    def context
      @raw[[@pos - 10, 0].max, 20].inspect
    end
  end

  # `messages` maps message ids to Bundle::Message-like pairs
  # [pattern_elements, {attr => elements}]; `Bundle.format` provides
  # its own resources to it, and `Rhoella.format` wraps ad-hoc
  # catalog values in the same shape.
  # Budget bounds the number of placeable resolutions per top-level
  # format — the fluent-rs TooManyPlaceables defense (bomb.yaml).
  class Budget
    LIMIT = 1000

    def initialize
      @spent = 0
    end

    def spend
      @spent += 1
      raise ResolutionError, "too many placeables" if @spent > LIMIT
    end
  end

  class Formatter
    # fluent.js isolation (upstream isolating.yaml): a placeable is
    # wrapped in U+2068/U+2069 when useIsolating is on and the pattern
    # carries more than one element — message references included
    # (rhoella/rhoella#444) — except bare text (string literals ride
    # the text elements) and bare term references, which the upstream
    # Rust suites assert are never isolated.
    NOT_ISOLATED_ELEMENTS = %i[text units term_ref].freeze

    attr_reader :budget

    def initialize(messages, vars, budget = nil, functions: {}, locale: "en-US",
                   use_isolating: false, transform: nil)
      @messages = messages
      @vars = vars || {}
      @budget = budget || Budget.new
      @functions = functions
      @locale = locale
      @use_isolating = use_isolating
      @transform = transform
    end

    # The bundle's transform (fluent-rs's transform option): a callable
    # applied to the pattern's TEXT — never to string literals, numbers,
    # variables, function results or variant keys. A merged text run that
    # carries string-literal segments transforms only its text spans.
    def apply_transform(text, spans = nil)
      return @transform.call(text) if @transform && spans.nil?
      return text unless @transform

      out = +""
      pos = 0
      spans.each do |(start, length, literal)|
        out << text[pos...start] if start > pos
        slice = text[start, length]
        out << (literal ? slice : @transform.call(slice))
        pos = start + length
      end
      out << text[pos..] if pos < text.length
      out
    end

    def format_pattern(elements, stack)
      isolate = @use_isolating && elements.length > 1
      elements.map do |element|
        rendered = render_element(element, stack)
        next rendered if !isolate || NOT_ISOLATED_ELEMENTS.include?(element[0])

        "\u{2068}#{rendered}\u{2069}"
      end.join
    end

    private

    def render_element(element, stack)
      case element[0]
      when :text then apply_transform(element[1], element[2])
      when :units then decode_units(element[1])
      when :var then format_var(element[1])
      when :message_ref then format_ref(element[1], stack)
      when :message_attr then format_attr_ref(element[1], element[2], stack)
      when :term_ref then format_term(element[1], element[2], stack)
      when :term_attr then format_term_attr(element[1], element[2], element[3], stack)
      when :func_ref then format_function(element[1], element[2], stack)
      when :select then format_select(element, stack)
      end
    end

    def decode_units(units)
      Parser.decode_units(units)
    end

    def entry_pattern(entry)
      entry.is_a?(Bundle::Message) ? entry.pattern : entry[0]
    end

    def entry_attrs(entry)
      entry.is_a?(Bundle::Message) ? entry.attributes : entry[1]
    end

    def format_var(name)
      @budget.spend
      value = @vars[name]
      value.nil? ? "{$#{name}}" : variable_string(value)
    end

    # Fluent list variables: an array external argument renders as its
    # elements joined with ", " (fluent.js semantics) — the join
    # convention the LIST builtin consumes.
    def variable_string(value)
      value.is_a?(Array) ? value.map(&:to_s).join(", ") : value.to_s
    end

    def format_ref(id, stack)
      @budget.spend
      entry = @messages[id]
      return "{#{id}}" unless entry
      return "{#{id}}" if stack.include?(id)
      return "{#{id}}" if entry_pattern(entry).nil?

      format_pattern(entry_pattern(entry), stack + [id])
    end

    def format_attr_ref(id, attr, stack)
      @budget.spend
      entry = @messages[id]
      return "{#{id}.#{attr}}" unless entry

      cycle_key = "#{id}.#{attr}"
      return "{#{cycle_key}}" if stack.include?(cycle_key)

      elements = entry_attrs(entry)[attr]
      return "{#{cycle_key}}" unless elements

      format_pattern(elements, stack + [cycle_key])
    end

    def format_term(id, args, stack)
      @budget.spend
      entry = @messages[id]
      return "{#{id}}" unless entry
      return "{#{id}}" if stack.include?(id)
      return "{#{id}}" if entry_pattern(entry).nil?

      # Term parameters bind WITHOUT the outer variables: upstream
      # semantics — externals are not inherited into term resolution,
      # only the call arguments are visible inside.
      named = args ? args[:named] : {}
      bound = named.transform_values { |element| render_arg(element, stack) }
      Formatter.new(@messages, bound, @budget, functions: @functions, locale: @locale,
                    use_isolating: @use_isolating, transform: @transform)
        .format_pattern(entry_pattern(entry), stack + [id])
    end

    def format_term_attr(id, attr, args, stack)
      @budget.spend
      entry = @messages[id]
      return "{#{id}.#{attr}}" unless entry

      elements = entry_attrs(entry)[attr]
      cycle_key = "#{id}.#{attr}"
      return "{#{cycle_key}}" unless elements
      return "{#{cycle_key}}" if stack.include?(cycle_key)

      # Term-attribute parameters bind without outer variables, like
      # term references (upstream: {-ship.gender(style: "chicago")}).
      named = args ? args[:named] : {}
      bound = named.transform_values { |element| render_arg(element, stack) }
      Formatter.new(@messages, bound, @budget, functions: @functions, locale: @locale,
                    use_isolating: @use_isolating, transform: @transform)
        .format_pattern(elements, stack + [cycle_key])
    end

    # A function call resolves through the bundle's registry: an
    # unregistered name renders the unknown-function fallback `{FN()}`
    # (name only, per upstream); a registered callable receives the
    # rendered positional arguments and named options, and a
    # FunctionError renders the argument-error fallback `FN()` (no
    # braces, per upstream's arity fixture).
    def format_function(name, args, stack)
      callable = @functions[name]
      return "{#{name}()}" unless callable

      positional = args[:positional].map { |element| render_arg(element, stack) }
      named = args[:named].transform_values { |element| render_arg(element, stack) }
      callable.call(*positional, **named)
    rescue FunctionError
      "#{name}()"
    end

    # Select matching: exact string equality first; then — per Fluent —
    # a numeric selector value falls back to the CLDR plural category
    # for the bundle locale ([one]/[other]-style keys); the default arm
    # is mandatory and matches last.
    def format_select((_tag, selector, variants, default), stack)
      value = render_arg(selector, stack)
      arm = variants.find { |(key, _)| key == value }
      arm ||= plural_arm(variants, value)
      format_pattern(arm ? arm[1] : default, stack)
    end

    def plural_arm(variants, value)
      return unless value.match?(/\A-?\d+(?:\.\d+)?\z/)

      category = PluralRules.category(value, @locale)
      variants.find { |(key, _)| key == category }
    end

    def render_arg(element, stack)
      case element[0]
      when :var then format_var(element[1])
      when :text then element[1]
      when :message_ref
        @budget.spend
        id = element[1]
        entry = @messages[id]
        return "{#{id}}" unless entry

        # A cyclic reference — a message used as a select selector (or
        # call argument) that reaches the message being formatted — falls
        # back to its source form, as format_ref does; never recurse
        # without bound (fuzz find, 2027-01-01: `n = { n -> *[key] … }`).
        return "{#{id}}" if stack.include?(id)

        pattern = entry_pattern(entry)
        return "{#{id}}" if pattern.nil?

        format_pattern(pattern, stack + [id])
      else
        format_pattern([element], stack)
      end
    end
  end
end

module Rhoella
  # The locale-data surfaces return Rhoella::Record values (attribute
  # readers — record.first_day) instead of bare hashes: the wrap is
  # idempotent and leaves scalars and scalar arrays untouched.
  module RecordReturns
    Rhoella.singleton_methods(false).each do |name|
      # String-compiled bodies (not define_method Procs): a method defined
      # from an unshareable Proc cannot be called from a non-main Ractor.
      # Every public operation accepts an explicit `context:` — the call
      # runs under that Context (Context.with); the default is
      # Context.current.
      module_eval <<~RUBY, __FILE__, __LINE__ + 1
        def #{name}(*args, **kwargs, &block)
          context = kwargs.delete(:context)
          value = Context.with(context) { super(*args, **kwargs, &block) }
          Record.wrap(value)
        end
      RUBY
    end
  end
  singleton_class.prepend(RecordReturns)

  # Context architecture: resolve and publish the data directories as the
  # library loads in the main Ractor, so a worker Ractor spawned later
  # runs the public API with no setup or publish call. Best-effort — a
  # surface whose package does not resolve stays silent until a surface
  # call raises the install hint; a broken explicit path still raises
  # loudly on use.
  begin
    if Ractor.current == Ractor.main && !ENV["RHOELLA_NO_AUTOPUBLISH"]
      publish_ractor_state!
    end
  rescue StandardError
    nil
  end

end
