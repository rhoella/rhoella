# frozen_string_literal: true

require "digest"
require "json"

module Rhoella
  # The sealed CLDR data package loader and the RBNF evaluator: lazy,
  # checksum-verified loads of the baked locale data — spellout,
  # ordinals, calendar symbols, list patterns, plural rules.
  #
  # The engine ships CODE only. The data is the OPTIONAL rhoella-cldr
  # companion package (the owner's architecture decision, rhoella#24),
  # resolved in a fixed order: the explicit path (Rhoella::Cldr.data_path
  # =), the installed rhoella-cldr gem (lazy require — silently skipped
  # when absent), ENV["RHOELLA_CLDR_DATA"]; none found → CldrError with
  # the install hint, on first use. Only the locale surfaces read the
  # package (spellout/ordinals/list/plural categories/calendar symbols —
  # the numeric plural SELECT arm included); pattern resolution without
  # them never touches it. The monorepo's committed
  # vendor/cldr/ is the dev/test fixture — specs and CI point the loader
  # at it explicitly.
  module Cldr
    # The remedy named when no data source resolves.
    MISSING_PACKAGE_MESSAGE = "no CLDR data package found — install the rhoella-cldr gem " \
      "(or set RHOELLA_CLDR_DATA, or pass Rhoella::Cldr.data_path = ...)".freeze

    # The conjunction option name → the baked listPattern type.
    LIST_TYPES = { "and" => "standard", "or" => "or", "unit" => "unit" }.freeze
    LIST_STYLES = %w[standard short narrow].freeze

    # The calendar ids the package bakes (rhoella/rhoella#169):
    # gregorian plus the sixteen non-gregorian CLDR calendars.
    CALENDARS = %w[
      gregorian buddhist chinese coptic dangi ethiopic ethiopic-amete-alem
      hebrew indian islamic islamic-civil islamic-rgsa islamic-tbla
      islamic-umalqura japanese persian roc
    ].freeze

    # The time-zone name vocabulary enums (rhoella/rhoella#184): the
    # CLDR width and kind axes the baked time-zones records carry.
    TIME_ZONE_WIDTHS = %w[long short].freeze
    TIME_ZONE_KINDS = %w[generic standard daylight].freeze

    # The day-period rule table kinds (rhoella/rhoella#199): the CLDR
    # dayPeriodRuleSet variants.
    DAY_PERIOD_TYPES = %w[format selection].freeze

    # The unit preference categories (rhoella/rhoella#202): the CLDR
    # unitPreferenceData category vocabulary.
    UNIT_PREFERENCE_CATEGORIES = %w[
      area concentration consumption duration energy force length mass mass-density
      power pressure speed temperature volume year-duration
    ].freeze

    # The likely-subtags minimization favor values (rhoella/rhoella#209):
    # TR35's Remove Likely Subtags — the default order (region first) or
    # the script-favoring order.
    MINIMIZE_FAVORS = %w[region script].freeze

    class << self
      # The explicit data-path seam (hosts/tests): point the loader at a
      # sealed package directory, bypassing the gem/ENV resolution.
      # Resets the resolved path and the derived caches (the per-dir
      # artifact caches survive — the seal is immutable), then resolves
      # and publishes the directory immediately — a worker Ractor
      # spawned after this call needs no publish step. A broken path
      # still raises loudly at the surface call.
      def data_path=(path)
        Data.main_only!("Rhoella::Cldr.data_path=")
        Data.set_explicit_path(:cldr, path)
        reset!
        Native.set_data_dir(path) if Native.available?
        begin
          resolved_package_dir
        rescue CldrError
          nil
        end
      end

      # Clear resolution and the caches derived from it (hosts/tests
      # manipulating ENV call this; data_path= does it internally): the
      # shared data layer drops this surface, the calling context forgets
      # its compiled state and copies.
      def reset!
        Data.drop(:cldr)
        Context.current.forget!(:cldr)
        nil
      end

      # The pinned CLDR release the package was baked from.
      def release
        manifest["cldr_release"]
      end

      # The locale set the package carries.
      def locales
        manifest["locales"]
      end

      # The plural rule table for a locale ({"one" => "i = 1 and v = 0",
      # …} in CLDR evaluation order), cardinal by default; nil when the
      # locale is not in the package (the caller falls back to "other").
      def plural_rules(locale, type: :cardinal)
        table = load_artifact("plural-rules.json")[type.to_s]
        return unless table

        table[resolve(locale, table.keys)]
      end

      # The plural category for a range (rhoella/rhoella#187): the TR35
      # plural-ranges table maps a <start, end> plural-category pair to
      # the category of the range ("1–2 days": one+other → other in en;
      # ru one+few → few). `start` and `stop` are each a NUMBER (the
      # category derives through the plural rules) or a category name.
      # A pair the table omits — or a locale the table does not carry —
      # falls to the TR35 default: the end category. Never nil; an
      # unknown category name is a loud CldrError.
      def plural_range(start, stop, locale = "en-US")
        start_category = count_category(start, locale)
        end_category = count_category(stop, locale)
        table = load_artifact("plural-ranges.json")["locales"]
        key = resolve(locale, table.keys)
        record = key && table[key]
        (record && record["#{start_category}+#{end_category}"]) || end_category
      end

      # The week vocabulary for a locale (rhoella/rhoella#190): the
      # resolved weekData record — region, first_day, min_days,
      # weekend_start, weekend_end and week_of_preference — from the
      # global week-data.json map through the locale ladder. nil for a
      # locale the package lacks.
      def week_data(locale = "en-US")
        table = load_artifact("week-data.json")["locales"]
        table[resolve(locale, table.keys)]
      end

      # The measurement vocabulary for a locale (rhoella/rhoella#212): the
      # territory's resolved record — region, measurement_system
      # (metric/US/UK), temperature_system (the temperature-category
      # override where CLDR gives one) and paper_size (A4/US-Letter) —
      # from the global measurement-data.json map through the locale
      # ladder. nil for a locale the package lacks.
      def measurement_data(locale = "en-US")
        table = load_artifact("measurement-data.json")["locales"]
        table[resolve(locale, table.keys)]
      end

      # The locale layout facts (rhoella/rhoella#259): the text
      # direction — character_order (left-to-right / right-to-left) and
      # line_order (top-to-bottom) — from the global layout.json map
      # through the locale ladder. nil for a locale the package lacks.
      def locale_layout(locale = "en-US")
        table = load_artifact("layout.json")["locales"]
        table[resolve(locale, table.keys)]
      end

      # The context transforms for a locale (rhoella/rhoella#256): the
      # usage → context → transform map (titlecase-firstword /
      # no-change) from the global context-transforms.json map through
      # the locale ladder. The 48 locales whose ladder carries no file
      # take the empty record {}; nil for a locale the package lacks.
      def context_transforms(locale = "en-US")
        table = load_artifact("context-transforms.json")["locales"]
        table[resolve(locale, table.keys)]
      end

      # One context transform (rhoella/rhoella#256): the transform for a
      # usage ("languages", "month_format_except_narrow", …) in a context
      # ("stand_alone" / "ui_list_or_menu"). nil when the locale or the
      # usage/context has no entry.
      def context_transform(locale, usage, context)
        transforms = context_transforms(locale)
        return unless transforms

        transforms.dig(usage.to_s, context.to_s)
      end

      # The character labels for a locale (rhoella/rhoella#257): the
      # {"labels" => …, "patterns" => …} record from the global
      # character-labels.json map through the locale ladder. nil for a
      # locale the package lacks.
      def character_labels(locale = "en-US")
        table = load_artifact("character-labels.json")["locales"]
        table[resolve(locale, table.keys)]
      end

      # One character label (rhoella/rhoella#257) from the locale's
      # labels map (e.g. "digits" → "digit"). nil for an unknown key or
      # locale.
      def character_label(locale, key)
        character_labels(locale)&.dig("labels", key.to_s)
      end

      # One character-label pattern (rhoella/rhoella#257) — the
      # characterLabelPatterns map ("all" → "{0} — all", "category_list"
      # → "{0}: {1}", "strokes_count_one" → "{0} stroke"). nil unknown.
      def character_label_pattern(locale, key)
        character_labels(locale)&.dig("patterns", key.to_s)
      end

      # The typographic names for a locale (rhoella/rhoella#258): the
      # {"axis_names" => …, "style_names" => …, "feature_names" => …}
      # record from the global typographic-names.json map through the
      # locale ladder. nil for a locale the package lacks.
      def typographic_names(locale = "en-US")
        table = load_artifact("typographic-names.json")["locales"]
        table[resolve(locale, table.keys)]
      end

      # One typographic name (rhoella/rhoella#258): an axis ("ital"), a
      # style ("ital-subtype-1") or a feature ("frac") code. nil unknown.
      def typographic_name(locale, code)
        names = typographic_names(locale)
        return unless names

        names["axis_names"][code.to_s] || names["style_names"][code.to_s] ||
          names["feature_names"][code.to_s]
      end

      # The exemplar character sets for a locale (rhoella/rhoella#255):
      # the characters record — exemplar_characters (main), auxiliary,
      # index, numbers, punctuation, … — from the global
      # exemplar-characters.json map through the locale ladder. nil for
      # a locale the package lacks.
      def exemplar_characters(locale = "en-US")
        table = load_artifact("exemplar-characters.json")["locales"]
        table[resolve(locale, table.keys)]
      end

      # The compact decimal patterns for a locale (rhoella/rhoella#254):
      # the short/long magnitude maps — {style => {magnitude => {count =>
      # pattern}}} — from the global compact-decimals.json map through the
      # locale ladder. nil for a locale the package lacks.
      def compact_decimal_formats(locale = "en-US")
        table = load_artifact("compact-decimals.json")["locales"]
        table[resolve(locale, table.keys)]
      end

      # One compact decimal pattern (rhoella/rhoella#254): the pattern for
      # a magnitude ("1000", "1000000", …), a count key (a plural
      # category — "one", "other", … — or CLDR's literal "1" exception:
      # fr long 1000 → "mille") and a style ("short" / "long"). The count
      # falls back to "other" where the magnitude has no entry for it;
      # nil for an unknown style, magnitude or locale.
      def compact_decimal_pattern(locale, magnitude, count: "other", style: "short")
        formats = compact_decimal_formats(locale)
        return unless formats

        table = formats[style.to_s]
        entry = table && table[magnitude.to_s]
        return unless entry

        entry[count.to_s] || entry["other"]
      end

      # The currency spacing rules for a locale (rhoella/rhoella#260): the
      # before_currency / after_currency records (currency_match,
      # surrounding_match, insert_between) from the global
      # currency-spacing.json map through the locale ladder. nil for a
      # locale the package lacks.
      def currency_spacing(locale = "en-US")
        table = load_artifact("currency-spacing.json")["locales"]
        table[resolve(locale, table.keys)]
      end

      # The per-numbering-system symbol record for a locale
      # (rhoella/rhoella#262): the symbols (decimal, group, plusSign,
      # minusSign, percentSign) and the decimal / percent / currency
      # standard patterns for a numbering system the locale carries
      # ("latn", plus "arab", "hanidec", … where CLDR gives them). nil
      # for an unknown system or locale.
      def number_symbols_for(locale, numbering_system = "latn")
        table = load_artifact("numbering-system-symbols.json")["locales"]
        record = table[resolve(locale, table.keys)]
        record && record[numbering_system.to_s]
      end

      # The CLDR regional-grouping scope table (rhoella/rhoella#261): the
      # ordered rgPath declarations from the CLDR repository's supplemental
      # rgScope.xml (an XML-only supplemental, not projected into
      # cldr-json) — the XPath paths of the region-grouped value arrays.
      def rg_scope
        load_artifact("rg-scope.json")["paths"]
      end

      # The currency fraction metadata for a code (rhoella/rhoella#193):
      # the resolved record — digits, rounding, cash_digits, cash_rounding
      # — from the global currency-fractions.json table. A code the table
      # does not list falls to the default record (TR35: a currency absent
      # from the fractions list takes the defaults); never nil.
      def currency_fraction(code)
        data = load_artifact("currency-fractions.json")
        data["fractions"][code.to_s] || data["default"]
      end

      # The calendar preference list for a locale (rhoella/rhoella#196):
      # the territory's ordered list of commonly used CLDR calendars
      # (region resolution: explicit region subtag → likelySubtags region
      # → 001), through the locale ladder. nil for a locale the package
      # lacks.
      def calendar_preference(locale = "en-US")
        table = load_artifact("calendar-preferences.json")["locales"]
        table[resolve(locale, table.keys)]
      end

      # The hour-cycle preference record for a locale (rhoella/rhoella#196):
      # {"preferred" => "h", "allowed" => ["h", "hb", "H", "hB"]} — the
      # hour cycle the 'j' skeleton symbol selects and the allowed tokens in
      # preference order (the 'C' selection order), through the locale
      # ladder. nil for a locale the package lacks.
      def time_data(locale = "en-US")
        table = load_artifact("time-data.json")["locales"]
        table[resolve(locale, table.keys)]
      end

      # The day-period rule tables for a locale (rhoella/rhoella#199): the
      # {"format" => {...}, "selection" => {...}} record from the global
      # day-period-rules.json map through the locale ladder. nil for a
      # locale the package lacks.
      def day_period_rules(locale = "en-US")
        table = load_artifact("day-period-rules.json")["locales"]
        table[resolve(locale, table.keys)]
      end

      # The day period for a time of day (rhoella/rhoella#199): a "HH:MM"
      # 24-hour time (00:00-23:59) mapped through the locale's rule table —
      # the fixed `at` points (noon, midnight) first, then the covering
      # `from`/`before` interval (midnight-spanning allowed); a locale with
      # no rule table (or an unknown locale) takes the TR35 fallback: am
      # before 12:00, pm from 12:00. `type` selects the format (default) or
      # selection table; an unknown type or a malformed time is a loud
      # CldrError.
      def day_period(time, locale = "en-US", type: :format)
        kind = day_period_type(type)
        minutes = day_period_minutes(time)
        table = day_period_rules(locale)&.fetch(kind)
        return minutes < 720 ? "am" : "pm" unless table

        table.each do |name, rule|
          return name if rule["at"] && day_period_minutes(rule["at"]) == minutes
        end
        table.each do |name, rule|
          next unless rule["from"]

          from = day_period_minutes(rule["from"])
          before = day_period_minutes(rule["before"], allow_24: true)
          hit = if before > from
                  minutes >= from && minutes < before
                else
                  minutes >= from || minutes < before
                end
          return name if hit
        end
        minutes < 720 ? "am" : "pm"
      end

      private def day_period_type(type)
        name = type.to_s
        unless DAY_PERIOD_TYPES.include?(name)
          raise CldrError, "unknown day period rule type #{name.inspect} (format, selection)"
        end
        name
      end

      private def day_period_minutes(time, allow_24: false)
        match = /\A(\d{2}):(\d{2})\z/.match(time.to_s)
        hour = match && match[1].to_i
        minute = match && match[2].to_i
        valid = match && minute <= 59 &&
                (hour <= 23 || (allow_24 && hour == 24 && minute.zero?))
        unless valid
          raise CldrError, "invalid time #{time.to_s.inspect} (HH:MM, 00:00-23:59)"
        end
        hour * 60 + minute
      end

      # The unit preference record for a locale (rhoella/rhoella#202): the
      # territory's resolved {category => {usage => ranked unit list}}
      # record from the global unit-preferences.json map through the locale
      # ladder. nil for a locale the package lacks.
      def unit_preferences(locale = "en-US")
        table = load_artifact("unit-preferences.json")["locales"]
        table[resolve(locale, table.keys)]
      end

      # The ranked unit preference list for a category and usage
      # (rhoella/rhoella#202): the locale's record for the category, its
      # usage entry — falling back through the TR35 usage truncation
      # (drop the last "-segment" until a usage is found, ending at
      # "default"). nil for a locale the package lacks; an unknown
      # category is a loud CldrError naming the categories.
      def unit_preference(category, locale = "en-US", usage: "default")
        name = category.to_s
        unless UNIT_PREFERENCE_CATEGORIES.include?(name)
          raise CldrError, "unknown unit category #{name.inspect} " \
                           "(#{UNIT_PREFERENCE_CATEGORIES.join(', ')})"
        end
        record = unit_preferences(locale)
        return unless record

        unit_preference_usage(record[name], usage.to_s)
      end

      private def unit_preference_usage(usages, usage)
        name = usage
        until name == "default"
          return usages[name] if usages.key?(name)

          dash = name.rindex("-")
          name = dash ? name[0...dash] : "default"
        end
        usages["default"]
      end

      # The CLDR parent of a locale (rhoella/rhoella#206): the explicit
      # parentLocale override when the package carries one (en-AU -> en-001,
      # pt-AO -> pt-PT, es-AR -> es-419, hi-Latn -> en-IN, zh-Hant -> und,
      # zh-Hant-MO -> zh-Hant-HK), else the nonlikelyScript rule — a
      # lang-script locale whose script is not the language's likely script
      # has the root parent und — else the default truncation (the last
      # subtag removed; a single-subtag locale's parent is und). Always a
      # string.
      def parent_locale(locale = "en-US")
        artifact = load_artifact("parent-locales.json")
        id = locale.to_s.tr("_", "-")
        parents = artifact["parent_locales"]
        return parents[id] if parents.key?(id)

        parts = id.split("-")
        script = parts[1]
        if parts.size == 2 && script.match?(/\A[A-Za-z]{4}\z/)
          likely = artifact["likely_scripts"][parts[0]]
          return artifact["nonlikely_script"] if likely && likely.downcase != script.downcase
        end
        return artifact["nonlikely_script"] if parts.size <= 1

        parts[0...-1].join("-")
      end

      # The collation-component parent of a locale (rhoella/rhoella#206):
      # CLDR's parentLocale overrides for collation data (yue -> zh-Hant,
      # yue-CN -> zh-Hans, ...). nil when the locale has no override.
      def collation_parent(locale = "en-US")
        table = load_artifact("parent-locales.json")["collations"]
        table[locale.to_s.tr("_", "-")]
      end

      # The CLDR likely subtags for a locale (rhoella/rhoella#209): TR35's
      # Add Likely Subtags — the most likely full lang-Script-Region form
      # (zh-TW -> zh-Hant-TW, und-Arab-AF -> fa-Arab-AF, en-ZZ ->
      # en-Latn-US, en-Latn-US -> itself). nil when no lookup entry
      # matches.
      def maximize_locale(locale = "en-US")
        table = load_artifact("likely-subtags.json")["likely_subtags"]
        maximize_locale_in(table, locale)
      end

      # The CLDR likely subtags minimized (rhoella/rhoella#209): TR35's
      # Remove Likely Subtags — the shortest trial (language, then
      # language-region, then language-script; favor: "script" flips the
      # last two) that maximizes back to the locale's maximum. An unknown
      # favor is loud; nil when the locale has no likely entry.
      def minimize_locale(locale = "en-US", favor: "region")
        name = favor.to_s
        unless MINIMIZE_FAVORS.include?(name)
          raise CldrError, "unknown minimize favor #{name.inspect} " \
                           "(#{MINIMIZE_FAVORS.join(', ')})"
        end
        table = load_artifact("likely-subtags.json")["likely_subtags"]
        maximum = maximize_locale_in(table, locale)
        return unless maximum

        language, script, region = maximum.split("-")
        trials = if name == "script"
                   [language, "#{language}-#{script}", "#{language}-#{region}"]
                 else
                   [language, "#{language}-#{region}", "#{language}-#{script}"]
                 end
        trials.find { |trial| maximize_locale_in(table, trial) == maximum } || maximum
      end

      private def maximize_locale_in(table, locale)
        language, script, region = parse_locale_id(locale)
        return if language.empty?
        return [language, script, region].join("-") if language != "und" && script && region

        keys = []
        keys << [language, script, region].join("-") if script && region
        keys << [language, script].join("-") if script
        keys << [language, region].join("-") if region
        keys << language
        match = keys.filter_map { |key| table[key] }.first
        return unless match

        m_language, m_script, m_region = match.split("-")
        [
          language == "und" ? m_language : language,
          script || m_script,
          region || m_region
        ].join("-")
      end

      private def parse_locale_id(locale)
        parts = locale.to_s.tr("_", "-").split("-")
        language = (parts[0] || "").downcase
        script = nil
        region = nil
        parts[1..].each do |part|
          if script.nil? && part.match?(/\A[A-Za-z]{4}\z/)
            script = part.capitalize
          elsif region.nil? && (part.match?(/\A[A-Za-z]{2}\z/) || part.match?(/\A[0-9]{3}\z/))
            region = part.upcase
          end
        end
        script = nil if script == "Zzzz"
        region = nil if region == "ZZ"
        [language, script, region]
      end

      # The canonicalized locale id (rhoella/rhoella#215): TR35 Annex C —
      # canonical syntax, the BCP47 legacy-rule replacement, the ordered
      # Alias Rules loop (iw -> he, sh -> sr-Latn, zh-guoyu -> zh, ...)
      # and the Territory Exception (a multi-replacement territory
      # resolves via the language's likely territory, else the first).
      # The plain language-script-region-variants id; extensions are out
      # of scope.
      def canonical_locale(locale = "en-US")
        canonical_locale_in(load_artifact("locale-aliases.json"), locale)
      end

      private def canonical_locale_in(artifact, locale)
        raw = locale.to_s.tr("_", "-")
        legacy = artifact["legacy"]
        hit = legacy[raw.downcase]
        return hit if hit

        fields = canonical_fields(raw)
        return raw if fields.nil?

        rules = artifact["rules"]
        likely = load_artifact("likely-subtags.json")["likely_subtags"]
        20.times do
          rule = rules.find { |candidate| canonical_rule_matches?(candidate, fields) }
          break unless rule

          canonical_apply_rule(rule, fields, likely)
        end
        canonical_id(fields)
      end

      private def canonical_fields(id)
        parts = id.split("-")
        return nil if parts.empty?

        language = nil
        script = nil
        region = nil
        variants = []
        index = 0
        if parts[0].casecmp?("root")
          language = parts[0]
          index = 1
        elsif parts[0].match?(/\A[A-Za-z]{4}\z/)
          index = 0
        else
          language = parts[0].downcase
          index = 1
        end
        parts[index..].each do |part|
          if script.nil? && part.match?(/\A[A-Za-z]{4}\z/)
            script = part.capitalize
          elsif region.nil? && (part.match?(/\A[A-Za-z]{2}\z/) || part.match?(/\A[0-9]{3}\z/))
            region = part.upcase
          else
            variants << part.downcase
          end
        end
        language = nil if language == "und"
        { "l" => language ? [language] : [], "s" => script ? [script] : [],
          "r" => region ? [region] : [], "v" => variants.uniq }
      end

      private def canonical_rule_matches?(rule, fields)
        %w[l s r v].all? { |field| (rule["type"][field] - fields[field]).empty? }
      end

      private def canonical_apply_rule(rule, fields, likely)
        type = rule["type"]
        repl = rule["repl"]
        %w[l s v].each do |field|
          if !type[field].empty?
            fields[field] = ((fields[field] - type[field]) + repl[field]).uniq
          elsif fields[field].empty? && !repl[field].empty?
            fields[field] = repl[field].dup
          end
        end
        candidates =
          if !type["r"].empty?
            ((fields["r"] - type["r"]) + repl["r"]).uniq
          elsif fields["r"].empty? && !repl["r"].empty?
            repl["r"].dup
          else
            fields["r"].dup
          end
        fields["r"] =
          if candidates.size > 1
            [territory_exception(candidates, fields, likely)]
          else
            candidates
          end
      end

      private def territory_exception(candidates, fields, likely)
        language = fields["l"].first
        return candidates.first unless language

        script = fields["s"].first
        key = script ? "#{language}-#{script}" : language
        resolved = likely[key] || likely[language]
        if resolved
          region = resolved.split("-")[2]
          return region if region && candidates.include?(region)
        end
        candidates.first
      end

      private def canonical_id(fields)
        parts = [fields["l"].first || "und"]
        parts << fields["s"].first if fields["s"].first
        parts << fields["r"].first if fields["r"].first
        parts.concat(fields["v"].sort)
        parts.join("-")
      end

      # The numbering-system registry record for a code (rhoella/rhoella#218):
      # {"type" => "numeric", "digits" => "0123456789"} for the numeric
      # systems, {"type" => "algorithmic", "rules" => "roman-upper"} for the
      # algorithmic ones — from the global numbering-systems.json registry.
      # nil for an unknown code.
      def numbering_system(code)
        load_artifact("numbering-systems.json")["systems"][code.to_s]
      end

      # The whole numbering-system registry (rhoella/rhoella#218): code →
      # record across the 97 CLDR systems (78 numeric, 19 algorithmic).
      def numbering_systems
        load_artifact("numbering-systems.json")["systems"]
      end

      # The locale's default numbering system (rhoella/rhoella#218): the
      # defaultNumberingSystem id from the per-locale record (bn → beng,
      # my → mymr, ar → latn) through the locale ladder. nil for a locale
      # the package lacks.
      def default_numbering_system(locale = "en-US")
        record = numbering_system_locale(locale)
        record && record["default_numbering_system"]
      end

      # The locale's alternative numbering systems (rhoella/rhoella#218):
      # the otherNumberingSystems map — native / traditional / finance
      # (zh → {"native" => "hanidec", "traditional" => "hans", "finance" =>
      # "hansfin"}) through the locale ladder. nil for a locale the package
      # lacks.
      def other_numbering_systems(locale = "en-US")
        record = numbering_system_locale(locale)
        record && record["other_numbering_systems"]
      end

      private def numbering_system_locale(locale)
        table = load_artifact("numbering-systems.json")["locales"]
        table[resolve(locale, table.keys)]
      end

      # The territory containment record for a code (rhoella/rhoella#221):
      # the container record — "contains" (the contained codes), the
      # "grouping" / "deprecated" status child lists where CLDR gives them
      # and the "is_grouping" flag on the six grouping containers (003,
      # 202, 419, EU, EZ, UN) — from the global territory-containment.json
      # map. nil for an unknown code.
      def territory_containment(code)
        load_artifact("territory-containment.json")["containers"][code.to_s]
      end

      # The codes a territory container contains (rhoella/rhoella#221):
      # the record's "contains" list — 001 → 019 002 150 142 009; 021 →
      # BM CA GL PM US. nil for an unknown code.
      def territory_contains(code)
        record = territory_containment(code)
        record && record["contains"]
      end

      # The containers a territory code is contained in
      # (rhoella/rhoella#221): the inverse of the containment map — US →
      # ["021", "UN"], 005 → ["019", "419"], 019 → ["001"]. Sorted; an
      # empty array for a code no container carries.
      def territory_containers(code)
        code = code.to_s
        containers = load_artifact("territory-containment.json")["containers"]
        containers.keys.select { |key| containers[key]["contains"].include?(code) }.sort.freeze
      end

      # The Windows time zone mapping for a Windows zone id
      # (rhoella/rhoella#224): the IANA time zone ids for the territory —
      # the territory's entry when present, else the 001 default (Eastern
      # Standard Time → US → America/New_York America/Detroit …; 001 →
      # America/New_York). nil for an unknown Windows zone name.
      def windows_zone(windows_id, territory = "001")
        records = windows_zone_records(windows_id)
        return unless records

        records[territory.to_s] || records["001"]
      end

      # The whole Windows time zone mapping registry (rhoella/rhoella#224):
      # Windows zone name → {territory → [IANA ids]} over the 142 zones.
      def windows_zones
        load_artifact("windows-zones.json")["zones"]
      end

      # The Windows zone name of an IANA time zone id (rhoella/rhoella#224):
      # the reverse of the mapping (every IANA id belongs to one Windows
      # zone) — America/New_York → Eastern Standard Time. nil for an unknown
      # IANA id.
      def windows_zone_name(iana_id)
        id = iana_id.to_s
        windows_zones.each do |windows_id, records|
          return windows_id if records.values.any? { |ids| ids.include?(id) }
        end
        nil
      end

      private def windows_zone_records(windows_id)
        load_artifact("windows-zones.json")["zones"][windows_id.to_s]
      end

      # The subdivision containment record for a code (rhoella/rhoella#227):
      # the container code's contained subdivision codes — AD → ad02 …;
      # AZ → … aznx …; aznx → azbab azcul azkan aznv azord azsad azsah
      # azsar. nil for an unknown code.
      def subdivision_contains(code)
        load_artifact("subdivision-containment.json")["containers"][code.to_s]
      end

      # The container of a subdivision code (rhoella/rhoella#227): the
      # reverse of the containment map — usak → US; azbab → aznx. nil for
      # an unknown subdivision code.
      def subdivision_container(code)
        code = code.to_s
        subdivision_containment.each do |container, subdivisions|
          return container if subdivisions.include?(code)
        end
        nil
      end

      # The whole subdivision containment registry (rhoella/rhoella#227):
      # container code → [subdivision codes] over the 413 containers.
      def subdivision_containment
        load_artifact("subdivision-containment.json")["containers"]
      end

      # The character fallback record for a code point (rhoella/rhoella#230):
      # the ordered substitute strings for a U+XXXX code point — U+00AD →
      # ["-"]; U+2015 → ["—", "-"]; U+00A9 → ["(C)"]. nil for an unknown
      # code point.
      def character_fallback(code)
        load_artifact("character-fallbacks.json")["fallbacks"][code.to_s]
      end

      # The whole character fallback registry (rhoella/rhoella#230): the
      # 169 code points → ordered substitute strings.
      def character_fallbacks
        load_artifact("character-fallbacks.json")["fallbacks"]
      end

      # The language-matching data record (rhoella/rhoella#233): the
      # whole baked language-matching resource — paradigm_locales,
      # match_variables, match_variable_regions and the 381 language_match
      # rules in table order.
      def language_matching
        load_artifact("language-matching.json")
      end

      # The language-matching distance (rhoella/rhoella#233): TR35's
      # matching distance (MD) between a desired and a supported locale
      # over the written language-matching table — both locales maximized
      # (Likely Subtags; und is not maximized), then per differing subtag
      # in {language, script, region} the first matching rule's distance
      # (`*` wildcards; the $variables expanded over the territory
      # containment; oneway rules in the desired → supported direction
      # only). An Integer.
      def language_match_distance(desired, supported)
        data = load_artifact("language-matching.json")
        likely = load_artifact("likely-subtags.json")["likely_subtags"]
        desired_fields = language_match_fields(desired, likely)
        supported_fields = language_match_fields(supported, likely)
        distance = 0
        3.times do |level|
          next if desired_fields[level] == supported_fields[level]

          rule = data["language_match"].find do |candidate|
            candidate["desired"].count("-") == level &&
              language_match_rule_matches?(candidate, desired_fields, supported_fields, data)
          end
          distance += rule["distance"] if rule
        end
        distance
      end

      private def language_match_fields(locale, likely)
        language, script, region = parse_locale_id(locale)
        if language != "und"
          maximum = maximize_locale_in(likely, locale)
          return parse_locale_id(maximum) if maximum
        end
        [language, script, region]
      end

      private def language_match_rule_matches?(rule, desired_fields, supported_fields, data)
        desired_pattern = rule["desired"].split("-")
        supported_pattern = rule["supported"].split("-")
        return true if language_match_pattern?(desired_pattern, desired_fields, data) &&
                       language_match_pattern?(supported_pattern, supported_fields, data)
        return false if rule["oneway"]

        language_match_pattern?(desired_pattern, supported_fields, data) &&
          language_match_pattern?(supported_pattern, desired_fields, data)
      end

      private def language_match_pattern?(pattern, fields, data)
        pattern.each_with_index.all? do |part, index|
          language_match_field?(part, fields[index], data)
        end
      end

      private def language_match_field?(part, value, data)
        return true if part == "*"

        if part.start_with?("$!")
          regions = data["match_variable_regions"][part.sub(/\A\$!/, "$")] || []
          return !regions.include?(value)
        elsif part.start_with?("$")
          regions = data["match_variable_regions"][part] || []
          return regions.include?(value)
        end
        part == value
      end

      # The grammatical-features data record (rhoella/rhoella#236): the
      # whole baked grammatical-features resource — the 61 nominal-target
      # locale records, the three derivation records (und, de, fr) and
      # the 55-locale person-list gender policy.
      def grammatical_data
        load_artifact("grammatical-features.json")
      end

      # The nominal grammatical-feature record for a locale
      # (rhoella/rhoella#236): the grammatical features the language's
      # nominals inflect — grammatical_case / grammatical_gender /
      # grammatical_definiteness value lists, the units scope restricted
      # lists under "units" — through the locale ladder. nil for a
      # locale the package does not carry; {} for the twelve locales
      # listed with no features.
      def grammatical_features(locale = "en-US")
        table = load_artifact("grammatical-features.json")["locales"]
        table[resolve(locale, table.keys)]
      end

      # The grammatical derivation rules for a locale (rhoella/rhoella#236):
      # the derive_compound gender rules and the derive_component
      # plural/case rules per compound structure — the locale's own
      # record where CLDR carries one (de, fr), else the root und
      # record. Never nil.
      def grammatical_derivations(locale = "en-US")
        table = load_artifact("grammatical-features.json")["derivations"]
        table[resolve(locale, table.keys)] || table["und"]
      end

      # The person-list gender policy for a locale (rhoella/rhoella#236):
      # neutral / mixedNeutral / maleTaints — the personList value
      # through the locale ladder (zh-Hant included). nil for a locale
      # the table does not carry.
      def person_list_gender(locale = "en-US")
        table = load_artifact("grammatical-features.json")["person_list_gender"]
        table[resolve(locale, table.keys)]
      end

      # The BCP 47 extension keyword registry (rhoella/rhoella#242): the
      # whole baked keyword map — the u and t extension tables (29 u
      # keys, 8 t keys, 1,080 values).
      def bcp47_keywords
        load_artifact("bcp47-keywords.json")["keywords"]
      end

      # The BCP 47 keyword record for a key (rhoella/rhoella#242): the
      # {description, alias?, value_type?, values} record; the key is
      # looked up across the u then t extension tables. nil for an
      # unknown key.
      def bcp47_keyword(key)
        keywords = load_artifact("bcp47-keywords.json")["keywords"]
        %w[u t].each do |extension|
          table = keywords[extension] || {}
          return table[key.to_s] if table.key?(key.to_s)
        end
        nil
      end

      # The subdivision alias record for a code (rhoella/rhoella#242):
      # {"replacement" => ..., "reason" => ...}; nil for an unknown code.
      def subdivision_alias(code)
        load_artifact("subdivision-zone-aliases.json")["subdivision_aliases"][code.to_s]
      end

      # The time zone alias record for a zone id (rhoella/rhoella#242):
      # {"replacement" => ..., "reason" => ...}; nil for an unknown zone.
      def zone_alias(zone_id)
        load_artifact("subdivision-zone-aliases.json")["zone_aliases"][zone_id.to_s]
      end

      # The person-names record for a locale (rhoella/rhoella#245): the
      # personNames record through the subtag ladder — givenFirst /
      # surnameFirst lists, formality, length, the space replacements,
      # initial / initialSequence, the personName pattern graph and
      # sampleName. nil for a locale the package lacks.
      def person_names(locale = "en-US")
        key = resolve(locale, person_name_locales)
        return unless key

        load_artifact("person-names/#{key}.json")["person_names"]
      end

      # The locale's default name order (rhoella/rhoella#245):
      # "surnameFirst" when the record's surnameFirst list carries the
      # locale's language, else "givenFirst". nil for a locale the
      # package lacks.
      def person_name_order(locale = "en-US")
        key = resolve(locale, person_name_locales)
        return unless key

        record = load_artifact("person-names/#{key}.json")["person_names"]
        language = key.split("-").first
        (record["surnameFirst"] || []).include?(language) ? "surnameFirst" : "givenFirst"
      end

      # One person-name pattern (rhoella/rhoella#245): the pattern
      # string from the personName graph (order x length x usage x
      # formality). Defaults: order = person_name_order(locale), length
      # and formality = the record's defaults, usage = "referring".
      # nil for a locale the package lacks or a combination the locale
      # does not carry.
      def person_name_pattern(locale = "en-US", order: nil, length: nil, usage: nil, formality: nil)
        key = resolve(locale, person_name_locales)
        return unless key

        record = load_artifact("person-names/#{key}.json")["person_names"]
        language = key.split("-").first
        surname_first = (record["surnameFirst"] || []).include?(language)
        chosen_order = order || (surname_first ? "surnameFirst" : "givenFirst")
        chosen_length = length || record["length"]
        chosen_usage = usage || "referring"
        chosen_formality = formality || record["formality"]
        record.dig("personName", chosen_order, chosen_length, chosen_usage, chosen_formality)
      end

      def person_name_locales
        Data.fetch(:cldr, "index:person_name_locales") do
          manifest["artifacts"].keys
          .grep(%r{\Aperson-names/(.+)\.json\z}) { Regexp.last_match(1) }
          .reject { |key| key == "manifest" }
        end
      end

      # The Unicode locale extension (-u-) keywords of a locale id
      # (rhoella/rhoella#248): the keyword map — de-u-co-phonebk →
      # {"co" => "phonebk"}, en-US-u-ca-gregory-nu-latn →
      # {"ca" => "gregory", "nu" => "latn"} — with a valueless key
      # mapping to true and multi-subtag values joined with "-". nil
      # when the locale carries no -u- extension.
      def locale_keywords(locale = "en-US")
        parts = locale.to_s.tr("_", "-").split("-")
        start = (1...parts.length).find { |index| parts[index].length == 1 }
        return unless start && parts[start].downcase == "u"

        keywords = {}
        key = nil
        value = nil
        parts[(start + 1)..].each do |part|
          break if part.length == 1
          if part.length == 2
            keywords[key] = value || true if key
            key = part
            value = nil
          elsif key
            value = value ? "#{value}-#{part}" : part
          end
        end
        keywords[key] = value || true if key
        keywords
      end

      # The segmentation metadata for a locale (rhoella/rhoella#249):
      # the break-type records from the global segmentations.json map
      # through the subtag ladder — SentenceBreak / LineBreak /
      # WordBreak / GraphemeClusterBreak with `standard` suppression
      # lists, `variables` and `segment_rules`. nil for a locale the
      # package lacks.
      def segmentations(locale = "en-US")
        table = load_artifact("segmentations.json")["locales"]
        table[resolve(locale, table.keys)]
      end

      # The SentenceBreak suppression list for a locale
      # (rhoella/rhoella#249): the abbreviations that do not end a
      # sentence, through the subtag ladder. nil when the locale
      # carries no SentenceBreak standard list (or is unknown).
      def sentence_suppressions(locale = "en-US")
        record = segmentations(locale)
        record && record["SentenceBreak"] && record["SentenceBreak"]["standard"]
      end

      # The CLDR segmentation rule chains (rhoella/rhoella#442): the
      # baked segmentation-rules.json artifact — the root rulesets
      # (grapheme, word, sentence, line: variables and ordered rules in
      # CLDR source order) and the per-locale override sections. The
      # Segmentation engine compiles it.
      def segmentation_rules
        load_artifact("segmentation-rules.json")
      end

      # The Unicode property tables the segmentation rules match on
      # (rhoella/rhoella#442): the baked unicode-properties.json
      # artifact (UCD 18.0.0: the 18 properties as sorted [lo, hi]
      # ranges with their alias tables).
      def unicode_properties
        load_artifact("unicode-properties.json")
      end

      # The CLDR transform rules (rhoella/rhoella#445): the baked
      # transforms.json artifact — all 380 CLDR 49 transforms with
      # their metadata, verbatim tRule text and the alias index
      # (token → {transform, direction}).
      def transforms
        load_artifact("transforms.json")
      end

      # The CLDR unit conversion tables (rhoella/rhoella#445): the
      # baked unit-conversion.json artifact — prefixes, constants,
      # quantities/base units, the convertUnit factors and offsets,
      # the unit-id components and the deprecated unit/usage aliases.
      def unit_conversion
        load_artifact("unit-conversion.json")
      end

      # The Unicode 18.0.0 normalization compatibility data (rhoella/rhoella#470,
      # rhoella-cldr 0.2.57): the baked normalization.json artifact — the
      # compatibility_decompositions (UCD UnicodeData.txt field-5
      # entries, "U+XXXX" → ["U+XXXX", …]) and the
      # composition_exclusions (Full_Composition_Exclusion code points).
      # The Transforms engine's NFKC/NFKD read it so every Ractor
      # normalizes from the same pinned UCD 18.0.0 tables.
      def normalization
        load_artifact("normalization.json")
      end

      # The Unicode 18.0.0 case mapping data (rhoella/rhoella#495, #496;
      # rhoella-cldr 0.2.58): the baked casing.json artifact — the simple
      # upper/lower/title maps from UnicodeData.txt, the unconditional
      # and conditional (language-tagged) SpecialCasing.txt entries, and
      # the full (C+F) and Turkic (T) CaseFolding.txt maps. The CaseMap
      # engine reads it so every Ractor cases text from the same pinned
      # UCD 18.0.0 tables.
      def casing
        load_artifact("casing.json")
      end

      # --- the CLDR supplementary register (rhoella/rhoella#495, #498;
      # rhoella-cldr 0.2.58) -------------------------------------------
      #
      # Six plain code lookups over the sealed supplement artifacts:
      # the canonical CLDR code (a script code like "Latn", a territory
      # like "DE", a calendar id like "gregorian", a language group like
      # "gem") or nil — no ladder, no fallback. Records are deep-frozen
      # Data-layer objects (wrapped as Rhoella::Record by the surface).

      # The CLDR script metadata record for a script code (`Latn`):
      # rank, age, sample_char, id_usage, rtl, lb_letters, has_case,
      # shaping_req, ime, density, origin_country, likely_language.
      def script_metadata(script)
        load_artifact("script-metadata.json")["scripts"][script.to_s]
      end

      # The CLDR territory info record for a territory code (`DE`):
      # population, gdp, literacy_percent and the per-language records
      # (population_percent, official_status, writing_percent,
      # literacy_percent).
      def territory_info(territory)
        load_artifact("territory-info.json")["territories"][territory.to_s]
      end

      # The primary IANA time zone of a territory (`DE` →
      # "Europe/Berlin") — only the territories CLDR names carry one;
      # nil otherwise.
      def primary_zone(territory)
        load_artifact("primary-zones.json")["zones"][territory.to_s]
      end

      # The CLDR calendar data record for a calendar id (`gregorian`):
      # calendar_system, inherit_eras and the eras array (code, start,
      # end, aliases).
      def calendar_data(calendar)
        load_artifact("calendar-data.json")["calendars"][calendar.to_s]
      end

      # The CLDR code mappings record for a territory or currency code
      # (`AD` → { alpha3, numeric, fips10 }, `ALL` → { numeric }).
      def code_mappings(code)
        load_artifact("code-mappings.json")["mappings"][code.to_s]
      end

      # The member codes of a CLDR language group (`gem` → the sorted
      # member languages and nested subgroup ids), or nil.
      def language_group(group)
        load_artifact("language-groups.json")["groups"][group.to_s]
      end

      # The CLDR language groups a language code belongs to (`en` →
      # ["gmw"]), or nil for a code no group lists.
      def language_groups(language)
        load_artifact("language-groups.json")["by_language"][language.to_s]
      end

      # The unit's grammatical gender (rhoella/rhoella#250): the
      # per-unit gender of the form's entry — masculine / feminine /
      # neuter / common / ... — or nil when the locale/unit carries
      # none.
      def unit_gender(unit, locale = "en-US", form: "long")
        entry = unit_entry(unit, locale, form)
        return unless entry

        entry["gender"]
      end

      # The case-qualified unit pattern (rhoella/rhoella#250): the
      # pattern for a grammatical case and count (a number or a
      # plural-category name, as unit_pattern) from the entry's
      # `grammatical` map; the "other" category is the fallback. nil
      # when the locale/unit carries no such case pattern.
      def unit_grammatical_pattern(unit, count:, locale: "en-US", form: "long", grammatical_case:)
        entry = unit_entry(unit, locale, form)
        return unless entry

        table = entry.dig("grammatical", grammatical_case.to_s)
        return unless table

        category = count_category(count, locale)
        table[category] || table["other"]
      end

      # The derived emoji annotation record for one emoji
      # (rhoella/rhoella#251): the {"default" => [keywords…], "tts" =>
      # [name]} record over the derived-annotation maps (the derived
      # emoji — skin-tone and gender sequences) with the per-key ladder
      # fallback; nil when no candidate carries the key.
      def emoji_derived_annotation(emoji, locale = "en-US")
        code = emoji.to_s
        parts = locale.to_s.tr("_", "-").split("-")
        until parts.empty?
          candidate = parts.join("-")
          if annotation_derived_locales.include?(candidate)
            map = load_artifact("annotations-derived/#{candidate}.json")["annotations"]
            return map[code] if map.key?(code)
          end
          parts.pop
        end
        nil
      end

      # The derived emoji annotation map for a locale
      # (rhoella/rhoella#251): the locale's annotations-derived map
      # through the subtag ladder (the 77 baked derived-annotation
      # locales). nil for a locale the package lacks.
      def emoji_derived_annotations(locale = "en-US")
        key = resolve(locale, annotation_derived_locales)
        return unless key

        load_artifact("annotations-derived/#{key}.json")["annotations"]
      end

      def annotation_derived_locales
        Data.fetch(:cldr, "index:annotation_derived_locales") do
          manifest["artifacts"].keys
          .grep(%r{\Aannotations-derived/(.+)\.json\z}) { Regexp.last_match(1) }
          .reject { |key| key == "manifest" }
        end
      end

      # The emoji annotation record for one emoji (rhoella/rhoella#239):
      # the {"default" => [keywords…], "tts" => [name]} record for the
      # emoji — the locale's own annotation map first, then its parent
      # subtag maps (en-AU → en); nil when no candidate carries the key.
      def emoji_annotation(emoji, locale = "en-US")
        code = emoji.to_s
        parts = locale.to_s.tr("_", "-").split("-")
        until parts.empty?
          candidate = parts.join("-")
          if annotation_locales.include?(candidate)
            map = load_artifact("annotations/#{candidate}.json")["annotations"]
            return map[code] if map.key?(code)
          end
          parts.pop
        end
        nil
      end

      # The emoji annotation map for a locale (rhoella/rhoella#239): the
      # locale's annotations/<locale>.json map through the subtag ladder
      # — the 78 baked CLDR annotation locales (some partial override
      # maps). nil for a locale the package lacks.
      def emoji_annotations(locale = "en-US")
        key = resolve(locale, annotation_locales)
        return unless key

        load_artifact("annotations/#{key}.json")["annotations"]
      end

      def annotation_locales
        Data.fetch(:cldr, "index:annotation_locales") do
          manifest["artifacts"].keys
          .grep(%r{\Aannotations/(.+)\.json\z}) { Regexp.last_match(1) }
          .reject { |key| key == "manifest" }
        end
      end

      # The symbol tables for a calendar in a locale: months, days,
      # dayPeriods, quarters, eras — the gregorian table by default
      # (rhoella/rhoella#169 widens the surface to the sixteen
      # non-gregorian CLDR calendars). nil for a locale the package
      # lacks; an unknown calendar name is a loud CldrError.
      def calendar_symbols(locale, calendar: :gregorian)
        name = calendar.to_s
        unless CALENDARS.include?(name)
          raise CldrError, "unknown calendar #{name.inspect} (#{CALENDARS.join(', ')})"
        end

        key = resolve(locale, calendar_locales)
        return unless key

        load_artifact("calendars/#{key}.json")[name]
      end

      # The baked listPattern tables ({locale => {"types" => …}}) —
      # the catalog-addressable data surface behind #list.
      def list_patterns
        load_artifact("list-patterns.json")["locales"]
      end

      # The number-symbol record for a locale (rhoella-cldr#1): the
      # decimal/group/plus/minus/percent signs, the minimumGroupingDigits
      # and the decimal pattern — the per-locale symbol set number
      # formatting needs (the plurimath surface). nil for locales the
      # package lacks (the fallback law, like plurals).
      def number_symbols(locale)
        table = load_artifact("number-symbols.json")["locales"]
        table[resolve(locale, table.keys)]
      end

      # The number config for a locale (rhoella#35 — the one number
      # surface the engine keeps; numbers render in plurimath): the
      # record above with the decimal pattern under "patterns" and the
      # grouping sizes read off it — primary is the rightmost group,
      # secondary the one before it when it is a fixed size
      # ("#,##,##0.###" → 3 / 2; "#,##0.###" → 3 / nil) — and
      # minimumGroupingDigits as an Integer. nil for locales the
      # package lacks.
      def number_format(locale)
        record = number_symbols(locale)
        return unless record

        pattern = record["decimal_pattern"]
        record.reject { |key, _| key.end_with?("_pattern") }.merge(
          "minimum_grouping_digits" => record["minimum_grouping_digits"].to_i,
          "patterns" => {
            "decimal" => pattern,
            "percent" => record["percent_pattern"],
            "currency" => record["currency_pattern"],
          },
          "grouping" => grouping_sizes(pattern),
        )
      end

      private def grouping_sizes(pattern)
        runs = pattern.to_s.split(".").first.to_s.split(",").map { |run| run.count("#0") }
        secondary = runs.length > 1 && runs[-2] > 1 ? runs[-2] : nil
        { "primary" => runs.last, "secondary" => secondary }
      end

      # The remaining number config for a locale (rhoella/rhoella#436):
      # the scientific format pattern, the rational (fraction) patterns
      # and the misc patterns (approximately / atLeast / atMost / range)
      # — beside the decimal/percent/currency patterns of number_symbols.
      # nil for a locale the package lacks.
      def number_patterns(locale = "en-US")
        table = load_artifact("number-patterns.json")["locales"]
        table[resolve(locale, table.keys)]
      end

      # The display name for a code (language, script or territory) in a
      # locale (rhoella#39): the CLDR localenames tables baked into the
      # package. `kind` is :language / :script / :territory (or the
      # strings CLDR uses: "languages" / "scripts" / "territories"). nil
      # for a code or locale the package lacks — the same fallback law
      # as the other locale functions.
      DISPLAY_KINDS = {
        language: "languages", script: "scripts", territory: "territories",
        languages: "languages", scripts: "scripts", territories: "territories",
        # The setting vocabulary (rhoella/rhoella#171).
        key: "keys", keys: "keys", type: "types", types: "types",
      }.freeze

      def display_name(code, locale = "en-US", kind: :language)
        table = DISPLAY_KINDS[kind.to_sym]
        raise CldrError, "unknown display-name kind #{kind.inspect}" unless table

        key = resolve(locale, display_name_locales)
        return unless key

        artifact = load_artifact("display-names/#{key}.json")
        if table == "types"
          # A setting VALUE is addressed by its compound "key@value"
          # code ("calendar@buddhist") — the types map is nested.
          parts = code.to_s.split("@", 2)
          return nil unless parts.length == 2

          artifact.dig("types", parts[0], parts[1])
        else
          artifact.dig(table, code.to_s)
        end
      end

      # The code pattern for a display-name kind (rhoella/rhoella#171):
      # "Language: {0}" / "Script: {0}" / "Region: {0}" — the {0} stays
      # the host's to fill. nil for a locale the package lacks.
      CODE_PATTERN_KINDS = %w[language script territory].freeze

      def code_pattern(kind, locale = "en-US")
        name = kind.to_s
        unless CODE_PATTERN_KINDS.include?(name)
          raise CldrError, "unknown code pattern kind #{kind.inspect} (language, script, territory)"
        end

        key = resolve(locale, display_name_locales)
        return unless key

        load_artifact("display-names/#{key}.json").dig("code_patterns", name)
      end

      # The locale display pattern (rhoella/rhoella#437): the three CLDR
      # patterns a host composes localized names with —
      # locale_pattern ("{0} ({1})" → "English (United States)"),
      # locale_separator ("{0}, {1}") and locale_key_type_pattern
      # ("{0}: {1}" → "calendar: Buddhist Calendar") — the {0}/{1}
      # placeholders stay the host's to fill. nil for a locale the
      # package lacks.
      def locale_display_pattern(locale = "en-US")
        key = resolve(locale, display_name_locales)
        return unless key

        load_artifact("display-names/#{key}.json")["locale_display_pattern"]
      end

      # The subdivision display names (rhoella/rhoella#435): the CLDR
      # cldr-subdivisions-full table for a locale — the record carries
      # names (code → display name: "gbeng" → "England", "ad02" →
      # "Canillo"), locale and inherited_from. English carries the full
      # table; the other locales the localized entries they define. nil
      # for a locale the package carries none for (the subtag ladder
      # walked first).
      def subdivision_names(locale = "en-US")
        table = load_artifact("subdivision-names.json")["locales"]
        table[resolve(locale, table.keys)]
      end

      # One subdivision display name (rhoella/rhoella#435): nil for an
      # unknown code or locale.
      def subdivision_name(code, locale = "en-US")
        record = subdivision_names(locale)
        record && record["names"][code.to_s]
      end

      # The per-locale CLDR delimiters (rhoella#93): the four quotation
      # marks cldr-misc-full bakes, snake_case per the artifact schema
      # (quotation_start, quotation_end, alternate_quotation_start,
      # alternate_quotation_end). nil for a locale the package lacks
      # through the subtag ladder — the locale-function fallback law.
      # ---- The date interval formats (cldr-dates-full's intervalFormats,
      # rhoella/rhoella#166) ----
      # The skeleton-keyed greatest-difference maps a host composes
      # localized date ranges from: for two datetimes differing most
      # significantly in component "d", skeleton "yMMMd" carries
      # "MMM d – d, y". Rhoella owns the PATTERNS: the {0}/{1}
      # placeholders stay the host's to fill (the number-boundary law's
      # sibling, rhoella#36). The fallback law holds for LOCALES (nil
      # through the subtag ladder) and SKELETONS (nil, like
      # date_skeleton); a difference key the skeleton lacks resolves to
      # the locale's intervalFormatFallback (ICU's composition law) —
      # nil when the locale prescribes none.
      def date_interval_patterns(locale, skeleton)
        key = resolve(locale.to_s, date_intervals_locales)
        return unless key

        load_artifact("date-intervals/#{key}.json").dig("skeletons", skeleton.to_s)
      end

      def date_interval_pattern(locale, skeleton, greatest_difference)
        patterns = date_interval_patterns(locale, skeleton)
        return unless patterns

        patterns[greatest_difference.to_s] || load_artifact(
          "date-intervals/#{resolve(locale.to_s, date_intervals_locales)}.json"
        )["fallback"]
      end

      def interval_format_fallback(locale)
        key = resolve(locale.to_s, date_intervals_locales)
        return unless key

        load_artifact("date-intervals/#{key}.json")["fallback"]
      end

      def date_intervals_locales
        Data.fetch(:cldr, "index:date_intervals_locales") do
          manifest["artifacts"].keys
          .grep(%r{\Adate-intervals/(.+)\.json\z}) { Regexp.last_match(1) }
          .reject { |key| key == "manifest" }
        end
      end

      def delimiters(locale)
        key = resolve(locale, delimiters_locales)
        return unless key

        deep_freeze(load_artifact("delimiters/#{key}.json")["delimiters"])
      end

      def delimiters_locales
        Data.fetch(:cldr, "index:delimiters_locales") do
          manifest["artifacts"].keys
          .grep(%r{\Adelimiters/(.+)\.json\z}) { Regexp.last_match(1) }
          .reject { |key| key == "manifest" }
        end
      end

      def display_name_locales
        Data.fetch(:cldr, "index:display_name_locales") do
          manifest["artifacts"].keys
          .grep(%r{\Adisplay-names/(.+)\.json\z}) { Regexp.last_match(1) }
          .reject { |key| key == "manifest" }
        end
      end

      # ---- The unit vocabulary (the CLDR units baked into the package) --
      # The localized vocabulary a renderer needs to localize a
      # measurement: display names, per-plural-category patterns and
      # the compound patterns. The number itself renders in plurimath
      # (rhoella#36): rhoella owns the vocabulary and substitutes
      # nothing — a pattern's {0} (and {1}) stays the host's to fill.
      # The fallback law holds for LOCALES (nil through the subtag
      # ladder); an unknown form, compound or category, and a unit the
      # package does not carry, are loud CldrErrors — there is no
      # English fallback for a missing unit.
      UNIT_FORMS = %w[long short narrow].freeze
      UNIT_COMPOUNDS = %w[per times power2 power3].freeze
      COUNTED_COMPOUNDS = %w[power2 power3].freeze
      PLURAL_CATEGORIES = %w[zero one two few many other].freeze

      # The unit's display name ("kilometers") in a locale and form.
      def unit_name(unit, locale = "en-US", form: "long")
        entry = unit_entry(unit, locale, form)
        return unless entry

        entry["displayName"]
      end

      # The unit's pattern for a count ("{0} kilometers"): `count` is
      # the NUMBER (a string or Numeric — the plural category derives
      # through the package's rules for the locale) or a category name
      # (:one, "other") a host that already knows it passes directly.
      def unit_pattern(unit, count:, locale: "en-US", form: "long")
        entry = unit_entry(unit, locale, form)
        return unless entry

        category = count_category(count, locale)
        patterns = entry["patterns"]
        patterns[category] || patterns["other"] ||
          raise(CldrError, "no #{category.inspect} pattern for unit #{unit.to_s.inspect} " \
                           "(locale #{resolve(locale.to_s, unit_locales).inspect})")
      end

      # A compound pattern: :per ("{0} per {1}"), :times ("{0}-{1}"),
      # :power2 ("square {0}") and :power3 ("cubic {0}"). The powers
      # carry per-category forms — pass `count:` to select one; :per
      # and :times take none.
      def unit_compound_pattern(compound, count: nil, locale: "en-US", form: "long")
        name = compound.to_s
        unless UNIT_COMPOUNDS.include?(name)
          raise CldrError, "unknown unit compound #{compound.inspect} (per, times, power2, power3)"
        end
        form = unit_form(form)
        if count && !COUNTED_COMPOUNDS.include?(name)
          raise CldrError, "unit compound #{name.inspect} takes no count"
        end

        key = resolve(locale.to_s, unit_locales)
        return unless key

        table = load_artifact("units/#{key}.json").dig("compound", form)
        unless table
          raise CldrError, "no unit compound #{name.inspect} in the package " \
                           "(form #{form.inspect}, locale #{key.inspect})"
        end
        return table[name] unless count

        counts = table["#{name}_counts"]
        counts&.dig(count_category(count, locale)) || counts&.dig("other") || table[name]
      end

      # The mixed-unit composition (rhoella/rhoella#168, TR35 Unit
      # Sequences): join already-localized unit quantities with the
      # locale's unit listPattern at the width the form names — long
      # uses <listPattern type="unit">, short unit-short, narrow
      # unit-narrow. The ", " join is the fallback on a locale miss
      # (the list law).
      UNIT_SEQUENCE_STYLES = { "long" => "standard", "short" => "short", "narrow" => "narrow" }.freeze

      def unit_sequence(items, locale: "en-US", form: "long")
        form = unit_form(form)
        list(items, locale: locale, conj: "unit", style: UNIT_SEQUENCE_STYLES[form])
      end

      # The durationUnit pattern (rhoella/rhoella#168): the CLDR
      # durationUnitPattern for a duration type — "hm" → "h:mm",
      # "hms" → "h:mm:ss", "ms" → "m:ss". nil for a locale the package
      # lacks; an unknown type is loud.
      DURATION_TYPES = %w[hm hms ms].freeze

      def duration_pattern(type, locale = "en-US")
        name = type.to_s
        unless DURATION_TYPES.include?(name)
          raise CldrError, "unknown duration type #{name.inspect} (hm, hms, ms)"
        end

        key = resolve(locale.to_s, unit_locales)
        return unless key

        load_artifact("units/#{key}.json").dig("duration_patterns", name)
      end

      # The coordinate-unit display name ("cardinal direction" /
      # "direction") and the direction templates ("{0} east" /
      # "東経{0}") per form (rhoella/rhoella#168).
      COORDINATE_DIRECTIONS = %w[east north south west].freeze

      def coordinate_unit_name(locale = "en-US", form: "long")
        table = coordinate_unit_table(locale, form)
        return unless table

        table["displayName"]
      end

      def coordinate_unit_pattern(direction, locale = "en-US", form: "long")
        name = direction.to_s
        unless COORDINATE_DIRECTIONS.include?(name)
          raise CldrError, "unknown coordinate direction #{name.inspect} (east, north, south, west)"
        end

        table = coordinate_unit_table(locale, form)
        return unless table

        table[name]
      end

      private def coordinate_unit_table(locale, form)
        form = unit_form(form)
        key = resolve(locale.to_s, unit_locales)
        return unless key

        load_artifact("units/#{key}.json").dig("coordinate_unit", form)
      end

      def unit_locales
        Data.fetch(:cldr, "index:unit_locales") do
          manifest["artifacts"].keys
          .grep(%r{\Aunits/(.+)\.json\z}) { Regexp.last_match(1) }
          .reject { |key| key == "manifest" }
        end
      end

      # The baked unit ids for a locale and form (the type-unit ids,
      # e.g. "length-kilometer", "speed-kilometer-per-hour") — the
      # Fluent NUMBER unit: option resolves Intl-style core unit
      # identifiers against this list (rhoella/rhoella#441). [] for a
      # locale the package lacks.
      def unit_ids(locale = "en-US", form: "long")
        form = unit_form(form)
        key = resolve(locale.to_s, unit_locales)
        return [] unless key

        load_artifact("units/#{key}.json").dig("forms", form).keys.sort
      end

      private def unit_form(form)
        form = form.to_s
        unless UNIT_FORMS.include?(form)
          raise CldrError, "unknown unit form #{form.inspect} (long, short, narrow)"
        end
        form
      end

      private def unit_entry(unit, locale, form)
        form = unit_form(form)
        key = resolve(locale.to_s, unit_locales)
        return unless key

        entry = load_artifact("units/#{key}.json").dig("forms", form, unit.to_s)
        unless entry
          raise CldrError, "no unit #{unit.to_s.inspect} in the package " \
                           "(form #{form.inspect}, locale #{key.inspect})"
        end
        entry
      end

      # A count is a NUMBER (Numeric, or a numeric string — the plural
      # category derives through the package's rules) or a CATEGORY
      # name (a Symbol, or one of the CLDR category strings).
      private def count_category(count, locale)
        name = count.to_s
        if count.is_a?(Symbol) || !name.match?(/\A-?\d+(?:\.\d+)?\z/)
          unless PLURAL_CATEGORIES.include?(name)
            raise CldrError, "unknown plural category #{count.inspect}"
          end
          return name
        end
        PluralRules.category(name, locale)
      end

      # ---- The currency vocabulary (cldr-numbers-full's currencies) --
      # The localized currency vocabulary: display names, the standard
      # and narrow symbols, and the per-plural-category amount patterns
      # composed as "{0} <name>" — the units family's contract (rhoella#36:
      # the {0} stays the host's to fill). The fallback law holds for
      # LOCALES (nil through the subtag ladder); an unknown form or
      # category, and a currency the package does not carry, are loud
      # CldrErrors — no English fallback.
      CURRENCY_FORMS = %w[standard narrow].freeze

      # The currency's display name ("US Dollar" / "dollar des États-Unis")
      # in a locale.
      def currency_name(code, locale = "en-US")
        entry = currency_entry(code, locale)
        return unless entry

        entry["name"]
      end

      # The currency's symbol ("$" / "$US"): `form:` selects the narrow
      # symbol where the locale distinguishes one. CLDR's own fallback
      # laws apply — a missing narrow symbol resolves to the standard
      # symbol, and a currency CLDR ships no symbol for (TRY and RUB
      # lost theirs) resolves to its ISO-4217 code, as ICU does.
      def currency_symbol(code, locale = "en-US", form: "standard")
        form = currency_form(form)
        entry = currency_entry(code, locale)
        return unless entry

        symbol = form == "narrow" ? (entry["narrow"] || entry["symbol"]) : entry["symbol"]
        symbol || code.to_s
      end

      # The currency's amount pattern for a count ("{0} US dollar"):
      # `count` is the NUMBER (the plural category derives through the
      # package's rules for the locale) or a category name passed
      # directly — the units family's `unit_pattern` contract.
      def currency_pattern(code, count:, locale: "en-US")
        entry = currency_entry(code, locale)
        return unless entry

        category = count_category(count, locale)
        patterns = entry["patterns"]
        patterns[category] || patterns["other"] ||
          raise(CldrError, "no #{category.inspect} pattern for currency #{code.to_s.inspect} " \
                           "(locale #{resolve(locale.to_s, currency_locales).inspect})")
      end

      def currency_locales
        Data.fetch(:cldr, "index:currency_locales") do
          manifest["artifacts"].keys
          .grep(%r{\Acurrencies/(.+)\.json\z}) { Regexp.last_match(1) }
          .reject { |key| key == "manifest" }
        end
      end

      private def currency_form(form)
        form = form.to_s
        unless CURRENCY_FORMS.include?(form)
          raise CldrError, "unknown currency form #{form.inspect} (standard, narrow)"
        end
        form
      end

      private def currency_entry(code, locale)
        key = resolve(locale.to_s, currency_locales)
        return unless key

        entry = load_artifact("currencies/#{key}.json").dig("currencies", code.to_s)
        unless entry
          raise CldrError, "no currency #{code.to_s.inspect} in the package " \
                           "(locale #{key.inspect})"
        end
        entry
      end

      # ---- The date/time format patterns (cldr-dates-full's gregorian) --
      # The gregorian patterns a host renders dates with: the twelve
      # standard formats (date/time/datetime × full/long/medium/short)
      # and the availableFormats skeleton map. Rhoella owns the
      # PATTERNS — a datetime pattern composes date and time through
      # {1}/{0}, and the placeholders stay the host's to fill (the
      # number-boundary law's sibling, rhoella#36). The fallback law
      # holds for LOCALES (nil through the subtag ladder); an unknown
      # kind or width is a loud CldrError.
      DATE_KINDS = %w[date time datetime].freeze
      DATE_WIDTHS = %w[full long medium short].freeze

      # The standard pattern for a kind and width ("MMMM d, y"); the
      # default is the long date.
      def date_pattern(locale = "en-US", kind: "date", format: "long")
        kind = kind.to_s
        unless DATE_KINDS.include?(kind)
          raise CldrError, "unknown date kind #{kind.inspect} (date, time, datetime)"
        end
        format = format.to_s
        unless DATE_WIDTHS.include?(format)
          raise CldrError, "unknown date format #{format.inspect} (full, long, medium, short)"
        end

        key = resolve(locale.to_s, date_format_locales)
        return unless key

        load_artifact("date-formats/#{key}.json").dig("formats", kind, format)
      end

      # The pattern for a CLDR skeleton ("yMd" → "M/d/y") — ICU's
      # skeleton API surface. nil for a skeleton or locale the package
      # lacks (a lookup miss, not an error).
      def date_skeleton(locale = "en-US", skeleton)
        key = resolve(locale.to_s, date_format_locales)
        return unless key

        load_artifact("date-formats/#{key}.json").dig("skeletons", skeleton.to_s)
      end

      def date_format_locales
        Data.fetch(:cldr, "index:date_format_locales") do
          manifest["artifacts"].keys
          .grep(%r{\Adate-formats/(.+)\.json\z}) { Regexp.last_match(1) }
          .reject { |key| key == "manifest" }
        end
      end

      # ---- The relative-date vocabulary (cldr-dates-full's fields) --
      # The relative-date vocabulary a host composes "today" /
      # "3 days ago" from: field display names, the exact relatives,
      # and the future/past relative-time patterns. Rhoella owns the
      # PATTERNS — a relative-time pattern's {0} stays the host's to
      # fill (the number-boundary law's sibling, rhoella#36). The
      # fallback law holds for LOCALES (nil through the subtag ladder);
      # an unknown field, category or direction is a loud CldrError;
      # an offset the locale lacks an exact form for is a lookup miss
      # (nil, like a missing skeleton).
      DATE_FIELDS = %w[year quarter month week day weekday hour minute second].freeze
      RELATIVE_DIRECTIONS = %w[future past].freeze

      # The field's display name ("day" / "jour").
      def date_field_name(field, locale = "en-US")
        entry = date_field_entry(field, locale)
        return unless entry

        entry["displayName"] or raise CldrError,
          "no display name for field #{field.to_s.inspect} " \
          "(locale #{resolve(locale.to_s, date_field_locales).inspect})"
      end

      # The exact relative for an offset ("yesterday" for day/-1).
      # nil for an offset the locale lacks an exact form for (a lookup
      # miss, like a missing skeleton).
      def relative_date(field, offset, locale = "en-US")
        entry = date_field_entry(field, locale)
        return unless entry

        (entry["relative"] || {})[offset.to_s]
      end

      # The relative-time pattern for a count ("{0} days ago"): the
      # count is the NUMBER (the plural category derives through the
      # package's rules) or a category name passed directly — the
      # unit_pattern contract; {0} stays the host's to fill.
      def relative_time_pattern(field, count:, locale: "en-US", direction: :future)
        direction = direction.to_s
        unless RELATIVE_DIRECTIONS.include?(direction)
          raise CldrError, "unknown relative direction #{direction.inspect} (future, past)"
        end
        entry = date_field_entry(field, locale)
        return unless entry

        category = count_category(count, locale)
        table = entry.dig("relativeTime", direction) || {}
        table[category] || table["other"] ||
          raise(CldrError, "no #{category.inspect} #{direction} pattern for field " \
                           "#{field.to_s.inspect} (locale #{resolve(locale.to_s, date_field_locales).inspect})")
      end

      def date_field_locales
        Data.fetch(:cldr, "index:date_field_locales") do
          manifest["artifacts"].keys
          .grep(%r{\Adate-fields/(.+)\.json\z}) { Regexp.last_match(1) }
          .reject { |key| key == "manifest" }
        end
      end

      private def date_field_entry(field, locale)
        unless DATE_FIELDS.include?(field.to_s)
          raise CldrError, "unknown date field #{field.inspect} " \
                           "(#{DATE_FIELDS.join(', ')})"
        end
        key = resolve(locale.to_s, date_field_locales)
        return unless key

        entry = load_artifact("date-fields/#{key}.json").dig("fields", field.to_s)
        unless entry
          raise CldrError, "no date field #{field.to_s.inspect} in the package " \
                           "(locale #{key.inspect})"
        end
        entry
      end

      # ---- The time zone names vocabulary (cldr-dates-full's
      # timeZoneNames + cldr-core metaZones; rhoella/rhoella#184) ------
      # The localized time zone vocabulary a host needs to name a
      # moment's zone: the zone's localized name and exemplar city, the
      # metazone names, and the locale's format templates (the GMT
      # skeleton, the region formats, the fallback format — the {0}
      # placeholders stay the host's to fill). The fallback law holds
      # for LOCALES (nil through the subtag ladder) and for ZONES and
      # METAZONES (nil — lookup misses); an unknown width or kind is a
      # loud CldrError.

      # The localized name for a time zone: the zone's own table name
      # when the locale carries one (CLDR 49: Etc/UTC), else the name of
      # the zone's current metazone (time_zone_metazone). nil for a zone
      # or locale the package lacks.
      def time_zone_name(zone, locale = "en-US", width: "long", kind: "generic")
        width, kind = time_zone_width_kind(width, kind)
        key = resolve(locale.to_s, time_zone_locales)
        return unless key

        record = load_artifact("time-zones/#{key}.json")
        own = record.dig("zones", zone.to_s, width, kind)
        return own if own

        metazone = time_zone_metazone(zone)
        return unless metazone

        record.dig("metazones", metazone, width, kind)
      end

      # The locale's exemplar city for a time zone: the zone table's
      # exemplar_city when the locale carries one (ja "America/New_York"
      # → "ニューヨーク"); nil otherwise.
      def time_zone_exemplar_city(zone, locale = "en-US")
        key = resolve(locale.to_s, time_zone_locales)
        return unless key

        load_artifact("time-zones/#{key}.json").dig("zones", zone.to_s, "exemplar_city")
      end

      # The localized name of a CLDR metazone (America_Eastern → "Eastern
      # Time"). nil for a metazone or locale the package lacks.
      def metazone_name(metazone, locale = "en-US", width: "long", kind: "generic")
        width, kind = time_zone_width_kind(width, kind)
        key = resolve(locale.to_s, time_zone_locales)
        return unless key

        load_artifact("time-zones/#{key}.json").dig("metazones", metazone.to_s, width, kind)
      end

      # The locale's time zone format templates: hour_format, gmt_format,
      # gmt_unknown_format, dual_offset_format, region_format,
      # region_format_daylight, region_format_standard, fallback_format.
      # nil for a locale the package lacks.
      def time_zone_formats(locale = "en-US")
        key = resolve(locale.to_s, time_zone_locales)
        return unless key

        load_artifact("time-zones/#{key}.json")["formats"]
      end

      # The current metazone of a time zone (the derived zone → metazone
      # map): "America/New_York" → "America_Eastern". nil for a zone the
      # package does not map.
      def time_zone_metazone(zone)
        load_artifact("time-zone-metazones.json")["metazones"][zone.to_s]
      end

      def time_zone_locales
        Data.fetch(:cldr, "index:time_zone_locales") do
          manifest["artifacts"].keys
          .grep(%r{\Atime-zones/(.+)\.json\z}) { Regexp.last_match(1) }
          .reject { |key| key == "manifest" }
        end
      end

      private def time_zone_width_kind(width, kind)
        name = width.to_s
        unless TIME_ZONE_WIDTHS.include?(name)
          raise CldrError, "unknown time zone width #{name.inspect} (long, short)"
        end
        label = kind.to_s
        unless TIME_ZONE_KINDS.include?(label)
          raise CldrError, "unknown time zone kind #{label.inspect} (generic, standard, daylight)"
        end
        [name, label]
      end

      # Join already-localized items with the locale's listPattern
      # (start/middle/end/"2" composition). Locales or types the package
      # lacks fall back to the bare ", " join — the same fallback law as
      # plurals.
      def list(items, locale: "en-US", conj: "and", style: "standard")
        style = style.to_s
        unless LIST_STYLES.include?(style)
          raise CldrError, "unknown list style #{style.inspect} (standard, short, narrow)"
        end

        base = LIST_TYPES[conj]
        raise CldrError, "unknown list conjunction #{conj.inspect}" unless base

        # The width variants refine the conjunction's base type (en
        # standard-short: "{0}, & {1}"); a locale that lacks the variant
        # falls to the base type, then to the bare ", " join.
        type = style == "standard" ? base : "#{base}-#{style}"
        key = resolve(locale, list_locales)
        table = key && load_artifact("list-patterns.json").dig("locales", key, "types")
        patterns = table && (table[type] || (style == "standard" ? nil : table[base]))
        return items.join(", ") unless patterns

        compose_list(items.map(&:to_s), patterns)
      end

      # Spell a number with the locale's RBNF rules. `ruleset` accepts
      # the surface names ("spellout-cardinal" — the locale's citation
      # cardinal as resolved into the artifact's roles) or an explicit
      # ruleset name from the baked groups.
      def spellout(number, locale: "en-US", ruleset: "spellout-cardinal")
        format_rbnf(number, locale, ruleset, "cardinal")
      end

      # The ordinal surface; the artifact's ordinal role is the locale's
      # citation ordinal (masculine where CLDR genders them).
      def ordinal(number, locale: "en-US", ruleset: "spellout-ordinal")
        format_rbnf(number, locale, ruleset, "ordinal")
      end

      # The RBNF discovery surface: the locale's public rulesets — the
      # baked groups' single-% entries with the prefix stripped, the
      # names `spellout`/`ordinal` accept — and the roles map (the
      # bake's citation cardinal/ordinal per locale, as bare ruleset
      # names). Private %% rulesets stay out: they are mid-word glue
      # that renders nonsense on direct entry, though the resolution
      # still reaches them by bare name. Raises CldrError for a locale
      # the package lacks — the rbnf family's loud law.
      def rbnf_rulesets(locale = "en-US")
        data = rbnf(locale) or raise CldrError, no_locale_message(locale, "rbnf")

        {
          "roles" => data.fetch("roles", {}).transform_values do |path|
            next unless path

            path.split("/", 2).last.delete_prefix("%")
          end,
          "rulesets" => %w[OrdinalRules SpelloutRules].flat_map { |group|
            data.fetch(group, {}).keys.reject { |key| key.start_with?("%%") }
                                .map { |key| key.delete_prefix("%") }
          }.uniq
        }
      end

      # The raw (frozen) rbnf artifact for a locale: roles + the full
      # SpelloutRules/OrdinalRules groups.
      def rbnf(locale)
        key = resolve(locale, rbnf_locales)
        return unless key

        load_artifact("rbnf/#{key}.json")
      end

      # Verify every artifact in the seal (CI gate — no network, no
      # re-bake; also exercised on every load).
      def verify!
        manifest["artifacts"].each_key { |path| load_artifact(path) }
        true
      end

      # Locate the installed rhoella-cldr gem's data directory without
      # triggering a full RubyGems stub scan (which costs seconds outside
      # Bundler). Returns nil when the companion gem is absent.
      def gem_data_path
        return ::Rhoella::Cldr::Data::PATH if defined?(::Rhoella::Cldr::Data::PATH)

        if defined?(Gem) && (spec = Gem.loaded_specs["rhoella-cldr"])
          return File.join(spec.gem_dir, "data")
        end

        if (on_path = find_on_load_path("rhoella/cldr/data.rb"))
          require on_path
          return ::Rhoella::Cldr::Data::PATH
        end

        return nil if defined?(Bundler)

        find_in_gem_paths
      rescue LoadError
        nil
      end

      # The package directory this module reads, in the fixed resolution
      # order: explicit path → installed rhoella-cldr gem → ENV. An
      # absent source (nonexistent path) falls through to the next one;
      # nil when nothing resolves (the readers raise the install hint). A
      # source that exists but does not carry the seal is broken — loud
      # CldrError naming it, never a silent substitution of different
      # data. Also the Rust core's seeding seam: Native hands the core
      # this directory before a bound call, because the core itself
      # resolves only an explicit directory or the ENV variable. The main
      # Ractor resolves and publishes the directory to the shared data
      # layer (Rhoella::Data); a worker reads the published one.
      def resolved_package_dir
        Data.dir(:cldr) ||
          (Data.publish_dir(:cldr, resolve_package_dir) if Ractor.current == Ractor.main)
      end

      # Resolve the package directory in the main Ractor and publish it
      # to the shared data layer for non-main Ractors. Call before
      # spawning workers; every main-side resolution publishes too.
      def publish_ractor_state!
        return unless Ractor.current == Ractor.main

        resolved_package_dir
        nil
      end

      private

      # ListPattern composition (CLDR): two items use the "2" pair
      # (falling back to start); more items nest end, then middle, with
      # start at the head.
      def compose_list(items, patterns)
        case items.length
        when 0 then ""
        when 1 then items.first
        else build_list_level(items, patterns, items.length == 2 ? "2" : "end")
        end
      end

      def build_list_level(items, patterns, level)
        if items.length == 2
          format_pair(items[0], items[1], patterns[level] || patterns["start"])
        else
          head = build_list_level(items[0, items.length - 1], patterns,
                                  items.length == 3 ? "start" : "middle")
          format_pair(head, items.last, patterns[level] || patterns["middle"])
        end
      end

      def format_pair(first, second, pattern)
        pattern.gsub("{0}", first).gsub("{1}", second)
      end

      private

      # The resolved package directory: resolved_package_dir's order,
      # with the install hint when nothing resolves.
      def data_dir
        resolved_package_dir or raise CldrError, MISSING_PACKAGE_MESSAGE
      end

      def resolve_package_dir
        dir = check_candidate(Data.explicit_path(:cldr)) ||
          check_candidate(gem_data_path) ||
          check_candidate(ENV["RHOELLA_CLDR_DATA"])
        dir
      end

      def check_candidate(candidate)
        return nil unless candidate

        expanded = File.expand_path(candidate)
        return nil unless File.exist?(expanded)
        raise CldrError, broken_path_message(expanded) unless package?(expanded)

        expanded
      end

      def package?(candidate)
        File.file?(File.join(candidate, "manifest.json"))
      end

      def find_on_load_path(relpath)
        $LOAD_PATH.each do |dir|
          full = File.join(dir, relpath)
          return full if File.file?(full)
        end
        nil
      end

      def find_in_gem_paths
        return nil unless defined?(Gem)

        candidates = Gem.path.flat_map do |base|
          Dir.glob(File.join(base, "gems", "rhoella-cldr-[0-9]*", "data"))
        end.select { |dir| package?(dir) }
        return nil if candidates.empty?

        candidates.max_by { |dir| gem_dir_version(dir) }
      end

      def gem_dir_version(dir)
        dirname = File.basename(File.dirname(dir))
        Gem::Version.new(dirname.delete_prefix("rhoella-cldr-"))
      rescue ArgumentError
        Gem::Version.new("0")
      end

      def broken_path_message(path)
        "the CLDR data path #{path.inspect} carries no manifest.json — not a sealed package " \
          "(point data_path:/RHOELLA_CLDR_DATA at the package directory, or reinstall the " \
          "rhoella-cldr gem)"
      end

      # The sealed manifest: shared read-only data (Rhoella::Data).
      def manifest
        Data.fetch(:cldr, "manifest.json") do
          JSON.parse(File.read(File.join(data_dir, "manifest.json")))
        end
      end

      # A sealed artifact, checksum-verified against the manifest and
      # shared read-only through Rhoella::Data: one deep-frozen object
      # every Ractor reads by identity.
      def load_artifact(path)
        Data.fetch(:cldr, path) do
          dir = data_dir
          entry = manifest.dig("artifacts", path)
          raise CldrError, "artifact #{path.inspect} is not in the package manifest" unless entry

          raw = File.binread(File.join(dir, path))
          actual = Digest::SHA256.hexdigest(raw)
          unless actual == entry["sha256"]
            raise CldrError, "checksum mismatch for #{path.inspect}: " \
                             "expected #{entry['sha256']}, got #{actual} — the sealed " \
                             "package was modified; re-run tools/bake_cldr.rb"
          end
          raw.force_encoding(Encoding::UTF_8)
          deep_freeze(JSON.parse(raw))
        end
      end

      # Locale resolution: exact key first, then subtags stripped from
      # the right ("en-US" → "en"; "zh-Hant-TW" → "zh-Hant" → "zh").
      def resolve(locale, available)
        parts = locale.to_s.tr("_", "-").split("-")
        until parts.empty?
          candidate = parts.join("-")
          return candidate if available.include?(candidate)

          parts.pop
        end
        nil
      end

      def calendar_locales
        Data.fetch(:cldr, "index:calendar_locales") do
          manifest["artifacts"].keys
          .grep(/\Acalendars\/(.+)\.json\z/) { Regexp.last_match(1) }
        end
      end

      def list_locales
        Data.fetch(:cldr, "index:list_locales") do
          load_artifact("list-patterns.json")["locales"].keys
        end
      end

      def rbnf_locales
        Data.fetch(:cldr, "index:rbnf_locales") do
          manifest["artifacts"].keys
          .grep(/\Arbnf\/(.+)\.json\z/) { Regexp.last_match(1) }
        end
      end

      # RBNF rendering through the baked rules: the surface names map to
      # the artifact's roles ("SpelloutRules/spellout-cardinal" paths —
      # the bake resolved the citation ruleset per locale); any other
      # name is looked up explicitly across OrdinalRules then
      # SpelloutRules by CLDR name (leading % prefixes stripped).
      def format_rbnf(number, locale, ruleset, role)
        data = rbnf(locale) or raise CldrError, no_locale_message(locale, "rbnf")
        path = roles_and_groups(data, ruleset, role)
        group_name, set_name = path.split("/", 2)
        groups = Context.current.memo([:cldr, :groups]) { {} }
        group = groups[[locale, group_name]] ||= Rbnf::Group.new(
          data[group_name], locale.to_s
        )
        group.format_number(number, set_name)
      end

      def roles_and_groups(data, ruleset, role)
        roles = data["roles"]
        return roles[role] if ruleset == "spellout-#{role}" && roles[role]

        %w[OrdinalRules SpelloutRules].each do |group_name|
          data[group_name].each_key do |key|
            return "#{group_name}/#{key}" if key.delete_prefix("%").delete_prefix("%") == ruleset
          end
        end
        raise CldrError, "ruleset #{ruleset.inspect} not found for this locale " \
                         "(roles: #{roles.inspect})"
      end

      def no_locale_message(locale, kind)
        "no baked #{kind} data for locale #{locale.inspect} (package carries: " \
          "#{locales.join(', ')}; extend LOCALES in tools/bake_cldr.rb and re-bake)"
      end

      def deep_freeze(obj)
        case obj
        when Hash then obj.each { |_, value| deep_freeze(value) }.freeze
        when Array then obj.each { |value| deep_freeze(value) }.freeze
        else obj.freeze
        end
      end
    end
  end
end
