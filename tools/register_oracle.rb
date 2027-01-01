# frozen_string_literal: true

# The CLDR supplementary-register oracle (rhoella/rhoella#495,
# rhoella/rhoella#498): the reference's seven register surfaces —
# script_metadata, territory_info, primary_zone, calendar_data,
# code_mappings, language_group, language_groups — over the six sealed
# CLDR 49.1 supplement artifacts (rhoella-cldr 0.2.58), as the
# byte-exact expectations the Rust, TypeScript and Python legs replay
# (fixtures/supplementary-register-oracle.json in the ports; spec
# replay in this repository).
#
#   ruby tools/register_oracle.rb            # regenerate testsuite/fuzz/supplementary-register-oracle.json
#   ruby tools/register_oracle.rb --check    # replay the committed oracle (CI)
#   ruby tools/register_oracle.rb [OUT]      # regenerate to OUT
#
# Every case is {"surface", "arg", "want"}: want is the surface result
# for the code (the full record, or the list for the language-group
# surfaces, or null for an unknown code). All rows of the small
# families are included; the large families (territory_info,
# language_groups) are a deterministic sample — fixed featured codes
# plus every k-th sorted key — and every surface carries unknown-code
# probes that must return null.

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
require_relative "stable_json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

DEFAULT_OUT = File.expand_path("../testsuite/fuzz/supplementary-register-oracle.json", __dir__)

FEATURED_TERRITORIES = %w[US DE CN GB JP IN FR BR RU ES IT ZZ].freeze
FEATURED_LANGUAGES = %w[en fr de es zh ar ru ja pt hi].freeze
UNKNOWN_PROBES = ["Xxxx", "ZZZ", ""].freeze

def cldr_dir
  ENV["RHOELLA_CLDR_DATA"] || File.expand_path("../vendor/cldr", __dir__)
end

def plain(value)
  value.nil? ? nil : JSON.parse(JSON.generate(value))
end

def sample_keys(keys, featured, every:)
  sorted = keys.sort
  chosen = {}
  featured.each { |key| chosen[key] = true if sorted.include?(key) }
  sorted.each_with_index { |key, index| chosen[key] = true if (index % every).zero? }
  sorted.select { |key| chosen[key] }
end

def build_oracle
  add = lambda do |cases, surface, arg|
    want = plain(Rhoella.public_send(surface, arg))
    cases << { "surface" => surface, "arg" => arg, "want" => want }
  end

  cases = []

  script_keys = JSON.parse(File.read(File.join(cldr_dir, "script-metadata.json")))["scripts"].keys
  script_keys.sort.each { |key| add.call(cases, "script_metadata", key) }
  UNKNOWN_PROBES.each { |arg| add.call(cases, "script_metadata", arg) }

  territory_keys = JSON.parse(File.read(File.join(cldr_dir, "territory-info.json")))["territories"].keys
  sample_keys(territory_keys, FEATURED_TERRITORIES, every: 4).each { |key| add.call(cases, "territory_info", key) }
  UNKNOWN_PROBES.each { |arg| add.call(cases, "territory_info", arg) }

  zone_keys = JSON.parse(File.read(File.join(cldr_dir, "primary-zones.json")))["zones"].keys
  zone_keys.sort.each { |key| add.call(cases, "primary_zone", key) }
  (UNKNOWN_PROBES + ["US"]).each { |arg| add.call(cases, "primary_zone", arg) }

  calendar_keys = JSON.parse(File.read(File.join(cldr_dir, "calendar-data.json")))["calendars"].keys
  calendar_keys.sort.each { |key| add.call(cases, "calendar_data", key) }
  UNKNOWN_PROBES.each { |arg| add.call(cases, "calendar_data", arg) }

  mapping_keys = JSON.parse(File.read(File.join(cldr_dir, "code-mappings.json")))["mappings"].keys
  mapping_keys.sort.each { |key| add.call(cases, "code_mappings", key) }
  UNKNOWN_PROBES.each { |arg| add.call(cases, "code_mappings", arg) }

  groups_artifact = JSON.parse(File.read(File.join(cldr_dir, "language-groups.json")))
  groups_artifact["groups"].keys.sort.each { |key| add.call(cases, "language_group", key) }
  UNKNOWN_PROBES.each { |arg| add.call(cases, "language_group", arg) }

  sample_keys(groups_artifact["by_language"].keys, FEATURED_LANGUAGES, every: 11)
    .each { |key| add.call(cases, "language_groups", key) }
  UNKNOWN_PROBES.each { |arg| add.call(cases, "language_groups", arg) }

  {
    "generator" => "tools/register_oracle.rb",
    "cldr_release" => Rhoella::Cldr.release,
    "note" => "register surfaces: script_metadata, territory_info, primary_zone, calendar_data, code_mappings, " \
              "language_group, language_groups — want is the record (or list) for the code, null for an unknown code",
    "cases" => cases
  }
end

def check(file)
  problems = []
  data = JSON.parse(File.read(file))
  data["cases"].each_with_index do |row, index|
    got = plain(Rhoella.public_send(row["surface"], row["arg"]))
    next if got == row["want"]

    problems << "case #{index} (#{row['surface']} #{row['arg'].inspect}): #{got.inspect} != committed #{row['want'].inspect}"
    break if problems.length >= 10
  end

  regenerated = build_oracle
  if "#{StableJson.pretty(regenerated)}\n" != File.read(file)
    problems << "committed oracle differs from a fresh regeneration (#{regenerated['cases'].length} cases)"
  end

  problems.first(12).each { |problem| warn "register oracle: #{problem}" }
  if problems.empty?
    puts "register oracle: #{data['cases'].length} cases replay against the reference and regenerate byte-identically (#{file})"
    0
  else
    1
  end
end

if __FILE__ == $PROGRAM_NAME
  Rhoella::Cldr.data_path = cldr_dir

  if ARGV.include?("--check")
    file = ARGV.find { |arg| !arg.start_with?("--") } || DEFAULT_OUT
    exit check(file)
  else
    out = ARGV.find { |arg| !arg.start_with?("--") } || DEFAULT_OUT
    oracle = build_oracle
    File.write(out, "#{StableJson.pretty(oracle)}\n")
    warn "register oracle: #{oracle['cases'].length} cases -> #{out}"
  end
end
