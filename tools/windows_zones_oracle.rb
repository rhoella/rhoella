# frozen_string_literal: true

# The windows-zones-oracle generator (rhoella/rhoella#224): the reference's
# Windows time zone mapping surface — windows_zone (the territory lookup
# with the 001 default), windows_zones (the whole registry) and
# windows_zone_name (the reverse IANA id lookup) — as the byte-exact
# expectations the Rust, TypeScript and Python legs assert against (each
# vendor's windows-zones-oracle.json).
#
# The cases pin:
#
#   * "zone" rows: windows_zone(windows_id) for every Windows zone (the
#     001 default);
#   * "zone_territory" rows: windows_zone(windows_id, territory) for every
#     baked territory entry;
#   * "fallback" rows: windows_zone(windows_id, territory) for a territory
#     the zone lacks — the 001 default;
#   * "unknown_zone" rows: an unknown Windows zone name — nil;
#   * "zone_name" rows: windows_zone_name(iana_id) for every IANA id;
#   * "unknown_zone_name" rows: an unknown IANA id — nil.
#
# Plus the whole registry under "zones".
#
#   ruby tools/windows_zones_oracle.rb /tmp/windows-zones-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

DATA_PATH = File.expand_path("../vendor/cldr", __dir__)
Rhoella::Cldr.data_path = DATA_PATH

artifact = JSON.parse(File.read(File.join(DATA_PATH, "windows-zones.json")))
zones = artifact["zones"]

FALLBACK_PROBES = [
  ["Eastern Standard Time", "FR"],
  ["Afghanistan Standard Time", "FR"],
  ["China Standard Time", "FR"],
  ["UTC-11", "FR"],
  ["Pacific Standard Time", "FR"],
  ["India Standard Time", "FR"],
].freeze
UNKNOWN_ZONES = ["Nope Standard Time", "UTC+99"].freeze
UNKNOWN_IANA = ["Nope/Zone", "Mars/Olympus_Mons"].freeze

cases = []

zones.each_key do |windows_id|
  cases << { "kind" => "zone", "windows" => windows_id,
             "want" => Rhoella::Cldr.windows_zone(windows_id) }
end

zones.each do |windows_id, records|
  records.each_key do |territory|
    cases << { "kind" => "zone_territory", "windows" => windows_id,
               "territory" => territory,
               "want" => Rhoella::Cldr.windows_zone(windows_id, territory) }
  end
end

FALLBACK_PROBES.each do |windows_id, territory|
  cases << { "kind" => "fallback", "windows" => windows_id,
             "territory" => territory,
             "want" => Rhoella::Cldr.windows_zone(windows_id, territory) }
end

UNKNOWN_ZONES.each do |windows_id|
  cases << { "kind" => "unknown_zone", "windows" => windows_id,
             "want" => Rhoella::Cldr.windows_zone(windows_id) }
end

iana_ids = zones.values.flat_map { |records| records.values.flatten }.uniq.sort
iana_ids.each do |iana_id|
  cases << { "kind" => "zone_name", "iana" => iana_id,
             "want" => Rhoella::Cldr.windows_zone_name(iana_id) }
end

UNKNOWN_IANA.each do |iana_id|
  cases << { "kind" => "unknown_zone_name", "iana" => iana_id,
             "want" => Rhoella::Cldr.windows_zone_name(iana_id) }
end

File.write(
  ARGV.fetch(0, "windows-zones-oracle.json"),
  JSON.pretty_generate(
    "cldr_release" => Rhoella::Cldr.release,
    "zones" => Rhoella::Cldr.windows_zones,
    "cases" => cases
  ) + "\n"
)
warn "windows zones oracle: #{cases.length} cases over #{zones.size} zones, " \
     "#{iana_ids.length} iana ids"
