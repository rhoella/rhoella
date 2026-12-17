# frozen_string_literal: true

# The territory-containment-oracle generator (rhoella/rhoella#221): the
# reference's territory containment surface — the 35 container records,
# the contains lists, the inverse containers map and the unknown-code
# nils — as the byte-exact expectations the Rust, TypeScript and Python
# legs assert against (each vendor's territory-containment-oracle.json).
#
# The cases pin:
#
#   * "containment" rows: territory_containment(code) for every container;
#   * "contains" rows: territory_contains(code) for every container;
#   * "containers" rows: territory_containers(code) for every known code
#     (the container keys and the contained codes);
#   * "unknown" rows: a code the package does not carry —
#     territory_containment → nil, territory_contains → nil,
#     territory_containers → [].
#
#   ruby tools/territory_containment_oracle.rb /tmp/territory-containment-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

DATA_PATH = File.expand_path("../vendor/cldr", __dir__)
Rhoella::Cldr.data_path = DATA_PATH

artifact = JSON.parse(File.read(File.join(DATA_PATH, "territory-containment.json")))
containers = artifact["containers"]

UNKNOWN = %w[ZZ nope atlantis].freeze

cases = []

containers.each_key do |code|
  cases << { "kind" => "containment", "code" => code,
             "want" => Rhoella::Cldr.territory_containment(code) }
  cases << { "kind" => "contains", "code" => code,
             "want" => Rhoella::Cldr.territory_contains(code) }
end

KNOWN = (containers.keys + containers.values.flat_map { |record| record["contains"] }).uniq.sort
KNOWN.each do |code|
  cases << { "kind" => "containers", "code" => code,
             "want" => Rhoella::Cldr.territory_containers(code) }
end

UNKNOWN.each do |code|
  cases << { "kind" => "unknown_containment", "code" => code,
             "want" => Rhoella::Cldr.territory_containment(code) }
  cases << { "kind" => "unknown_contains", "code" => code,
             "want" => Rhoella::Cldr.territory_contains(code) }
  cases << { "kind" => "unknown_containers", "code" => code,
             "want" => Rhoella::Cldr.territory_containers(code) }
end

File.write(
  ARGV.fetch(0, "territory-containment-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "territory containment oracle: #{cases.length} cases over " \
     "#{containers.length} containers, #{KNOWN.length} known codes"
