# frozen_string_literal: true

# The mixed-units oracle (rhoella/rhoella#168): the reference's
# composed-unit surface as the byte-exact expectations the Rust,
# TypeScript and Python legs assert against (each vendor's
# mixed-units-oracle.json). The cases pin:
#
#   * unit_sequence rows: the TR35 Unit Sequences composition of
#     already-localized quantities over the locale's unit listPattern
#     at the width the form names (long -> unit, short -> unit-short,
#     narrow -> unit-narrow) — 0, 1, 2, 3 and 4 items, the subtag
#     ladder, and the ", " join on a locale miss;
#   * duration rows: the durationUnitPattern per type (hm / hms / ms)
#     with the nil locale miss;
#   * coordinate_name rows: the coordinateUnit displayName per form;
#   * coordinate_pattern rows: the four direction templates per form.
#
# The loud error cases (unknown form, duration type, direction) are
# assertions in each leg's test, not oracle rows — a row is an
# expected VALUE.
#
#   ruby tools/mixed_units_oracle.rb /tmp/mixed-units-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

# One locale per plural-rule family plus the major scripts — the same
# spread the units oracle uses — and `no`, whose subtag ladder
# resolves to nothing (the package carries nb; the nil rows pin the
# fallback law).
LOCALES = %w[
  en-US fr de es it pt nl sv da fi el tr ja ko vi th zh
  ru uk pl be cs ar he no
].freeze
FORMS = %w[long short narrow].freeze
DURATION_TYPES = %w[hm hms ms].freeze
DIRECTIONS = %w[east north south west].freeze

# Representative localized quantities: two-unit and three-unit
# sequences ("1 m 30 cm" / "1 h 2 min 3 s"), a four-unit one, a single
# item, and the empty list — each composed at every form width.
SEQUENCES = {
  "two" => ["1 m", "30 cm"],
  "three" => ["1 h", "2 min", "3 s"],
  "four" => ["1 m", "30 cm", "5 mm", "0.5 µm"],
  "one" => ["1 m"],
  "zero" => [],
}.freeze

cases = []
LOCALES.each do |locale|
  FORMS.each do |form|
    SEQUENCES.each do |size, items|
      want = Rhoella::Cldr.unit_sequence(items, locale: locale, form: form)
      cases << { "kind" => "sequence", "locale" => locale, "form" => form,
                 "size" => size, "items" => items, "want" => want }
    end
    want = Rhoella::Cldr.coordinate_unit_name(locale, form: form)
    cases << { "kind" => "coordinate_name", "locale" => locale, "form" => form,
               "want" => want }
    DIRECTIONS.each do |direction|
      want = Rhoella::Cldr.coordinate_unit_pattern(direction, locale, form: form)
      cases << { "kind" => "coordinate_pattern", "locale" => locale, "form" => form,
                 "direction" => direction, "want" => want }
    end
  end
  DURATION_TYPES.each do |type|
    want = Rhoella::Cldr.duration_pattern(type, locale)
    cases << { "kind" => "duration", "locale" => locale, "type" => type, "want" => want }
  end
end

# The subtag-ladder fallback: a package locale is reached through its
# parent subtag (en-AU -> en), and a locale the package lacks is nil
# (the sequence falls to the list law's ", " join).
%w[en-AU fr-CA zh-Hant].each do |locale|
  FORMS.each do |form|
    items = SEQUENCES["three"]
    cases << { "kind" => "sequence", "locale" => locale, "form" => form,
               "size" => "three", "items" => items,
               "want" => Rhoella::Cldr.unit_sequence(items, locale: locale, form: form) }
    cases << { "kind" => "coordinate_name", "locale" => locale, "form" => form,
               "want" => Rhoella::Cldr.coordinate_unit_name(locale, form: form) }
    cases << { "kind" => "coordinate_pattern", "locale" => locale, "form" => form,
               "direction" => "east",
               "want" => Rhoella::Cldr.coordinate_unit_pattern("east", locale, form: form) }
  end
  DURATION_TYPES.each do |type|
    cases << { "kind" => "duration", "locale" => locale, "type" => type,
               "want" => Rhoella::Cldr.duration_pattern(type, locale) }
  end
end

FORMS.each do |form|
  items = SEQUENCES["two"]
  cases << { "kind" => "sequence", "locale" => "xx", "form" => form,
             "size" => "two", "items" => items,
             "want" => Rhoella::Cldr.unit_sequence(items, locale: "xx", form: form) }
  cases << { "kind" => "coordinate_name", "locale" => "xx", "form" => form,
             "want" => Rhoella::Cldr.coordinate_unit_name("xx", form: form) }
  DIRECTIONS.each do |direction|
    cases << { "kind" => "coordinate_pattern", "locale" => "xx", "form" => form,
               "direction" => direction,
               "want" => Rhoella::Cldr.coordinate_unit_pattern(direction, "xx", form: form) }
  end
end
DURATION_TYPES.each do |type|
  cases << { "kind" => "duration", "locale" => "xx", "type" => type,
             "want" => Rhoella::Cldr.duration_pattern(type, "xx") }
end

File.write(
  ARGV.fetch(0, "mixed-units-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "mixed-units oracle: #{cases.length} cases"
