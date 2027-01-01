# frozen_string_literal: true

# The public-surface probe sweep shared by the Ractor specs: every
# probe returns a JSON-able value or an "ERR ..." string (never raises),
# so a worker run and a main run compare as plain data. Loaded by
# spec_helper and by the fresh-process subprocess in
# spec/ractor_conformance_spec.rb.
module RactorSurfaceProbes
  FTL = <<~'FTL'.freeze
    hello = Hello, { $name }!
    unread = You have { $count ->
        [one] one unread message
       *[other] { $count } unread messages
    }
    receipt = Receipt: { NUMBER($total) }
    ordered = { ORDINAL($pos) } place
    joined = { LIST($items) }
    spelled = { SPELLOUT($n) }
    greet = Hello, { $name }!
        .alt = Hi, { $name }!
  FTL

  def self.bundle
    b = Rhoella::Bundle.new(locales: ["en-US"])
    b.add_resource(FTL)
    b
  end

  def self.run
    out = {}
    add = lambda do |name, value|
      out[name] = begin
        JSON.generate(value)
      rescue Exception => e
        "ERR-ENC #{e.class}: #{e.message[0, 100]}"
      end
    end
    safe = lambda do |name, &blk|
      add.call(name, blk.call)
    rescue Exception => e
      out[name] = "ERR #{e.class}: #{e.message[0, 120]}"
    end

    # --- Fluent -----------------------------------------------------------
    safe.call("bundle.hello") { bundle.format("hello", { "name" => "x" }) }
    safe.call("bundle.unread.one") { bundle.format("unread", { "count" => "1" }) }
    safe.call("bundle.attr") { bundle.format("greet", { "name" => "x" }, "alt") }
    safe.call("bundle.NUMBER") { bundle.format("receipt", { "total" => "1234.5" }) }
    safe.call("bundle.ORDINAL") { bundle.format("ordered", { "pos" => "3" }) }
    safe.call("bundle.LIST") { bundle.format("joined", { "items" => %w[a b c] }) }
    safe.call("bundle.SPELLOUT") { bundle.format("spelled", { "n" => "42" }) }
    safe.call("bundle.has_message?") { bundle.has_message?("hello") }
    safe.call("bundle.errors") { bundle.errors.map(&:to_a) }
    safe.call("Rhoella.format") { Rhoella.format("Hi { $name }", { "name" => "y" }, {}) }
    safe.call("Functions::NUMBER") { Rhoella::Functions::NUMBER.call("1234.5") }
    safe.call("Functions::SPELLOUT") { Rhoella::Functions::SPELLOUT.call(42) }
    safe.call("Functions::ORDINAL") { Rhoella::Functions::ORDINAL.call(3) }
    safe.call("Functions::LIST") { Rhoella::Functions::LIST.call(%w[a b]) }

    # --- CLDR locale surfaces ---------------------------------------------
    safe.call("spellout") { Rhoella.spellout(3, locale: "ja") }
    safe.call("ordinal") { Rhoella.ordinal(2, locale: "en") }
    safe.call("rbnf_rulesets") { Rhoella.rbnf_rulesets("ja") }
    safe.call("calendar_symbols") { Rhoella.calendar_symbols("ja") }
    safe.call("display_name") { Rhoella.display_name("de", locale: "ja") }
    safe.call("delimiters") { Rhoella.delimiters("de") }
    safe.call("date_interval_patterns") { Rhoella.date_interval_patterns("en", "yMMMd") }
    safe.call("unit_name") { Rhoella.unit_name("length-meter", locale: "de") }
    safe.call("unit_pattern") { Rhoella.unit_pattern("length-meter", count: 1, locale: "de") }
    safe.call("duration_pattern") { Rhoella.duration_pattern("hm", "en") }
    safe.call("currency_name") { Rhoella.currency_name("USD", "ja") }
    safe.call("currency_symbol") { Rhoella.currency_symbol("USD", "ja") }
    safe.call("currency_pattern") { Rhoella.currency_pattern("USD", count: 1, locale: "en") }
    safe.call("date_pattern") { Rhoella.date_pattern("ja", format: "long") }
    safe.call("date_skeleton") { Rhoella.date_skeleton("ja", "yMMMd") }
    safe.call("date_field_name") { Rhoella.date_field_name("day", "de") }
    safe.call("relative_date") { Rhoella.relative_date("day", -1, "de") }
    safe.call("relative_time_pattern") { Rhoella.relative_time_pattern("hour", count: 1, locale: "en") }
    safe.call("time_zone_name") { Rhoella.time_zone_name("America/New_York", "ja") }
    safe.call("time_zone_exemplar_city") { Rhoella.time_zone_exemplar_city("America/New_York", "ja") }
    safe.call("metazone_name") { Rhoella.metazone_name("America_Eastern", "ja") }
    safe.call("time_zone_formats") { Rhoella.time_zone_formats("ja") }
    safe.call("time_zone_metazone") { Rhoella.time_zone_metazone("America/New_York") }
    safe.call("plural_category") { Rhoella.plural_category(1, "en") }
    safe.call("plural_range") { Rhoella.plural_range(1, 2, "de") }
    safe.call("week_data") { Rhoella.week_data("en") }
    safe.call("measurement_data") { Rhoella.measurement_data("en") }
    safe.call("subdivision_names") { Rhoella.subdivision_names("en") }
    safe.call("subdivision_name") { Rhoella.subdivision_name("gbeng", "en") }
    safe.call("number_patterns") { Rhoella.number_patterns("en") }
    safe.call("locale_display_pattern") { Rhoella.locale_display_pattern("en") }
    safe.call("currency_fraction") { Rhoella.currency_fraction("JPY") }
    safe.call("calendar_preference") { Rhoella.calendar_preference("en") }
    safe.call("time_data") { Rhoella.time_data("en") }
    safe.call("day_period_rules") { Rhoella.day_period_rules("en") }
    safe.call("unit_preferences") { Rhoella.unit_preferences("en") }
    safe.call("parent_locale") { Rhoella.parent_locale("en-GB") }
    safe.call("collation_parent") { Rhoella.collation_parent("de-AT") }
    safe.call("maximize_locale") { Rhoella.maximize_locale("en") }
    safe.call("minimize_locale") { Rhoella.minimize_locale("en-US") }
    safe.call("canonical_locale") { Rhoella.canonical_locale("ja") }
    safe.call("numbering_system") { Rhoella.numbering_system("latn") }
    safe.call("numbering_systems") { Rhoella.numbering_systems.keys }
    safe.call("default_numbering_system") { Rhoella.default_numbering_system("hi") }
    safe.call("other_numbering_systems") { Rhoella.other_numbering_systems("hi") }
    safe.call("windows_zone") { Rhoella.windows_zone("Eastern Standard Time") }
    safe.call("windows_zones") { Rhoella.windows_zones.keys.first(5) }
    safe.call("windows_zone_name") { Rhoella.windows_zone_name("America/New_York") }
    safe.call("character_fallbacks") { Rhoella.character_fallbacks.keys.first(5) }
    safe.call("language_matching") { Rhoella.language_matching.keys.first(5) }
    safe.call("language_match_distance") { Rhoella.language_match_distance("de-AT", %w[de en]) }
    safe.call("grammatical_data") { Rhoella.grammatical_data.keys }
    safe.call("grammatical_features") { Rhoella.grammatical_features("de") }
    safe.call("grammatical_derivations") { Rhoella.grammatical_derivations("de") }
    safe.call("person_list_gender") { Rhoella.person_list_gender("de") }
    safe.call("bcp47_keywords") { Rhoella.bcp47_keywords.keys.first(4) }
    safe.call("bcp47_keyword") { Rhoella.bcp47_keyword("ca") }
    safe.call("zone_alias") { Rhoella.zone_alias("America/New_York") }
    safe.call("person_names") { Rhoella.person_names("de") }
    safe.call("person_name_order") { Rhoella.person_name_order("de") }
    safe.call("person_name_pattern") { Rhoella.person_name_pattern("de") }
    safe.call("locale_keywords") { Rhoella.locale_keywords("de") }
    safe.call("segmentations") { Rhoella.segmentations("en").keys.first(4) }
    safe.call("sentence_suppressions") { Rhoella.sentence_suppressions("en") }
    safe.call("grapheme_boundaries") { Rhoella.grapheme_boundaries("a\u0301b👨‍👩‍👧‍👦") }
    safe.call("word_boundaries") { Rhoella.word_boundaries("Hello, world! 3.14") }
    safe.call("sentence_boundaries") { Rhoella.sentence_boundaries("Hi. Bye! Yes?") }
    safe.call("line_break_opportunities") { Rhoella.line_break_opportunities("ab cd", locale: "ja") }
    safe.call("segment") { Rhoella.segment("héllo", :grapheme) }
    safe.call("transliterate") { Rhoella.transliterate("Привет мир", "Cyrillic-Latin") }
    safe.call("transliterate_nfkc") { Rhoella.transliterate("\uFB01\u2460\uFF21", "NFKC") }
    safe.call("transliterate_nfkd") { Rhoella.transliterate("\uFB01\u3378", "NFKD") }
    safe.call("cldr_normalization") { Rhoella::Cldr.normalization["unicode_version"] }
    safe.call("case_map") { Rhoella.case_map("straße İ", "upper", locale: "tr") }
    safe.call("case_map_title") { Rhoella.case_map("hello world", "title") }
    safe.call("case_map_fold") { Rhoella.case_map("Straße", "fold") }
    safe.call("qa_catalog") do
      Rhoella.qa_catalog("greet = Hi { $name }\n", "greet = Salut { $total }\n",
                         source_locale: "en", target_locale: "pl")
    end
    safe.call("diff_catalog") { Rhoella.diff_catalog("a = one\nb = two\n", "a = one\nc = three\n") }
    safe.call("pseudo_localize") { Rhoella.pseudo_localize("Hi { $name }") }
    safe.call("script_metadata") { Rhoella.script_metadata("Latn") }
    safe.call("territory_info") { Rhoella.territory_info("DE") }
    safe.call("primary_zone") { Rhoella.primary_zone("DE") }
    safe.call("calendar_data") { Rhoella.calendar_data("gregorian") }
    safe.call("code_mappings") { Rhoella.code_mappings("AD") }
    safe.call("language_group") { Rhoella.language_group("gem") }
    safe.call("language_groups") { Rhoella.language_groups("en") }
    safe.call("transform_lookup") { Rhoella.transform_lookup("Latin-Cyrillic") }
    safe.call("transforms") { Rhoella.transforms.length }
    safe.call("convert_unit") { Rhoella.convert_unit(1, from: "kilometer", to: "mile") }
    safe.call("convert_unit_to_parts") { Rhoella.convert_unit_to_parts(1.88, from: "meter", to: "foot-and-inch") }
    safe.call("convert_unit_to_preferred") { Rhoella.convert_unit_to_preferred(1.88, from: "meter", locale: "en-US", usage: "person-height") }
    safe.call("unit_quantity") { Rhoella.unit_quantity("kilometer") }
    safe.call("unit_gender") { Rhoella.unit_gender("length-meter", "de") }
    safe.call("unit_grammatical_pattern") { Rhoella.unit_grammatical_pattern("length-meter", count: 1, locale: "de", grammatical_case: "dative") }
    safe.call("emoji_derived_annotations") { Rhoella.emoji_derived_annotations("en").keys.first(4) }
    safe.call("emoji_derived_annotation") { Rhoella.emoji_derived_annotation("😀", "en") }
    safe.call("emoji_annotations") { Rhoella.emoji_annotations("en").keys.first(4) }
    safe.call("emoji_annotation") { Rhoella.emoji_annotation("😀", "en") }
    safe.call("locale_layout") { Rhoella.locale_layout("en") }
    safe.call("context_transforms") { Rhoella.context_transforms("en").keys.first(4) }
    safe.call("character_labels") { Rhoella.character_labels("en").keys.first(4) }
    safe.call("typographic_names") { Rhoella.typographic_names("en").keys.first(4) }
    safe.call("exemplar_characters") { Rhoella.exemplar_characters("en") }
    safe.call("compact_decimal_formats") { Rhoella.compact_decimal_formats("en") }
    safe.call("compact_decimal_pattern") { Rhoella.compact_decimal_pattern("en", 1000, count: "one", style: "short") }
    safe.call("currency_spacing") { Rhoella.currency_spacing("en") }
    safe.call("number_symbols_for") { Rhoella.number_symbols_for("hi", "deva") }
    safe.call("rg_scope") { Rhoella.rg_scope.first(4) }
    safe.call("list") { Rhoella.list(%w[a b], locale: "ja") }
    safe.call("number_symbols") { Rhoella.number_symbols("hi") }
    safe.call("number_format") { Rhoella.number_format("hi") }

    # --- Punctuation -------------------------------------------------------
    safe.call("punctuation") { Rhoella.punctuation("en") }
    safe.call("punctuation.metadata") { Rhoella::Punctuation.metadata("de") }
    safe.call("punctuation.locales") { Rhoella::Punctuation.locales }

    # --- Collation (native path when active) ------------------------------
    safe.call("collation.compare") { Rhoella::Collation.compare("ä", "b", locale: "de") }
    safe.call("collation.sort_key") { Rhoella::Collation.sort_key("ä", locale: "de").bytesize }
    safe.call("collation.search") { Rhoella::Collation.search("Strasse", "ss", locale: "de") }
    safe.call("collation.options") { Rhoella::Collation.compare("a-b", "ab", locale: "en", ignore_punctuation: true) }

    # --- MF2 ---------------------------------------------------------------
    safe.call("mf2.plain") { Rhoella.mf2_format("Hello { $name }", { "name" => "x" }, locale: "en") }
    safe.call("mf2.number") { Rhoella.mf2_format("{ $n :number }", { "n" => "1234.5" }, locale: "en") }
    safe.call("mf2.string") { Rhoella.mf2_format("{ $name :string }", { "name" => "x" }, locale: "en") }

    # --- CST ---------------------------------------------------------------
    safe.call("cst.parse") do
      doc = Rhoella::CST.parse("k = v\nj = { $x }\n")
      [doc.entries.size, doc.entries.map(&:kind)]
    end
    safe.call("cst.print") { Rhoella::CST.print(Rhoella::CST.parse("k = v\n")) }
    safe.call("cst.diagnostics") { Rhoella::CST.diagnostics("= broken").map { |d| [d.type, d.line, d.column] } }
    safe.call("cst.stream") do
      stream = Rhoella::CST::Stream.new
      emitted = stream.feed("k = v\nj = w\n")
      tail = stream.finish
      [emitted.size + tail.size, (emitted + tail).map(&:kind)]
    end

    # --- the rest of the public surface -----------------------------------
    safe.call("character_fallback") { Rhoella.character_fallback("U+00AD") }
    safe.call("character_label") { Rhoella.character_label("en", "digits") }
    safe.call("character_label_pattern") { Rhoella.character_label_pattern("en", "strokes_count_one") }
    safe.call("code_pattern") { Rhoella.code_pattern(:language, "en-US") }
    safe.call("context_transform") { Rhoella.context_transform("fr", "languages", "ui_list_or_menu") }
    safe.call("coordinate_unit_name") { Rhoella.coordinate_unit_name("en", form: "long") }
    safe.call("coordinate_unit_pattern") { Rhoella.coordinate_unit_pattern("north", "en", form: "long") }
    safe.call("date_interval_pattern") { Rhoella.date_interval_pattern("en-US", "yMMMd", "d") }
    safe.call("day_period") { Rhoella.day_period("00:00", "en") }
    safe.call("interval_format_fallback") { Rhoella.interval_format_fallback("en-US") }
    safe.call("subdivision_alias") { Rhoella.subdivision_alias("cn11") }
    safe.call("subdivision_contains") { Rhoella.subdivision_contains("GB") }
    safe.call("subdivision_container") { Rhoella.subdivision_container("usak") }
    safe.call("subdivision_containment") { Rhoella.subdivision_containment.keys.first(5) }
    safe.call("territory_containment") { Rhoella.territory_containment("001") }
    safe.call("territory_contains") { Rhoella.territory_contains("001") }
    safe.call("territory_containers") { Rhoella.territory_containers("US") }
    safe.call("typographic_name") { Rhoella.typographic_name("en", "ital") }
    safe.call("unit_compound_pattern") { Rhoella.unit_compound_pattern("per", locale: "en", form: "short") }
    safe.call("unit_preference") { Rhoella.unit_preference("length", "en") }
    safe.call("unit_sequence") { Rhoella.unit_sequence(["1 h", "2 min"], locale: "fr") }
    safe.call("punctuation.variant") { Rhoella.punctuation("jpn-Jpan", variant: :koumbun) }
    safe.call("punctuation.resolve") { Rhoella::Punctuation.resolve("zh", script: "Hant", region: "HK") }
    safe.call("bundle.register") do
      b = Rhoella::Bundle.new(locales: ["en-US"])
      b.register("SUM", ->(*args) { args.join("+") })
      b.add_resource("total = { SUM(1, 2) }")
      b.format("total")
    end
    safe.call("NUMBER options") do
      Rhoella.format("N { NUMBER($n, maximumFractionDigits: 1) }", { "n" => "3.14159" }, {}, { use_isolating: false })
    end
    safe.call("NUMBER extended options") do
      Rhoella.format("N { NUMBER($n, style: \"currency\", currency: \"USD\") } { NUMBER($c, notation: \"compact\") }",
                     { "n" => "1234.5", "c" => 1234 }, {}, { use_isolating: false })
    end
    safe.call("DATETIME") do
      Rhoella.format("D { DATETIME($d, dateStyle: \"medium\") }", { "d" => "2026-12-30" }, {},
                     { use_isolating: false })
    end
    safe.call("Rhoella.format options") do
      Rhoella.format("Hi { $name }!", { "name" => "x" }, {}, { use_isolating: false })
    end
    safe.call("migrate.icu_mf1") do
      r = Rhoella::Migrate.icu_mf1("{n, plural, one {# item} other {# items}}")
      [r.text, r.arguments, r.losses.length]
    end
    safe.call("xliff.roundtrip") do
      ex = Rhoella::Xliff.export("m = Hi { $who }, { $n ->\n    [one] one\n   *[other] many\n}\n", format: :ftl)
      im = Rhoella::Xliff.import(ex.text, format: :ftl)
      [im.text, ex.losses.length, im.losses.length]
    end

    out
  end
end
