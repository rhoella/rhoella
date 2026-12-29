# frozen_string_literal: true

# The CLDR all-locales sweep oracle (rhoella/rhoella#264): the
# differential-fuzzing sweep — every locale surface that takes a
# locale, over every one of the 96 baked locales, recorded as the full
# record the Ruby reference returns. The Rust, TypeScript and Python
# legs replay the fixture (tests/cldr_sweep.rs, test_cldr_sweep.ts,
# test_cldr_sweep.py) and must reproduce every want byte for byte
# (deep JSON equality).
#
#   ruby tools/cldr_sweep_oracle.rb                 # writes testsuite/fuzz/sweep.json
#   ruby tools/cldr_sweep_oracle.rb /tmp/sweep.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

# Every locale surface whose shape is a single locale-keyed lookup — the
# sweep complements the per-family oracles with one uniform all-locale
# pass over the reference.
SURFACES = %w[
  week_data measurement_data locale_layout context_transforms
  character_labels typographic_names exemplar_characters
  compact_decimal_formats currency_spacing number_symbols number_format
  day_period_rules time_data calendar_preference unit_preferences
  parent_locale maximize_locale minimize_locale canonical_locale
  default_numbering_system other_numbering_systems grammatical_features
  person_names person_name_order segmentations sentence_suppressions
  calendar_symbols time_zone_formats collation_parent person_list_gender
  grammatical_derivations
  number_patterns subdivision_names locale_display_pattern
].freeze

locales = Rhoella::Cldr.locales
cases = locales.flat_map do |locale|
  SURFACES.map do |surface|
    { "surface" => surface, "locale" => locale, "want" => Rhoella.public_send(surface, locale) }
  end
end

out = ARGV[0] || File.expand_path("../testsuite/fuzz/sweep.json", __dir__)
corpus = {
  "cldr_release" => Rhoella::Cldr.release,
  "generator" => "tools/cldr_sweep_oracle.rb",
  "surfaces" => SURFACES,
  "cases" => cases
}
File.write(out, "#{JSON.generate(corpus)}\n")
warn "cldr sweep: #{cases.length} cases (#{SURFACES.length} surfaces x #{locales.length} locales) -> #{out}"
