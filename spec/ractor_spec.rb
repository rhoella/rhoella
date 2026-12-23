# frozen_string_literal: true

require "spec_helper"
require "timeout"
require "json"
require "digest"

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
    safe.call("Rhoella.format options") do
      Rhoella.format("Hi { $name }!", { "name" => "x" }, {}, { use_isolating: false })
    end

    out
  end
end


# The engine from non-main Ractors: the main Ractor publishes the resolved
# data directories and seeds the native core; worker Ractors keep their own
# memo stores, the native extension declares itself Ractor-safe, and the
# reference collation comparator decomposes with a shareable table instead
# of String#unicode_normalize.
RSpec.describe "Rhoella from a non-main Ractor" do
  def ractor_value(probe)
    ractor = Ractor.new(&probe)
    Timeout.timeout(60) do
      defined?(Ractor::Port) ? ractor.value : ractor.take
    end
  end

  before { Rhoella.publish_ractor_state! }

  it "serves the CLDR surfaces in a worker Ractor" do
    probe = proc do
      begin
        symbols = Rhoella.calendar_symbols("en")
        [:ok,
         symbols.nil? ? nil : symbols.keys.first(3),
         Rhoella::Cldr.list(["a", "b"], locale: "en", conj: "and"),
         Rhoella.spellout(3, locale: "en")]
      rescue Exception => e
        [:err, e.class.name, e.message]
      end
    end
    got = ractor_value(probe)
    expect(got[0]).to eq(:ok), got.inspect
    expect(got[1]).to eq(["months", "days", "dayPeriods"])
    expect(got[2]).to eq("a and b")
    expect(got[3]).to eq("three")
  end

  it "serves punctuation, collation and formatting in a worker Ractor" do
    probe = proc do
      begin
        comparison = Rhoella::Native.active? ? Rhoella::Collation.compare("a", "b") : :reference
        [:ok,
         Rhoella::Punctuation.metadata("en")&.dig("scriptCode"),
         comparison,
         Rhoella::Functions::NUMBER.call("1234.5")]
      rescue Exception => e
        [:err, e.class.name, e.message]
      end
    end
    got = ractor_value(probe)
    expect(got[0]).to eq(:ok), got.inspect
    expect(got[1]).to eq("Latn")
    expect(got[2]).to eq(-1) unless got[2] == :reference
    expect(got[3]).to eq("1,234.5")
  end

  it "serves MessageFormat 2 in a worker Ractor (rhoella/rhoella#300)" do
    probe = proc do
      begin
        [:ok,
         Rhoella.mf2_format("Hello { $name }", { "name" => "x" }, locale: "en"),
         Rhoella.mf2_format("{ $n :number }", { "n" => "1234.5" }, locale: "en"),
         Rhoella.mf2_format("{ $name :string }", { "name" => "x" }, locale: "en")]
      rescue Exception => e
        [:err, e.class.name, e.message]
      end
    end
    got = ractor_value(probe)
    expect(got[0]).to eq(:ok), got.inspect
    expect(got[1]).to eq("Hello x")
    expect(got[2]).to eq("1,234.5")
    expect(got[3]).to eq("x")
  end

  it "serves the reference collation comparator in a worker Ractor (rhoella/rhoella#301)" do
    previous = ENV["RHOELLA_ENGINE"]
    ENV["RHOELLA_ENGINE"] = "ruby"
    expected = [
      Rhoella::Collation.compare("ä", "b", locale: "de"),
      Rhoella::Collation.sort_key("ä", locale: "de").bytesize,
      Rhoella::Collation.search("Strasse", "ss", locale: "de")
    ]
    probe = proc do
      begin
        [:ok,
         Rhoella::Collation.compare("ä", "b", locale: "de"),
         Rhoella::Collation.sort_key("ä", locale: "de").bytesize,
         Rhoella::Collation.search("Strasse", "ss", locale: "de")]
      rescue Exception => e
        [:err, e.class.name, e.message]
      end
    end
    got = ractor_value(probe)
    expect(got[0]).to eq(:ok), got.inspect
    expect(got[1..]).to eq(expected)
  ensure
    ENV["RHOELLA_ENGINE"] = previous
  end

  it "canonically decomposes without String#unicode_normalize (rhoella/rhoella#301)" do
    sample = [0x41, 0xC0, 0xC4, 0x1E69, 0x212B, 0xAC00, 0xAC01, 0xD7A3, 0xFB03, 0x2FA1D, 0xFFFE]
    sample.each do |cp|
      expected = [cp].pack("U").unicode_normalize(:nfd).each_codepoint.to_a
      expect(Rhoella::Collation.decompose_codepoint(cp)).to eq(expected), format("U+%04X", cp)
    end
    # Hangul syllables decompose algorithmically, surrogates to themselves
    expect(Rhoella::Collation.decompose_codepoint(0xAC00)).to eq([0x1100, 0x1161])
    expect(Rhoella::Collation.decompose_codepoint(0xD800)).to eq([0xD800])
    expect(Ractor.shareable?(Rhoella::Collation::NFD_DECOMPOSITIONS)).to be(true)

    probe = proc do
      begin
        [:ok, [0xC0, 0x1E69, 0xAC00, 0xD7A3].map { |cp| Rhoella::Collation.decompose_codepoint(cp) }]
      rescue Exception => e
        [:err, e.class.name, e.message]
      end
    end
    got = ractor_value(probe)
    expect(got[0]).to eq(:ok), got.inspect
    expect(got[1]).to eq([0xC0, 0x1E69, 0xAC00, 0xD7A3].map { |cp|
      [cp].pack("U").unicode_normalize(:nfd).each_codepoint.to_a
    })
  end

  it "matches the main Ractor on every public surface" do
    main = RactorSurfaceProbes.run
    expect(main.values.grep(/\AERR/)).to be_empty
    worker = ractor_value(proc { RactorSurfaceProbes.run })
    expect(worker).to eq(main)
  end

  # Parallel worker Ractors: CRuby 4.0 aborts when a shareable Proc
  # (lambda) is called concurrently (rhoella/rhoella#306, the ruby/ruby
  # #21200 class; Ruby 4.1's per-Ractor GC fixes it). The 0.3.70 workaround
  # — shareable Method builtins instead of shareable lambdas — lets the
  # concurrent example run on every supported Ruby.
  it "serves repeated worker Ractors sequentially" do
    main = RactorSurfaceProbes.run
    3.times do
      worker = ractor_value(proc { RactorSurfaceProbes.run })
      expect(worker).to eq(main)
    end
  end

  # rhoella/rhoella#336: the flake showed two shapes — a worker result
  # differing from main, and a worker result that was nil. The worker
  # also returns a digest of its own result computed INSIDE the Ractor:
  # a matching digest with a differing (or nil) transferred Hash means
  # the values were computed identically and the Ractor return-value
  # transfer changed them (a CRuby defect, not an engine race); a
  # mismatching digest means the worker genuinely computed something
  # different under contention.
  it "runs the surface concurrently in four worker Ractors" do
    main = RactorSurfaceProbes.run
    main_digest = Digest::SHA256.hexdigest(JSON.generate(main))
    workers = Array.new(4) do
      Ractor.new do
        out = RactorSurfaceProbes.run
        [Digest::SHA256.hexdigest(JSON.generate(out)), out]
      end
    end
    results = workers.map { |r| Timeout.timeout(180) { defined?(Ractor::Port) ? r.value : r.take } }
    differing = results.each_with_index.flat_map do |res, i|
      next ["worker #{i} returned #{res.inspect} (expected a [digest, Hash] pair)"] unless res.is_a?(Array) && res.size == 2

      digest, worker = res
      next ["worker #{i} computed a different result: digest #{digest} vs main #{main_digest}"] unless digest == main_digest

      next [] if worker == main
      next ["worker #{i} transfer defect: digest matches but the Hash arrived as #{worker.inspect[0, 200]}"] unless worker.is_a?(Hash)

      (worker.keys | main.keys).reject { |k| worker[k] == main[k] }.map do |k|
        "worker #{i} #{k}: #{worker[k].to_s[0, 300]} (main: #{main[k].to_s[0, 300]})"
      end
    end
    expect(differing).to eq([])
    expect(results.uniq.size).to eq(1)
  end
end
