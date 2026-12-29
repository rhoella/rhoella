# frozen_string_literal: true

require "json"
require "spec_helper"

# The Rust-core binding (rhoella#31, the owner ruling 2026-12-05): the
# same engine behind the Ruby runtime. This gate runs wherever the
# magnus extension is built; the pure-reference suite is unchanged.
RSpec.describe "the Rust engine binding", if: Rhoella::Native.available? do
  it "selects the engine from RHOELLA_ENGINE" do
    if ENV["RHOELLA_ENGINE"] == "ruby"
      expect(Rhoella::Native).not_to be_active
      expect(Rhoella::Native.engine).to eq("ruby")
    else
      expect(Rhoella::Native).to be_active
      expect(Rhoella::Native.engine).to eq("rust")
    end
  end

  it "verifies the sealed package through the core" do
    expect(Rhoella::Native.verify).to be(true)
    expect(Rhoella::Native.release).to eq(Rhoella::Cldr.release)
    expect(Rhoella::Native.locales).to eq(Rhoella::Cldr.locales)
  end

  it "matches the reference spellout, ordinal and list surfaces" do
    %w[en fr de ja zh ru].each do |locale|
      [0, 1, 2, 5, 21, 100, 1234].each do |number|
        expect(Rhoella::Native.spellout(number, locale))
          .to eq(with_ruby_engine { Rhoella::Cldr.spellout(number, locale: locale) })
        expect(Rhoella::Native.ordinal(number, locale))
          .to eq(with_ruby_engine { Rhoella::Cldr.ordinal(number, locale: locale) })
      end
    end
    expect(Rhoella::Native.list(%w[a b c], "en"))
      .to eq(with_ruby_engine { Rhoella::Cldr.list(%w[a b c], locale: "en") })
    expect(Rhoella::Native.list(%w[a b c], "fr", conj: "or"))
      .to eq(with_ruby_engine { Rhoella::Cldr.list(%w[a b c], locale: "fr", conj: "or") })
  end

  it "matches the reference display-name, calendar and number surfaces" do
    %w[en fr ja].each do |locale|
      expect(Rhoella::Native.calendar_symbols(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.calendar_symbols(locale) })
      %w[buddhist chinese hebrew islamic japanese roc].each do |calendar|
        expect(Rhoella::Native.calendar_symbols(locale, calendar))
          .to eq(with_ruby_engine { Rhoella::Cldr.calendar_symbols(locale, calendar: calendar) })
      end
      expect(Rhoella::Native.number_symbols(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.number_symbols(locale) })
      expect(Rhoella::Native.number_format(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.number_format(locale) })
      expect(Rhoella::Native.display_name("de", locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.display_name("de", locale) })
      expect(Rhoella::Native.display_name("JP", locale, kind: "territory"))
        .to eq(with_ruby_engine { Rhoella::Cldr.display_name("JP", locale, kind: :territory) })
    end
    expect(Rhoella::Native.list_patterns).to eq(with_ruby_engine { Rhoella::Cldr.list_patterns })
    expect(Rhoella::Native.plural_rules("ru"))
      .to eq(with_ruby_engine { Rhoella::Cldr.plural_rules("ru") })
    expect(Rhoella::Native.rbnf("ja")).to eq(with_ruby_engine { Rhoella::Cldr.rbnf("ja") })
    expect { Rhoella::Native.calendar_symbols("en", "mayan") }
      .to raise_error(Rhoella::CldrError, /unknown calendar "mayan"/)
  end

  it "matches the reference time zone surfaces" do
    %w[en fr ja de].each do |locale|
      expect(Rhoella::Native.time_zone_name("America/New_York", locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.time_zone_name("America/New_York", locale) })
      expect(Rhoella::Native.time_zone_name("America/New_York", locale,
                                            width: "short", kind: "standard"))
        .to eq(with_ruby_engine do
          Rhoella::Cldr.time_zone_name("America/New_York", locale,
                                       width: "short", kind: "standard")
        end)
      expect(Rhoella::Native.time_zone_name("Etc/UTC", locale, kind: "standard"))
        .to eq(with_ruby_engine do
          Rhoella::Cldr.time_zone_name("Etc/UTC", locale, kind: "standard")
        end)
      expect(Rhoella::Native.time_zone_exemplar_city("America/New_York", locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.time_zone_exemplar_city("America/New_York", locale) })
      expect(Rhoella::Native.metazone_name("America_Eastern", locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.metazone_name("America_Eastern", locale) })
      expect(Rhoella::Native.time_zone_formats(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.time_zone_formats(locale) })
    end
    expect(Rhoella::Native.time_zone_metazone("America/New_York"))
      .to eq(with_ruby_engine { Rhoella::Cldr.time_zone_metazone("America/New_York") })
    expect { Rhoella::Native.time_zone_name("America/New_York", "en", width: "wide") }
      .to raise_error(Rhoella::CldrError, /unknown time zone width "wide"/)
  end

  it "matches the reference plural range surface" do
    %w[en ru pl ar fr de ja bo xx].each do |locale|
      [%w[one other], %w[one one], %w[other one], %w[zero two]].each do |start, finish|
        expect(Rhoella::Native.plural_range(start, finish, locale))
          .to eq(with_ruby_engine { Rhoella::Cldr.plural_range(start, finish, locale) })
      end
      expect(Rhoella::Native.plural_range("1", "2", locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.plural_range(1, 2, locale) })
    end
    expect(Rhoella::Native.plural_range("1", "2", "en-US"))
      .to eq(with_ruby_engine { Rhoella::Cldr.plural_range(1, 2, "en-US") })
    expect { Rhoella::Native.plural_range("bogus", "2", "en") }
      .to raise_error(Rhoella::CldrError, 'unknown plural category "bogus"')
  end

  it "matches the reference week data surface" do
    %w[en en-GB en-IN ar he fa fr zh zh-Hant es-419 eo xx].each do |locale|
      expect(Rhoella::Native.week_data(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.week_data(locale) })
    end
    expect(Rhoella::Native.week_data("fr-FR"))
      .to eq(with_ruby_engine { Rhoella::Cldr.week_data("fr") })
  end

  it "matches the reference subdivision names, number patterns and locale display pattern surfaces" do
    %w[en en-GB fr ja zh zh-Hant ar de bo xx].each do |locale|
      expect(Rhoella::Native.subdivision_names(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.subdivision_names(locale) })
      expect(Rhoella::Native.number_patterns(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.number_patterns(locale) })
      expect(Rhoella::Native.locale_display_pattern(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.locale_display_pattern(locale) })
    end
    %w[ad02 gbeng usca zzzz].each do |code|
      expect(Rhoella::Native.subdivision_name(code, "en"))
        .to eq(with_ruby_engine { Rhoella::Cldr.subdivision_name(code, "en") })
    end
    expect(Rhoella::Native.subdivision_name("gbeng", "fr"))
      .to eq(with_ruby_engine { Rhoella::Cldr.subdivision_name("gbeng", "fr") })
  end

  it "matches the reference currency fraction surface" do
    %w[JPY BHD CLF CAD DKK MRU HUF AMD USD EUR ZZZ].each do |code|
      expect(Rhoella::Native.currency_fraction(code))
        .to eq(with_ruby_engine { Rhoella::Cldr.currency_fraction(code) })
    end
  end

  it "matches the reference supplemental calendar surfaces" do
    %w[en en-GB ja th zh zh-Hant ar he fa hi fr fr-CA es es-419 en-001 en-150 xx].each do |locale|
      expect(Rhoella::Native.calendar_preference(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.calendar_preference(locale) })
      expect(Rhoella::Native.time_data(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.time_data(locale) })
    end
  end

  it "matches the reference day-period surfaces" do
    %w[en de ja zh ar es bg sr be xx hi-Latn no].each do |locale|
      expect(Rhoella::Native.day_period_rules(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.day_period_rules(locale) })
    end
    %w[en de ja bg es be xx].each do |locale|
      %w[00:00 03:59 12:00 12:01 23:59].each do |time|
        expect(Rhoella::Native.day_period(time, locale))
          .to eq(with_ruby_engine { Rhoella::Cldr.day_period(time, locale) })
      end
    end
    expect(Rhoella::Native.day_period("12:00", "en", :selection))
      .to eq(with_ruby_engine { Rhoella::Cldr.day_period("12:00", "en", type: :selection) })
  end

  it "matches the reference unit-preference surfaces" do
    %w[en en-GB fr-CA ja zh-Hant es-419 en-001 en-150 ar de-CH fr-FR en-GB-x xx].each do |locale|
      expect(Rhoella::Native.unit_preferences(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.unit_preferences(locale) })
    end
    %w[default road person-height].each do |usage|
      expect(Rhoella::Native.unit_preference("length", "en", usage))
        .to eq(with_ruby_engine { Rhoella::Cldr.unit_preference("length", "en", usage: usage) })
    end
    expect(Rhoella::Native.unit_preference("area", "en", "land-agriculture-grain"))
      .to eq(with_ruby_engine { Rhoella::Cldr.unit_preference("area", "en", usage: "land") })
    expect { Rhoella::Native.unit_preference("bogus", "en") }
      .to raise_error(Rhoella::CldrError, /unknown unit category "bogus"/)
  end

  it "matches the reference parent-locale surfaces" do
    %w[en en-GB en-001 en-AU es-419 es-AR pt-AO zh-Hant zh-Hant-TW
       zh-Hant-MO hi-Latn sr-Latn sr-Latn-RS nb und xx ru-Latn en-Latn
       en-Latn-US fr-Cyrl en_US].each do |locale|
      expect(Rhoella::Native.parent_locale(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.parent_locale(locale) })
    end
    %w[yue yue-CN yue-Hans yue-Hant zh en].each do |locale|
      expect(Rhoella::Native.collation_parent(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.collation_parent(locale) })
    end
  end

  it "matches the reference likely-subtags surfaces" do
    %w[en en-US zh zh-TW zh-Hant zh-Hant-TW sr-ME de-Latn-DE und und-TW
       und-Arab-AF en-ZZ en-Latn-ZZ EN-us en_US abq-TR xx xx-YY].each do |locale|
      expect(Rhoella::Native.maximize_locale(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.maximize_locale(locale) })
      expect(Rhoella::Native.minimize_locale(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.minimize_locale(locale) })
      expect(Rhoella::Native.minimize_locale(locale, "script"))
        .to eq(with_ruby_engine { Rhoella::Cldr.minimize_locale(locale, favor: "script") })
    end
    expect { Rhoella::Native.minimize_locale("en", "x") }
      .to raise_error(Rhoella::CldrError, 'unknown minimize favor "x" (region, script)')
  end

  it "matches the reference measurement-data surface" do
    %w[en en-GB en-001 en-CA es-MX my fil fr zh-Hant sr-Latn-ME xx].each do |locale|
      expect(Rhoella::Native.measurement_data(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.measurement_data(locale) })
    end
  end

  it "matches the reference locale-alias surface" do
    %w[iw in ji sh sh-RS en-UK ru-SU en-SU uk-SU und-hepburn-heploc
       ja-Latn-hepburn-heploc zh-guoyu zh-cmn-Hans i-mingo en-GB-oed EN-us
       en_US Latn-US und-heploc en-AN pap-AN en-scouse-fonipa].each do |locale|
      expect(Rhoella::Native.canonical_locale(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.canonical_locale(locale) })
    end
  end

  it "matches the reference numbering-system surface" do
    expect(Rhoella::Native.numbering_system("latn"))
      .to eq(with_ruby_engine { Rhoella::Cldr.numbering_system("latn") })
    expect(Rhoella::Native.numbering_system("roman"))
      .to eq(with_ruby_engine { Rhoella::Cldr.numbering_system("roman") })
    expect(Rhoella::Native.numbering_system("nope")).to be_nil
    expect(Rhoella::Native.numbering_systems)
      .to eq(with_ruby_engine { Rhoella::Cldr.numbering_systems })
    %w[en zh ja bn fa mr my ar en-US zh-Hant-TW fr-FR xx].each do |locale|
      expect(Rhoella::Native.default_numbering_system(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.default_numbering_system(locale) })
      expect(Rhoella::Native.other_numbering_systems(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.other_numbering_systems(locale) })
    end
  end

  it "matches the reference territory-containment surface" do
    %w[001 003 005 019 021 EU UN 155 QO].each do |code|
      expect(Rhoella::Native.territory_containment(code))
        .to eq(with_ruby_engine { Rhoella::Cldr.territory_containment(code) })
      expect(Rhoella::Native.territory_contains(code))
        .to eq(with_ruby_engine { Rhoella::Cldr.territory_contains(code) })
    end
    expect(Rhoella::Native.territory_containment("US")).to be_nil
    %w[001 US 005 019 DE AT 155 ZZ].each do |code|
      expect(Rhoella::Native.territory_containers(code))
        .to eq(with_ruby_engine { Rhoella::Cldr.territory_containers(code) })
    end
  end

  it "matches the reference Windows time zone mapping surface" do
    %w[Eastern\ Standard\ Time Alaskan\ Standard\ Time India\ Standard\ Time UTC-11].each do |windows_id|
      expect(Rhoella::Native.windows_zone(windows_id))
        .to eq(with_ruby_engine { Rhoella::Cldr.windows_zone(windows_id) })
    end
    [["Eastern Standard Time", "US"], ["Eastern Standard Time", "CA"],
     ["Eastern Standard Time", "FR"], ["UTC-11", "ZZ"]].each do |windows_id, territory|
      expect(Rhoella::Native.windows_zone(windows_id, territory))
        .to eq(with_ruby_engine { Rhoella::Cldr.windows_zone(windows_id, territory) })
    end
    expect(Rhoella::Native.windows_zone("Nope Standard Time")).to be_nil
    expect(Rhoella::Native.windows_zones)
      .to eq(with_ruby_engine { Rhoella::Cldr.windows_zones })
    %w[America/New_York Europe/London Asia/Shanghai Etc/UTC Nope/Zone].each do |iana_id|
      expect(Rhoella::Native.windows_zone_name(iana_id))
        .to eq(with_ruby_engine { Rhoella::Cldr.windows_zone_name(iana_id) })
    end
  end

  it "matches the reference subdivision-containment surface" do
    %w[AD AZ aznx BD GB US ZZ usak Nope].each do |code|
      expect(Rhoella::Native.subdivision_contains(code))
        .to eq(with_ruby_engine { Rhoella::Cldr.subdivision_contains(code) })
      expect(Rhoella::Native.subdivision_container(code))
        .to eq(with_ruby_engine { Rhoella::Cldr.subdivision_container(code) })
    end
    expect(Rhoella::Native.subdivision_containment)
      .to eq(with_ruby_engine { Rhoella::Cldr.subdivision_containment })
  end

  it "matches the reference character-fallback surface" do
    %w[U+00AD U+2015 U+2019 U+00A9 U+058F U+FF9E U+3000 U+20B5 U+0000 nope].each do |code|
      expect(Rhoella::Native.character_fallback(code))
        .to eq(with_ruby_engine { Rhoella::Cldr.character_fallback(code) })
    end
    expect(Rhoella::Native.character_fallbacks)
      .to eq(with_ruby_engine { Rhoella::Cldr.character_fallbacks })
  end

  it "matches the reference language-matching surface" do
    [
      ["en-AU", "en-GB"], ["en-US", "en-GB"], ["es-419", "es-AR"],
      ["es-419", "es-ES"], ["zh-Hant", "zh-Hans"], ["ja-Hrkt", "ja-Jpan"],
      ["ja-Jpan", "ja-Hrkt"], ["nb", "no"], ["en", "fr"], ["und", "en"],
      ["en", "und"]
    ].each do |desired, supported|
      expect(Rhoella::Native.language_match_distance(desired, supported))
        .to eq(with_ruby_engine do
          Rhoella::Cldr.language_match_distance(desired, supported)
        end)
    end
    expect(Rhoella::Native.language_matching)
      .to eq(with_ruby_engine { Rhoella::Cldr.language_matching })
  end

  it "matches the reference grammatical-features surface" do
    %w[de en ja ru pl he fil zh-Hant-TW de-AT nb-NO xx].each do |locale|
      expect(Rhoella::Native.grammatical_features(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.grammatical_features(locale) })
      expect(Rhoella::Native.grammatical_derivations(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.grammatical_derivations(locale) })
      expect(Rhoella::Native.person_list_gender(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.person_list_gender(locale) })
    end
    expect(Rhoella::Native.grammatical_data)
      .to eq(with_ruby_engine { Rhoella::Cldr.grammatical_data })
  end

  it "matches the reference emoji-annotation surface" do
    {
      "😀" => %w[en en-AU en-US de de-AT ja zh-Hant xx nb-NO],
      "😃" => %w[en en-AU],
      "👍" => %w[en de ru ar he]
    }.each do |emoji, locales|
      locales.each do |locale|
        expect(Rhoella::Native.emoji_annotation(emoji, locale))
          .to eq(with_ruby_engine { Rhoella::Cldr.emoji_annotation(emoji, locale) })
      end
    end
    %w[en en-AU en-US de ja xx bo].each do |locale|
      expect(Rhoella::Native.emoji_annotations(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.emoji_annotations(locale) })
    end
  end

  it "matches the reference BCP 47 keywords and aliases surface" do
    %w[ca co nu tz m0 t0 zz xx].each do |key|
      expect(Rhoella::Native.bcp47_keyword(key))
        .to eq(with_ruby_engine { Rhoella::Cldr.bcp47_keyword(key) })
    end
    expect(Rhoella::Native.bcp47_keywords)
      .to eq(with_ruby_engine { Rhoella::Cldr.bcp47_keywords })
    %w[cn11 lud cnbj zz].each do |code|
      expect(Rhoella::Native.subdivision_alias(code))
        .to eq(with_ruby_engine { Rhoella::Cldr.subdivision_alias(code) })
    end
    %w[Africa/Timbuktu America/Montreal CST6CDT SystemV/PST8 America/Nope].each do |zone|
      expect(Rhoella::Native.zone_alias(zone))
        .to eq(with_ruby_engine { Rhoella::Cldr.zone_alias(zone) })
    end
  end

  it "matches the reference person-names surface" do
    %w[en en-US ja de-AT zh xx].each do |locale|
      expect(Rhoella::Native.person_names(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.person_names(locale) })
      expect(Rhoella::Native.person_name_order(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.person_name_order(locale) })
    end
    [
      ["en", {}],
      ["en", { "order" => "givenFirst", "length" => "short", "usage" => "addressing", "formality" => "formal" }],
      ["ja", {}],
      ["en", { "usage" => "nope" }],
      ["xx", {}]
    ].each do |locale, opts|
      expect(Rhoella::Native.person_name_pattern(locale, opts["order"], opts["length"],
                                                         opts["usage"], opts["formality"]))
        .to eq(with_ruby_engine do
          Rhoella::Cldr.person_name_pattern(locale, order: opts["order"], length: opts["length"],
                                                    usage: opts["usage"], formality: opts["formality"])
        end)
    end
  end

  it "matches the reference extension surfaces" do
    %w[de-u-co-phonebk en-US-u-ca-gregory-nu-latn en-u-kr en en-x-u-foo en-u].each do |locale|
      expect(Rhoella::Native.locale_keywords(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.locale_keywords(locale) })
    end
    %w[en de-AT ja xx].each do |locale|
      expect(Rhoella::Native.segmentations(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.segmentations(locale) })
      expect(Rhoella::Native.sentence_suppressions(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.sentence_suppressions(locale) })
    end
    [["length-kilometer", "de"], ["duration-hour", "de"],
     ["length-kilometer", "en"], ["length-kilometer", "xx"]].each do |unit, locale|
      expect(Rhoella::Native.unit_gender(unit, locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.unit_gender(unit, locale) })
    end
    [
      ["length-kilometer", "other", "de", "long", "dative"],
      ["length-kilometer", "one", "de", "long", "genitive"],
      ["length-kilometer", "other", "de", "long", "nope"],
      ["duration-hour", "many", "ru", "long", "accusative"]
    ].each do |unit, count, locale, form, grammatical_case|
      expect(Rhoella::Native.unit_grammatical_pattern(unit, count, locale, form: form,
                                                               grammatical_case: grammatical_case))
        .to eq(with_ruby_engine do
          Rhoella::Cldr.unit_grammatical_pattern(unit, count: count, locale: locale,
                                                       form: form, grammatical_case: grammatical_case)
        end)
    end
    %w[en en-AU ja xx].each do |locale|
      expect(Rhoella::Native.emoji_derived_annotations(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.emoji_derived_annotations(locale) })
    end
    [["👋🏻", "en"], ["👋🏻", "en-AU"], ["😀", "en"], ["x", "xx"]].each do |emoji, locale|
      expect(Rhoella::Native.emoji_derived_annotation(emoji, locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.emoji_derived_annotation(emoji, locale) })
    end
  end

  it "matches the reference cldr-misc surfaces" do
    %w[en de ar ja zh-Hant-TW en-US xx].each do |locale|
      expect(Rhoella::Native.locale_layout(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.locale_layout(locale) })
      expect(Rhoella::Native.context_transforms(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.context_transforms(locale) })
      expect(Rhoella::Native.character_labels(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.character_labels(locale) })
      expect(Rhoella::Native.typographic_names(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.typographic_names(locale) })
      expect(Rhoella::Native.exemplar_characters(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.exemplar_characters(locale) })
    end
    [["fr", "languages", "ui_list_or_menu"], ["de", "typographic_names", "stand_alone"],
     ["ja", "languages", "stand_alone"], ["en", "languages", "bogus"]].each do |locale, usage, context|
      expect(Rhoella::Native.context_transform(locale, usage, context))
        .to eq(with_ruby_engine { Rhoella::Cldr.context_transform(locale, usage, context) })
    end
    [["en", "digits"], ["de", "digits"], ["en", "bogus"]].each do |locale, key|
      expect(Rhoella::Native.character_label(locale, key))
        .to eq(with_ruby_engine { Rhoella::Cldr.character_label(locale, key) })
      expect(Rhoella::Native.character_label_pattern(locale, key))
        .to eq(with_ruby_engine { Rhoella::Cldr.character_label_pattern(locale, key) })
    end
    [["en", "ital"], ["en", "ital-subtype-1"], ["de", "ital"], ["en", "bogus"]].each do |locale, code|
      expect(Rhoella::Native.typographic_name(locale, code))
        .to eq(with_ruby_engine { Rhoella::Cldr.typographic_name(locale, code) })
    end
  end

  it "matches the reference numbers-families surfaces" do
    %w[en fr de ar ja zh hi xx].each do |locale|
      expect(Rhoella::Native.compact_decimal_formats(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.compact_decimal_formats(locale) })
      expect(Rhoella::Native.currency_spacing(locale))
        .to eq(with_ruby_engine { Rhoella::Cldr.currency_spacing(locale) })
    end
    [["en", "1000", "other", "short"], ["en", "1000", "few", "short"],
     ["fr", "1000", "1", "long"], ["ar", "1000", "few", "short"],
     ["en", "1000", "other", "medium"]].each do |locale, magnitude, count, style|
      expect(Rhoella::Native.compact_decimal_pattern(locale, magnitude, count: count, style: style))
        .to eq(with_ruby_engine do
          Rhoella::Cldr.compact_decimal_pattern(locale, magnitude, count: count, style: style)
        end)
    end
    [["en", "latn"], ["ar", "arab"], ["ar", "latn"], ["hi", "deva"],
     ["zh", "hanidec"], ["en", "bogus"]].each do |locale, system|
      expect(Rhoella::Native.number_symbols_for(locale, system))
        .to eq(with_ruby_engine { Rhoella::Cldr.number_symbols_for(locale, system) })
    end
    expect(Rhoella::Native.rg_scope).to eq(with_ruby_engine { Rhoella::Cldr.rg_scope })
  end

  it "matches the reference collation keys and comparisons" do
    pairs = [["a", "b"], ["é", "e"], ["å", "z"], ["ä", "z"], ["日", "月"], ["ﬁ", "fi"]]
    [nil, "de", "sv", "ja", "zh"].each do |locale|
      pairs.each do |a, b|
        expect(Rhoella::Native.collation_sort_key(a, locale: locale))
          .to eq(with_ruby_engine { Rhoella::Collation.sort_key(a, locale: locale) })
        expect(Rhoella::Native.collation_compare(a, b, locale: locale))
          .to eq(with_ruby_engine { Rhoella::Collation.compare(a, b, locale: locale) })
      end
    end
  end

  it "matches the reference collation options and the search vectors" do
    pairs = [["a", "A"], ["a", "á"], ["a-b", "ab"], ["2", "10"], ["02", "2"], ["a2", "a10"]]
    option_sets = [
      { strength: :primary },
      { strength: :secondary, case_first: "upper" },
      { strength: :primary, case_level: true },
      { numeric: true },
      { ignore_punctuation: true },
      { strength: :primary, case_level: true, case_first: "upper" },
      { strength: :identical }
    ]
    option_sets.each do |opts|
      pairs.each do |a, b|
        expect(Rhoella::Native.collation_compare(a, b, locale: "en", options: opts))
          .to eq(with_ruby_engine { Rhoella::Collation.compare(a, b, locale: "en", **opts) })
        expect(Rhoella::Native.collation_sort_key(a, locale: "en", options: opts))
          .to eq(with_ruby_engine { Rhoella::Collation.sort_key(a, locale: "en", **opts) })
      end
    end
    expect(Rhoella::Native.collation_search("a-b ab", "ab", locale: "en",
                                            options: { ignore_punctuation: true }))
      .to eq([0, 3])
    expect(Rhoella::Native.collation_search("Hello World", "world", locale: "en",
                                            options: { strength: :primary }))
      .to eq([6, 11])
    expect(Rhoella::Native.collation_search("Hello", "xyz", locale: "en")).to be_nil
  end

  it "matches the reference Fluent resolution" do
    cases = [
      ["Hello, { $name }!", { "name" => "rhoella" }, {}],
      ["{ NUMBER($n) }", { "n" => "1234.5" }, {}],
      ["{ $count -> [one] one thing *[other] { $count } things }", { "count" => "1" }, {}],
      ["{ $count -> [one] one thing *[other] { $count } things }", { "count" => "2" }, {}],
      ["{ -term }", {}, { "-term" => "a term" }],
      ["{ greeting }", { "name" => "x" }, { "greeting" => "Hi, { $name }!" }]
    ]

    cases.each do |pattern, vars, messages|
      native = Rhoella::Native.format(pattern, vars, messages)
      reference = with_ruby_engine { Rhoella.format(pattern, vars, messages) }
      expect(native).to eq(reference), pattern
    end
  end

  it "matches the reference locale-aware format" do
    native = Rhoella::Native.format("{ NUMBER($n) }", { "n" => "1234.5" }, {}, "fr")
    reference = with_ruby_engine do
      Rhoella.format("{ NUMBER($n) }", { "n" => "1234.5" }, {}, locale: "fr")
    end
    expect(native).to eq(reference)
  end

  it "matches the reference isolation option" do
    pattern = "Hi, { $name }!"
    native = Rhoella::Native.format(pattern, { "name" => "X" }, {}, "en-US", use_isolating: true)
    reference = with_ruby_engine do
      Rhoella.format(pattern, { "name" => "X" }, {}, use_isolating: true)
    end
    expect(native).to eq(reference)
    expect(native).to include("⁨X⁩")
  end

  it "matches the reference unit vocabulary" do
    forms = %w[long short narrow]
    units = %w[length-kilometer length-meter speed-kilometer-per-hour
               duration-day mass-kilogram volume-liter
               energy-kilowatt-hour digital-gigabyte]
    counts = %w[0 1 2 3 5 11 21 101 1.5 0.5]
    %w[en-US fr de ja ru be ar pl].each do |locale|
      forms.each do |form|
        units.each do |unit|
          native = Rhoella::Native.unit_name(unit, locale, form: form)
          reference = with_ruby_engine { Rhoella.unit_name(unit, locale: locale, form: form) }
          expect(native).to eq(reference), "unit_name #{unit}/#{locale}/#{form}"
          counts.each do |count|
            native_pattern = Rhoella::Native.unit_pattern(unit, count, locale, form: form)
            reference_pattern = with_ruby_engine do
              Rhoella.unit_pattern(unit, count: count, locale: locale, form: form)
            end
            expect(native_pattern).to eq(reference_pattern),
                                      "unit_pattern #{unit}/#{locale}/#{form}/#{count}"
          end
        end
        %w[per times power2 power3].each do |compound|
          native_compound = Rhoella::Native.unit_compound_pattern(compound, nil, locale, form: form)
          reference_compound = with_ruby_engine do
            Rhoella.unit_compound_pattern(compound, locale: locale, form: form)
          end
          expect(native_compound).to eq(reference_compound),
                                    "unit_compound #{compound}/#{locale}/#{form}"
        end
        %w[power2 power3].each do |compound|
          native_counted = Rhoella::Native.unit_compound_pattern(compound, "2", locale, form: form)
          reference_counted = with_ruby_engine do
            Rhoella.unit_compound_pattern(compound, count: "2", locale: locale, form: form)
          end
          expect(native_counted).to eq(reference_counted),
                                    "unit_compound #{compound}/2/#{locale}/#{form}"
        end
      end
    end
    # The loud contract: unknown form, unit, compound, category; the
    # count on per; and the subtag ladder (no → nil).
    expect(Rhoella::Native.unit_name("length-kilometer", "no", form: "long")).to be_nil
    [
      -> { Rhoella::Native.unit_name("no-such-unit", "en-US", form: "long") },
      -> { Rhoella::Native.unit_name("length-kilometer", "en-US", form: "wide") },
      -> { Rhoella::Native.unit_compound_pattern("square", nil, "en-US", form: "long") },
      -> { Rhoella::Native.unit_compound_pattern("per", "1", "en-US", form: "long") },
      -> { Rhoella::Native.unit_pattern("length-kilometer", "many-ish", "en-US", form: "long") },
    ].each do |call|
      expect { call.call }.to raise_error(Rhoella::CldrError)
    end
  end

  it "matches the reference composed-unit vocabulary" do
    %w[en-US fr de ja ru ar].each do |locale|
      %w[long short narrow].each do |form|
        items = %w[1\ m 30\ cm 5\ mm]
        expect(Rhoella::Native.unit_sequence(items, locale, form: form))
          .to eq(with_ruby_engine { Rhoella.unit_sequence(items, locale: locale, form: form) })
        expect(Rhoella::Native.coordinate_unit_name(locale, form: form))
          .to eq(with_ruby_engine { Rhoella.coordinate_unit_name(locale, form: form) })
        %w[east north south west].each do |direction|
          expect(Rhoella::Native.coordinate_unit_pattern(direction, locale, form: form))
            .to eq(with_ruby_engine do
              Rhoella.coordinate_unit_pattern(direction, locale, form: form)
            end)
        end
      end
      %w[hm hms ms].each do |type|
        expect(Rhoella::Native.duration_pattern(type, locale))
          .to eq(with_ruby_engine { Rhoella.duration_pattern(type, locale) })
      end
    end
    expect(Rhoella::Native.unit_sequence(["1 m", "30 cm"], "xx")).to eq("1 m, 30 cm")
    expect(Rhoella::Native.duration_pattern("hm", "no")).to be_nil
    [
      -> { Rhoella::Native.unit_sequence(["1 m"], "en-US", form: "wide") },
      -> { Rhoella::Native.duration_pattern("msx", "en-US") },
      -> { Rhoella::Native.coordinate_unit_pattern("up", "en-US", form: "long") },
    ].each { |call| expect { call.call }.to raise_error(Rhoella::CldrError) }
  end

  it "matches the reference relative-date vocabulary" do
    %w[en-US fr de ja ru be ar pl no].each do |locale|
      %w[year month week day hour].each do |field|
        native = Rhoella::Native.date_field_name(field, locale)
        reference = with_ruby_engine { Rhoella.date_field_name(field, locale) }
        expect(native).to eq(reference), "date_field_name #{field}/#{locale}"
        [-2, -1, 0, 1, 2].each do |offset|
          native_relative = Rhoella::Native.relative_date(field, offset, locale)
          reference_relative = with_ruby_engine do
            Rhoella.relative_date(field, offset, locale)
          end
          expect(native_relative).to eq(reference_relative), "relative_date #{field}/#{offset}/#{locale}"
        end
        %w[future past].each do |direction|
          %w[1 2 5 21].each do |count|
            native_pattern = Rhoella::Native.relative_time_pattern(field, count, locale, direction)
            reference_pattern = with_ruby_engine do
              Rhoella.relative_time_pattern(field, count: count, locale: locale, direction: direction)
            end
            expect(native_pattern).to eq(reference_pattern), "relative_time_pattern #{field}/#{count}/#{direction}/#{locale}"
          end
        end
      end
    end
    # The loud contract and the lookup-miss law; the subtag ladder.
    expect(Rhoella::Native.date_field_name("day", "no")).to be_nil
    expect(Rhoella::Native.relative_date("day", -2, "en")).to be_nil
    [
      -> { Rhoella::Native.date_field_name("decade", "en-US") },
      -> { Rhoella::Native.relative_time_pattern("day", "many-ish", "en-US") },
      -> { Rhoella::Native.relative_time_pattern("day", "1", "en-US", "now") },
      -> { Rhoella::Native.relative_time_pattern("weekday", "1", "en-US") },
    ].each do |call|
      expect { call.call }.to raise_error(Rhoella::CldrError)
    end
  end

  it "matches the reference date/time patterns" do
    %w[en-US fr de ja ru be ar pl no].each do |locale|
      %w[date time datetime].each do |kind|
        %w[full long medium short].each do |width|
          native = Rhoella::Native.date_pattern(locale, kind, width)
          reference = with_ruby_engine { Rhoella.date_pattern(locale, kind: kind, format: width) }
          expect(native).to eq(reference), "date_pattern #{locale}/#{kind}/#{width}"
        end
      end
      %w[yMd yMMMd yMMMMd yMMMEd GyMMM E d].each do |skeleton|
        native = Rhoella::Native.date_skeleton(locale, skeleton)
        reference = with_ruby_engine { Rhoella.date_skeleton(locale, skeleton) }
        expect(native).to eq(reference), "date_skeleton #{locale}/#{skeleton}"
      end
    end
    # The loud contract: an unknown kind or width; the subtag ladder.
    expect(Rhoella::Native.date_pattern("no")).to be_nil
    expect(Rhoella::Native.date_skeleton("en", "no-such")).to be_nil
    [
      -> { Rhoella::Native.date_pattern("en-US", "week", "long") },
      -> { Rhoella::Native.date_pattern("en-US", "date", "tiny") },
    ].each do |call|
      expect { call.call }.to raise_error(Rhoella::CldrError)
    end
  end

  it "matches the reference currency vocabulary" do
    locales = %w[en-US fr de ja ru be ar pl no]
    codes = %w[USD EUR JPY GBP CNY INR TRY RUB XXX]
    counts = %w[0 1 2 5 11 21 101 1.5 0.5]
    locales.each do |locale|
      codes.each do |code|
        native = Rhoella::Native.currency_name(code, locale)
        reference = with_ruby_engine { Rhoella.currency_name(code, locale) }
        expect(native).to eq(reference), "currency_name #{code}/#{locale}"
        %w[standard narrow].each do |form|
          native_symbol = Rhoella::Native.currency_symbol(code, locale, form: form)
          reference_symbol = with_ruby_engine do
            Rhoella.currency_symbol(code, locale, form: form)
          end
          expect(native_symbol).to eq(reference_symbol), "currency_symbol #{code}/#{locale}/#{form}"
        end
        counts.each do |count|
          native_pattern = Rhoella::Native.currency_pattern(code, count, locale)
          reference_pattern = with_ruby_engine do
            Rhoella.currency_pattern(code, count: count, locale: locale)
          end
          expect(native_pattern).to eq(reference_pattern), "currency_pattern #{code}/#{count}/#{locale}"
        end
      end
    end
    # The loud contract: an unknown form or category, a currency the
    # package does not carry; and the subtag ladder (no → nil).
    expect(Rhoella::Native.currency_name("USD", "no")).to be_nil
    [
      -> { Rhoella::Native.currency_name("ZZZ", "en-US") },
      -> { Rhoella::Native.currency_symbol("USD", "en-US", form: "wide") },
      -> { Rhoella::Native.currency_pattern("USD", "many-ish", "en-US") },
    ].each do |call|
      expect { call.call }.to raise_error(Rhoella::CldrError)
    end
  end

  it "matches the reference RBNF ruleset surface" do
    manifest = JSON.parse(File.read(File.expand_path("../vendor/cldr/manifest.json", __dir__)))
                  .fetch("artifacts").keys
                  .grep(/\Arbnf\/(.+)\.json\z/) { Regexp.last_match(1) }
    numbers = [0, 1, 2, 5, 21, 42, 100, -3]
    manifest.each do |locale|
      table = Rhoella::Native.rbnf_rulesets(locale)
      reference_table = with_ruby_engine { Rhoella.rbnf_rulesets(locale) }
      expect(table).to eq(reference_table), "rbnf_rulesets #{locale}"
      table["rulesets"].each do |ruleset|
        surface = ruleset.include?("ordinal") ? :ordinal : :spellout
        numbers.each do |number|
          native_render = Rhoella::Native.public_send(surface, number, locale, ruleset)
          reference_render = with_ruby_engine do
            Rhoella.public_send(surface, number, locale: locale, ruleset: ruleset)
          end
          expect(native_render).to eq(reference_render),
                                  "render #{surface} #{locale}/#{ruleset}/#{number}"
        end
      end
    end
    # The loud contract: a locale the package lacks, and the fractional
    # number through the citation surfaces.
    expect { Rhoella::Native.rbnf_rulesets("xx") }
      .to raise_error(Rhoella::CldrError, /no baked rbnf data for locale "xx"/)
    expect(Rhoella::Native.spellout(1.5)).to eq(with_ruby_engine { Rhoella.spellout(1.5) })
    expect(Rhoella::Native.spellout("0.5", "uk"))
      .to eq(with_ruby_engine { Rhoella.spellout(0.5, locale: "uk") })
  end

  it "matches the reference parse-error messages and the argument grammar" do
    cases = JSON.parse(File.read(File.expand_path("../testsuite/semantics/expected/parse-errors.json", __dir__)))
    expect(cases.size).to be > 0
    cases.each do |case_id, entry|
      native = begin
        Rhoella::Native.format(entry["pattern"], entry["vars"], entry["messages"])
      rescue Rhoella::ParseError => e
        "error: #{e.message}"
      end
      reference = with_ruby_engine do
        begin
          Rhoella.format(entry["pattern"], entry["vars"], entry["messages"])
        rescue Rhoella::ParseError => e
          "error: #{e.message}"
        end
      end
      expect(native).to eq(reference), case_id
      want = entry["error"] ? "error: #{entry['error']}" : entry["expected"]
      expect(native).to eq(want), case_id
    end
  end

  def with_ruby_engine
    previous = ENV["RHOELLA_ENGINE"]
    ENV["RHOELLA_ENGINE"] = "ruby"
    yield
  ensure
    ENV["RHOELLA_ENGINE"] = previous
  end
end
