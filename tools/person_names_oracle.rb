# frozen_string_literal: true

# The person-names oracle (rhoella/rhoella#245): the reference's
# person_names / person_name_order / person_name_pattern surfaces as
# the byte-exact expectations the Rust, TypeScript and Python legs
# assert against.
#
#   ruby tools/person_names_oracle.rb /tmp/person-names-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

DATA_PATH = File.expand_path("../vendor/cldr", __dir__)
Rhoella::Cldr.data_path = DATA_PATH

locales = Rhoella::Cldr.person_name_locales
probes = %w[en-US en-GB de-AT fr-CA zh-Hant-TW xx]

cases = []

(locales + probes).each do |locale|
  cases << { "kind" => "names", "locale" => locale,
             "want" => Rhoella::Cldr.person_names(locale) }
end

(locales + probes).each do |locale|
  cases << { "kind" => "order", "locale" => locale,
             "want" => Rhoella::Cldr.person_name_order(locale) }
end

CORE = %w[en ja zh zh-Hant de fr es ru ar ko it pt hu vi].freeze
COMBOS = [
  {},
  { "order" => "givenFirst", "length" => "medium", "usage" => "referring", "formality" => "informal" },
  { "order" => "givenFirst", "length" => "short", "usage" => "addressing", "formality" => "formal" },
  { "order" => "givenFirst", "length" => "long", "usage" => "monogram", "formality" => "informal" },
  { "order" => "surnameFirst", "length" => "medium", "usage" => "referring", "formality" => "formal" },
  { "usage" => "nope" }
].freeze

CORE.each do |locale|
  COMBOS.each do |combo|
    cases << {
      "kind" => "pattern",
      "locale" => locale,
      "options" => combo,
      "want" => Rhoella::Cldr.person_name_pattern(
        locale,
        order: combo["order"], length: combo["length"],
        usage: combo["usage"], formality: combo["formality"]
      )
    }
  end
end

cases << { "kind" => "pattern", "locale" => "xx", "options" => {},
           "want" => Rhoella::Cldr.person_name_pattern("xx") }

File.write(
  ARGV.fetch(0, "person-names-oracle.json"),
  JSON.pretty_generate(
    "cldr_release" => Rhoella::Cldr.release,
    "person_names_en" => Rhoella::Cldr.person_names("en"),
    "cases" => cases
  ) + "\n"
)
warn "person names oracle: #{cases.length} cases"
