# frozen_string_literal: true

# The punctuation-profile seal: recompute profiles/punctuation/manifest.json
# — the sha256 the loader verifies on every read (Rhoella::Punctuation).
#
#   ruby tools/seal_punctuation.rb
#
# OFFLINE TOOLING like tools/bake_cldr.rb: the profiles are AUTHORED data
# (the two Japanese traditions, GB/T 15834), never generated from CLDR —
# CLDR carries no punctuation artifacts. The seal is committed; CI verifies
# it through the specs (Rhoella::Punctuation.verify!), and re-sealing is a
# deliberate act after an intended profile edit.

require "digest"
require "json"
require "yaml"

DIR = File.expand_path("../profiles/punctuation", __dir__)

profiles = Dir.glob(File.join(DIR, "*.yml")).sort.to_h do |path|
  raw = File.binread(path)
  data = YAML.safe_load(raw)
  schema = data["schema"]
  locale = data["locale"]
  raise "#{path}: schema must be rhoella.punctuation/v1, got #{schema.inspect}" unless schema == "rhoella.punctuation/v1"
  raise "#{path}: locale #{locale.inspect} does not match the file name" unless File.basename(path, ".yml") == locale

  [locale, { "file" => File.basename(path), "sha256" => Digest::SHA256.hexdigest(raw) }]
end

raise "no profiles found under #{DIR}" if profiles.empty?

# The seal's legacy map (rhoella#102): pre-0.3.9 locale tags convert WHOLE
# to their written-language codes at the resolution boundary — no subtag
# stripping runs on a legacy key, so a Hant tag can never inherit the
# Simplified mapping. Retiring a row is a re-seal, never a code change.
LEGACY = {
  "ja" => "jpn-Jpan",
  "zh" => "zho-Hans",
  "zh-CN" => "zho-Hans",
  "zh-Hans" => "zho-Hans",
  "zh-Hans-CN" => "zho-Hans",
  "zh-Hans-SG" => "zho-Hans",
  # a Hant tag is NEVER mapped to zho-Hans: zh-Hant alone is ambiguous
  # (TW/HK are their own codes) and resolves — or misses — through the
  # structured match, never through the legacy map
  "zh-SG" => "zho-Hans",
}.freeze
legacy = LEGACY.select { |tag, key| profiles.key?(key) }

manifest = { "schema" => "rhoella.punctuation/v1", "profiles" => profiles, "legacy" => legacy }
File.write(File.join(DIR, "manifest.json"), "#{JSON.pretty_generate(manifest)}\n")
warn "sealed #{profiles.length} punctuation profiles: #{profiles.keys.join(', ')}"
