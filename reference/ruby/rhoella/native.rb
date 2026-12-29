# frozen_string_literal: true

# The Rust-core binding (rhoella#31/#32, the owner ruling 2026-12-05:
# rhoella-rs is the engine, the Ruby leg is a runtime over it, built
# with magnus). The extension is optional at runtime: when it is not
# installed the Ruby reference remains the engine, so the gem's public
# API never breaks. RHOELLA_ENGINE=ruby forces the reference (the
# conformance-vector generator is the arbiter and does exactly that).

require "json"

module Rhoella
  module Native
    # Every failed load attempt's message, in order — the first is the most
    # specific (e.g. "incompatible ABI version of binary" from the versioned
    # bundle of the installed platform gem); see load_error.
    LOAD_ERRORS = []
    AVAILABLE = begin
      # The installed platform gem carries a versioned extension
      # (lib/rhoella/<major.minor>/rhoella_native); the source gem and
      # the dev build put it at lib/rhoella/rhoella_native. Then the dev
      # bundle in lib/rhoella_native.
      ruby_version = RUBY_VERSION.split(".").take(2).join(".")
      begin
        require "rhoella/#{ruby_version}/rhoella_native"
        true
      rescue LoadError => e
        LOAD_ERRORS << e.message
        begin
          require "rhoella/rhoella_native"
          true
        rescue LoadError => e2
          LOAD_ERRORS << e2.message
          begin
            require_relative "../../../lib/rhoella_native/rhoella_native"
            true
          rescue LoadError => e3
            LOAD_ERRORS << e3.message
            begin
              require "rhoella_native/rhoella_native"
              true
            rescue LoadError => e4
              LOAD_ERRORS << e4.message
              false
            end
          end
        end
      end
    end
    LOAD_ERRORS.freeze

    ERRORS = {
      "ParseError" => Rhoella::ParseError,
      "ResolutionError" => Rhoella::ResolutionError,
      "FunctionError" => Rhoella::FunctionError,
      "CldrError" => Rhoella::CldrError,
      "UnsupportedRuleError" => Rhoella::Error,
      "ProfileError" => Rhoella::Error
    }.freeze
    class << self
      def available?
        AVAILABLE
      end

      # The first load error when the extension did not load (nil when it
      # loaded) — e.g. an ABI-rejected bundle on a Ruby the binary was not
      # built for (rhoella/rhoella#342).
      def load_error
        AVAILABLE ? nil : LOAD_ERRORS.first
      end

      # The engine in effect: "rust" when the binding is installed and
      # not explicitly disabled, "ruby" otherwise.
      def active?
        AVAILABLE && ENV.fetch("RHOELLA_ENGINE", "rust") != "ruby"
      end

      def engine
        active? ? "rust" : "ruby"
      end

      # How the native extension was built (rhoella/rhoella#395): the rustc
      # release, commit and date, the cargo target triple and profile, the
      # locked rhoella core version, and the magnus version (with whether it
      # is the vendored [patch.crates-io] build). A frozen Record; nil when
      # the extension is not loaded (the pure-Ruby reference engine).
      def build_info
        return nil unless AVAILABLE

        Rhoella::Record.wrap(parse(RhoellaNative.build_info))
      end

      # The explicit seam (Cldr.data_path= / Collation.data_path=): point
      # the core at a package directory; nil detaches it. The directory
      # the core reads is global read-only configuration — tracked in the
      # shared data layer as Data.dir(:core), not in a module ivar.
      def set_data_dir(path)
        Data.main_only!("Rhoella::Native.set_data_dir")
        dir = path && File.expand_path(path)
        Data.set_dir(:core, dir)
        RhoellaNative::Cldr.set_data_dir(dir&.to_s) if AVAILABLE
      end

      def release
        invoke(cldr, :release)
      end

      def locales
        parse(invoke(cldr, :locales))
      end

      def verify
        invoke(cldr, :verify)
      end

      def plural_rules(locale, type = :cardinal)
        parse(invoke(cldr, :plural_rules, locale.to_s, type.to_s))
      end

      def plural_category(number, locale = "en-US", type = :cardinal)
        invoke(cldr, :plural_category, number.to_s, locale.to_s, type.to_s)
      end

      def plural_range(start, stop, locale = "en-US")
        invoke(cldr, :plural_range, start.to_s, stop.to_s, locale.to_s)
      end

      def week_data(locale = "en-US")
        parse(invoke(cldr, :week_data, locale.to_s))
      end

      def measurement_data(locale = "en-US")
        parse(invoke(cldr, :measurement_data, locale.to_s))
      end

      def locale_layout(locale = "en-US")
        parse(invoke(cldr, :locale_layout, locale.to_s))
      end

      def context_transforms(locale = "en-US")
        parse(invoke(cldr, :context_transforms, locale.to_s))
      end

      def context_transform(locale, usage, context)
        invoke(cldr, :context_transform, locale.to_s, usage.to_s, context.to_s)
      end

      def character_labels(locale = "en-US")
        parse(invoke(cldr, :character_labels, locale.to_s))
      end

      def character_label(locale, key)
        invoke(cldr, :character_label, locale.to_s, key.to_s)
      end

      def character_label_pattern(locale, key)
        invoke(cldr, :character_label_pattern, locale.to_s, key.to_s)
      end

      def typographic_names(locale = "en-US")
        parse(invoke(cldr, :typographic_names, locale.to_s))
      end

      def typographic_name(locale, code)
        invoke(cldr, :typographic_name, locale.to_s, code.to_s)
      end

      def exemplar_characters(locale = "en-US")
        parse(invoke(cldr, :exemplar_characters, locale.to_s))
      end

      def compact_decimal_formats(locale = "en-US")
        parse(invoke(cldr, :compact_decimal_formats, locale.to_s))
      end

      def compact_decimal_pattern(locale, magnitude, count: "other", style: "short")
        invoke(cldr, :compact_decimal_pattern, locale.to_s, magnitude.to_s, count.to_s, style.to_s)
      end

      def currency_spacing(locale = "en-US")
        parse(invoke(cldr, :currency_spacing, locale.to_s))
      end

      def number_symbols_for(locale, numbering_system = "latn")
        parse(invoke(cldr, :number_symbols_for, locale.to_s, numbering_system.to_s))
      end

      def rg_scope
        parse(invoke(cldr, :rg_scope))
      end

      def currency_fraction(code)
        parse(invoke(cldr, :currency_fraction, code.to_s))
      end

      def calendar_preference(locale = "en-US")
        parse(invoke(cldr, :calendar_preference, locale.to_s))
      end

      def time_data(locale = "en-US")
        parse(invoke(cldr, :time_data, locale.to_s))
      end

      def day_period_rules(locale = "en-US")
        parse(invoke(cldr, :day_period_rules, locale.to_s))
      end

      def day_period(time, locale = "en-US", type = :format)
        invoke(cldr, :day_period, time.to_s, locale.to_s, type.to_s)
      end

      def unit_preferences(locale = "en-US")
        parse(invoke(cldr, :unit_preferences, locale.to_s))
      end

      def unit_preference(category, locale = "en-US", usage = "default")
        parse(invoke(cldr, :unit_preference, category.to_s, locale.to_s, usage.to_s))
      end

      def parent_locale(locale = "en-US")
        invoke(cldr, :parent_locale, locale.to_s)
      end

      def collation_parent(locale = "en-US")
        invoke(cldr, :collation_parent, locale.to_s)
      end

      def maximize_locale(locale = "en-US")
        invoke(cldr, :maximize_locale, locale.to_s)
      end

      def minimize_locale(locale = "en-US", favor = "region")
        invoke(cldr, :minimize_locale, locale.to_s, favor.to_s)
      end

      def canonical_locale(locale = "en-US")
        invoke(cldr, :canonical_locale, locale.to_s)
      end

      def numbering_system(code)
        parse(invoke(cldr, :numbering_system, code.to_s))
      end

      def numbering_systems
        parse(invoke(cldr, :numbering_systems))
      end

      def default_numbering_system(locale = "en-US")
        invoke(cldr, :default_numbering_system, locale.to_s)
      end

      def other_numbering_systems(locale = "en-US")
        parse(invoke(cldr, :other_numbering_systems, locale.to_s))
      end

      def territory_containment(code)
        parse(invoke(cldr, :territory_containment, code.to_s))
      end

      def territory_contains(code)
        parse(invoke(cldr, :territory_contains, code.to_s))
      end

      def territory_containers(code)
        parse(invoke(cldr, :territory_containers, code.to_s))
      end

      def windows_zone(windows_id, territory = "001")
        parse(invoke(cldr, :windows_zone, windows_id.to_s, territory.to_s))
      end

      def windows_zones
        parse(invoke(cldr, :windows_zones))
      end

      def windows_zone_name(iana_id)
        invoke(cldr, :windows_zone_name, iana_id.to_s)
      end

      def subdivision_contains(code)
        parse(invoke(cldr, :subdivision_contains, code.to_s))
      end

      def subdivision_container(code)
        invoke(cldr, :subdivision_container, code.to_s)
      end

      def subdivision_containment
        parse(invoke(cldr, :subdivision_containment))
      end

      def character_fallback(code)
        parse(invoke(cldr, :character_fallback, code.to_s))
      end

      def character_fallbacks
        parse(invoke(cldr, :character_fallbacks))
      end

      def language_matching
        parse(invoke(cldr, :language_matching))
      end

      def language_match_distance(desired, supported)
        invoke(cldr, :language_match_distance, desired.to_s, supported.to_s)
      end

      def grammatical_data
        parse(invoke(cldr, :grammatical_data))
      end

      def grammatical_features(locale = "en-US")
        parse(invoke(cldr, :grammatical_features, locale.to_s))
      end

      def grammatical_derivations(locale = "en-US")
        parse(invoke(cldr, :grammatical_derivations, locale.to_s))
      end

      def person_list_gender(locale = "en-US")
        invoke(cldr, :person_list_gender, locale.to_s)
      end

      def bcp47_keywords
        parse(invoke(cldr, :bcp47_keywords))
      end

      def bcp47_keyword(key)
        parse(invoke(cldr, :bcp47_keyword, key.to_s))
      end

      def subdivision_alias(code)
        parse(invoke(cldr, :subdivision_alias, code.to_s))
      end

      def zone_alias(zone_id)
        parse(invoke(cldr, :zone_alias, zone_id.to_s))
      end

      def person_names(locale = "en-US")
        parse(invoke(cldr, :person_names, locale.to_s))
      end

      def person_name_order(locale = "en-US")
        invoke(cldr, :person_name_order, locale.to_s)
      end

      def person_name_pattern(locale, order = nil, length = nil, usage = nil, formality = nil)
        invoke(cldr, :person_name_pattern, locale.to_s, order, length, usage, formality)
      end

      def locale_keywords(locale = "en-US")
        parse(invoke(cldr, :locale_keywords, locale.to_s))
      end

      def segmentations(locale = "en-US")
        parse(invoke(cldr, :segmentations, locale.to_s))
      end

      def sentence_suppressions(locale = "en-US")
        parse(invoke(cldr, :sentence_suppressions, locale.to_s))
      end

      def unit_gender(unit, locale = "en-US", form: "long")
        invoke(cldr, :unit_gender, unit.to_s, locale.to_s, form.to_s)
      end

      def unit_grammatical_pattern(unit, count, locale = "en-US", form: "long", grammatical_case: nil)
        invoke(cldr, :unit_grammatical_pattern, unit.to_s, count.to_s, locale.to_s,
               form.to_s, grammatical_case.to_s)
      end

      def emoji_derived_annotation(emoji, locale = "en-US")
        parse(invoke(cldr, :emoji_derived_annotation, emoji.to_s, locale.to_s))
      end

      def emoji_derived_annotations(locale = "en-US")
        parse(invoke(cldr, :emoji_derived_annotations, locale.to_s))
      end

      def emoji_annotation(emoji, locale = "en-US")
        parse(invoke(cldr, :emoji_annotation, emoji.to_s, locale.to_s))
      end

      def emoji_annotations(locale = "en-US")
        parse(invoke(cldr, :emoji_annotations, locale.to_s))
      end

      def calendar_symbols(locale, calendar = :gregorian)
        parse(invoke(cldr, :calendar_symbols, locale.to_s, calendar.to_s))
      end

      def list_patterns
        parse(invoke(cldr, :list_patterns))
      end

      def list(items, locale = "en-US", conj: "and", style: "standard")
        invoke(cldr, :list, JSON.generate(items), locale.to_s, conj.to_s, style.to_s)
      end

      def number_symbols(locale)
        parse(invoke(cldr, :number_symbols, locale.to_s))
      end

      def number_format(locale)
        parse(invoke(cldr, :number_format, locale.to_s))
      end

      def number_patterns(locale)
        parse(invoke(cldr, :number_patterns, locale.to_s))
      end

      def rbnf(locale)
        parse(invoke(cldr, :rbnf, locale.to_s))
      end

      def display_name(code, locale = "en-US", kind: :language)
        invoke(cldr, :display_name, code.to_s, locale.to_s, kind.to_s)
      end

      def code_pattern(kind, locale = "en-US")
        invoke(cldr, :code_pattern, kind.to_s, locale.to_s)
      end

      def locale_display_pattern(locale)
        parse(invoke(cldr, :locale_display_pattern, locale.to_s))
      end

      def subdivision_names(locale)
        parse(invoke(cldr, :subdivision_names, locale.to_s))
      end

      def subdivision_name(code, locale = "en-US")
        invoke(cldr, :subdivision_name, code.to_s, locale.to_s)
      end

      def unit_name(unit, locale = "en-US", form: "long")
        invoke(cldr, :unit_name, unit.to_s, locale.to_s, form.to_s)
      end

      def unit_pattern(unit, count, locale = "en-US", form: "long")
        invoke(cldr, :unit_pattern, unit.to_s, count.to_s, locale.to_s, form.to_s)
      end

      def unit_compound_pattern(compound, count, locale = "en-US", form: "long")
        invoke(cldr, :unit_compound_pattern, compound.to_s,
               count&.to_s, locale.to_s, form.to_s)
      end

      def unit_sequence(items, locale = "en-US", form: "long")
        invoke(cldr, :unit_sequence, JSON.generate(Array(items).map(&:to_s)), locale.to_s, form.to_s)
      end

      def duration_pattern(type, locale = "en-US")
        invoke(cldr, :duration_pattern, type.to_s, locale.to_s)
      end

      def coordinate_unit_name(locale = "en-US", form: "long")
        invoke(cldr, :coordinate_unit_name, locale.to_s, form.to_s)
      end

      def coordinate_unit_pattern(direction, locale = "en-US", form: "long")
        invoke(cldr, :coordinate_unit_pattern, direction.to_s, locale.to_s, form.to_s)
      end

      def currency_name(code, locale = "en-US")
        invoke(cldr, :currency_name, code.to_s, locale.to_s)
      end

      def currency_symbol(code, locale = "en-US", form: "standard")
        invoke(cldr, :currency_symbol, code.to_s, locale.to_s, form.to_s)
      end

      def currency_pattern(code, count, locale = "en-US")
        invoke(cldr, :currency_pattern, code.to_s, count.to_s, locale.to_s)
      end

      def delimiters(locale)
        parse(invoke(cldr, :delimiters, locale.to_s))
      end

      def date_interval_patterns(locale, skeleton)
        parse(invoke(cldr, :date_interval_patterns, locale.to_s, skeleton.to_s))
      end

      def date_interval_pattern(locale, skeleton, greatest_difference)
        invoke(cldr, :date_interval_pattern, locale.to_s, skeleton.to_s,
               greatest_difference.to_s)
      end

      def interval_format_fallback(locale)
        invoke(cldr, :interval_format_fallback, locale.to_s)
      end

      def date_pattern(locale = "en-US", kind = "date", format = "long")
        invoke(cldr, :date_pattern, locale.to_s, kind.to_s, format.to_s)
      end

      def date_skeleton(locale = "en-US", skeleton)
        invoke(cldr, :date_skeleton, locale.to_s, skeleton.to_s)
      end

      def date_field_name(field, locale = "en-US")
        invoke(cldr, :date_field_name, field.to_s, locale.to_s)
      end

      def relative_date(field, offset, locale = "en-US")
        # The binding takes an i32; the exact relatives are keyed by
        # canonical integer offsets, and anything else ("01", "abc") is
        # a lookup miss through the reference — mirror it here.
        string = offset.to_s
        return unless string.match?(/\A-?(?:0|[1-9]\d*)\z/)

        invoke(cldr, :relative_date, field.to_s, string.to_i, locale.to_s)
      end

      def relative_time_pattern(field, count, locale = "en-US", direction = "future")
        invoke(cldr, :relative_time_pattern, field.to_s, count.to_s,
               locale.to_s, direction.to_s)
      end

      def time_zone_name(zone, locale = "en-US", width: "long", kind: "generic")
        invoke(cldr, :time_zone_name, zone.to_s, locale.to_s, width.to_s, kind.to_s)
      end

      def time_zone_exemplar_city(zone, locale = "en-US")
        invoke(cldr, :time_zone_exemplar_city, zone.to_s, locale.to_s)
      end

      def metazone_name(metazone, locale = "en-US", width: "long", kind: "generic")
        invoke(cldr, :metazone_name, metazone.to_s, locale.to_s, width.to_s, kind.to_s)
      end

      def time_zone_formats(locale = "en-US")
        parse(invoke(cldr, :time_zone_formats, locale.to_s))
      end

      def time_zone_metazone(zone)
        invoke(cldr, :time_zone_metazone, zone.to_s)
      end

      def spellout(number, locale = "en-US", ruleset = "spellout-cardinal")
        if number.is_a?(Integer)
          invoke(cldr, :spellout, number, locale.to_s, ruleset.to_s)
        else
          invoke(cldr, :spellout_decimal, number.to_s, locale.to_s, ruleset.to_s)
        end
      end

      def ordinal(number, locale = "en-US", ruleset = "spellout-ordinal")
        if number.is_a?(Integer)
          invoke(cldr, :ordinal, number, locale.to_s, ruleset.to_s)
        else
          invoke(cldr, :ordinal_decimal, number.to_s, locale.to_s, ruleset.to_s)
        end
      end

      def rbnf_rulesets(locale = "en-US")
        parse(invoke(cldr, :rbnf_rulesets, locale.to_s))
      end

      def collation_sort_key(input, locale: nil, options: nil)
        invoke(collation, :sort_key, input.to_s, locale&.to_s, collation_options_json(options))
      end

      def collation_compare(a, b, locale: nil, options: nil)
        invoke(collation, :compare, a.to_s, b.to_s, locale&.to_s,
               collation_options_json(options))
      end

      def collation_search(haystack, needle, locale: nil, options: nil)
        result = invoke(collation, :search, haystack.to_s, needle.to_s, locale&.to_s,
                        collation_options_json(options))
        result && [result[0].to_i, result[1].to_i]
      end

      def collation_options_json(options)
        return nil if options.nil?

        JSON.generate(options.transform_keys(&:to_s)
                             .transform_values { |value| value.is_a?(Symbol) ? value.to_s : value })
      end
      private :collation_options_json

      def format(pattern, vars, messages, locale = "en-US", use_isolating: false)
        invoke(fluent, :format_with_options, pattern.to_s,
               JSON.generate(vars.transform_values(&:to_s)), JSON.generate(messages),
               locale.to_s, use_isolating)
      end

      # Seed the native core and publish every surface's resolved package
      # directory for non-main Ractors. Call in the main Ractor before
      # spawning worker Ractors.
      def publish_ractor_state!
        return unless Ractor.current == Ractor.main

        Rhoella::Cldr.publish_ractor_state!
        Rhoella::Punctuation.publish_ractor_state!
        Rhoella::Collation.publish_ractor_state!
        seed(Rhoella::Cldr)
        seed(Rhoella::Collation)
        nil
      end

      private

      def cldr
        seed(Rhoella::Cldr)
        RhoellaNative::Cldr
      end

      def collation
        seed(Rhoella::Collation)
        RhoellaNative::Collation
      end

      # The core reads ONE package directory — the one set explicitly
      # above, else RHOELLA_CLDR_DATA — and knows nothing of an installed
      # gem. The modules' data_path= covers the explicit arm only, so
      # before a bound call hand the core the package the Ruby reference
      # resolves for that surface (explicit path → installed rhoella-cldr
      # gem → ENV). Pointed only when a directory resolves and it moved:
      # the core's set_data_dir drops every cache, and an unresolved
      # surface leaves the core to its own ENV arm (or its own error).
      def seed(mod)
        # Only the main Ractor seeds the core: the data dir is a process-
        # wide setting and a worker cannot write the shared data layer.
        return if Ractor.current != Ractor.main

        dir = mod.resolved_package_dir
        set_data_dir(dir) if dir && dir != Data.dir(:core)
      end

      def fluent
        RhoellaNative::Fluent
      end

      def parse(json)
        deep_freeze(json && JSON.parse(json))
      end

      # The sealed package is immutable; the binding returns freshly
      # parsed JSON, so freeze it to the reference's contract.
      def deep_freeze(value)
        case value
        when Hash then value.each_value { |item| deep_freeze(item) }
        when Array then value.each { |item| deep_freeze(item) }
        end
        value.freeze
      end

      # The binding raises a Ruby RuntimeError carrying the core's error
      # kind; re-raise it as the engine's public error class with the
      # reference's messages for the data-source failures.
      def invoke(mod, name, *args)
        mod.public_send(name, *args)
      rescue RuntimeError => e
        kind = e.message[/\A([A-Za-z]+Error):/, 1]
        message = e.message.sub(/\A(?:[A-Za-z]+Error: )+/, "")
        raise(error_class(kind, mod, message), translate(message))
      end

      def error_class(kind, mod, message)
        return Rhoella::Collation::Error if mod.equal?(RhoellaNative::Collation) ||
                                             message.include?("checksum mismatch for \"collation/")
        return Rhoella::Rbnf::UnsupportedRuleError if kind == "UnsupportedRuleError"

        ERRORS.fetch(kind, Rhoella::Error)
      end

      # The core names the manifest read; the reference names the
      # package state. Keep the public hints.
      def translate(message)
        if (match = message.match(/cannot read manifest\.json from "([^"]+)"/))
          path = match[1]
          return File.exist?(path) ? "the CLDR data path #{path.inspect} carries no " \
                                      "manifest.json — not a sealed package" \
                                    : Rhoella::Cldr::MISSING_PACKAGE_MESSAGE
        end
        return Rhoella::Cldr::MISSING_PACKAGE_MESSAGE if message.include?("no CLDR data available")

        message
      end
    end
  end
end
