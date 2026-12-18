# frozen_string_literal: true

# The subdivision-containment-oracle generator (rhoella/rhoella#227): the
# reference's subdivision containment surface — subdivision_contains (the
# contained subdivision codes per container), subdivision_container (the
# unique container of a subdivision code) and subdivision_containment
# (the whole 413-container map) — as the byte-exact expectations the
# Rust, TypeScript and Python legs assert against (each vendor's
# subdivision-containment-oracle.json).
#
# The cases pin:
#
#   * "contains" rows: subdivision_contains(code) for every container;
#   * "container" rows: subdivision_container(code) for every subdivision;
#   * "unknown_contains" rows: a code the map lacks — nil;
#   * "unknown_container" rows: a code no container carries — nil.
#
# Plus the whole map under "containment".
#
#   ruby tools/subdivision_containment_oracle.rb /tmp/subdivision-containment-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

DATA_PATH = File.expand_path("../vendor/cldr", __dir__)
Rhoella::Cldr.data_path = DATA_PATH

artifact = JSON.parse(File.read(File.join(DATA_PATH, "subdivision-containment.json")))
containers = artifact["containers"]

UNKNOWN_CONTAINS = %w[ZZ usak Nope].freeze
UNKNOWN_CONTAINER = %w[US Nope].freeze

cases = []

containers.each_key do |code|
  cases << { "kind" => "contains", "code" => code,
             "want" => Rhoella::Cldr.subdivision_contains(code) }
end

subdivisions = containers.values.flatten.uniq.sort
subdivisions.each do |code|
  cases << { "kind" => "container", "code" => code,
             "want" => Rhoella::Cldr.subdivision_container(code) }
end

UNKNOWN_CONTAINS.each do |code|
  cases << { "kind" => "unknown_contains", "code" => code,
             "want" => Rhoella::Cldr.subdivision_contains(code) }
end

UNKNOWN_CONTAINER.each do |code|
  cases << { "kind" => "unknown_container", "code" => code,
             "want" => Rhoella::Cldr.subdivision_container(code) }
end

File.write(
  ARGV.fetch(0, "subdivision-containment-oracle.json"),
  JSON.pretty_generate(
    "cldr_release" => Rhoella::Cldr.release,
    "containment" => Rhoella::Cldr.subdivision_containment,
    "cases" => cases
  ) + "\n"
)
warn "subdivision containment oracle: #{cases.length} cases over " \
     "#{containers.length} containers, #{subdivisions.length} subdivisions"
