# frozen_string_literal: true

# The time-zones-oracle generator (rhoella/rhoella#184): the reference's
# time zone names surface — the localized zone names, exemplar cities,
# metazone names, format templates and the derived zone → metazone map —
# as the byte-exact expectations the Rust, TypeScript and Python legs
# assert against (each vendor's tests/cldr-data/time-zones-oracle.json).
# The cases pin:
#
#   * "zone_metazone" rows: the global derived zone → metazone map —
#     every mapped zone plus the unmapped edges (the four zones whose
#     metazone history ended, Etc/UTC, and a bogus zone);
#   * "formats" rows: each locale's eight format templates (the whole
#     record per locale);
#   * "zone_name" rows: time_zone_name(zone, locale, width:, kind:) for
#     every locale × the representative zone set × both widths × the
#     three kinds — the zone-specific override (Etc/UTC) and the
#     metazone-driven names alike;
#   * "exemplar_city" rows: time_zone_exemplar_city for the same
#     locale × zone grid;
#   * "metazone_name" rows: metazone_name(metazone, locale, width:,
#     kind:) for every locale × four metazones × both widths × the
#     three kinds.
#
# The loud error cases (an unknown width or kind) are assertions in each
# leg's test, not oracle rows — a row is an expected VALUE.
#
#   ruby tools/time_zones_oracle.rb /tmp/time-zones-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

WIDTHS = %w[long short].freeze
KINDS = %w[generic standard daylight].freeze
ZONES = %w[
  America/New_York Europe/Berlin Asia/Tokyo Europe/London
  Etc/UTC Africa/Abidjan Asia/Kolkata Australia/Lord_Howe
].freeze
METAZONES = %w[America_Eastern Europe_Central Japan GMT].freeze
EXTRA_ZONES = %w[
  Antarctica/Palmer Asia/Amman Asia/Damascus Pacific/Bougainville
  Etc/UTC America/Nowhere
].freeze

cases = []

metazone_map = JSON.parse(
  File.read(File.expand_path("../vendor/cldr/time-zone-metazones.json", __dir__))
)["metazones"]
(metazone_map.keys + EXTRA_ZONES).uniq.sort.each do |zone|
  cases << { "kind" => "zone_metazone", "zone" => zone,
             "want" => Rhoella::Cldr.time_zone_metazone(zone) }
end

Rhoella::Cldr.locales.each do |locale|
  cases << { "kind" => "formats", "locale" => locale,
             "want" => Rhoella::Cldr.time_zone_formats(locale) }
  ZONES.each do |zone|
    cases << { "kind" => "exemplar_city", "locale" => locale, "zone" => zone,
               "want" => Rhoella::Cldr.time_zone_exemplar_city(zone, locale) }
    WIDTHS.each do |width|
      KINDS.each do |kind|
        cases << { "kind" => "zone_name", "locale" => locale, "zone" => zone,
                   "width" => width, "tz_kind" => kind,
                   "want" => Rhoella::Cldr.time_zone_name(zone, locale,
                                                          width: width, kind: kind) }
      end
    end
  end
  METAZONES.each do |metazone|
    WIDTHS.each do |width|
      KINDS.each do |kind|
        cases << { "kind" => "metazone_name", "locale" => locale,
                   "metazone" => metazone, "width" => width, "tz_kind" => kind,
                   "want" => Rhoella::Cldr.metazone_name(metazone, locale,
                                                         width: width, kind: kind) }
      end
    end
  end
end

File.write(
  ARGV.fetch(0, "time-zones-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "cases" => cases) + "\n"
)
warn "time zones oracle: #{cases.length} cases over #{Rhoella::Cldr.locales.length} locales"
