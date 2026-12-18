# frozen_string_literal: true

# The annotations-oracle generator (rhoella/rhoella#239): the reference's
# emoji-annotation surfaces — emoji_annotations (the locale's map
# through the subtag ladder) and emoji_annotation (the record for one
# emoji with per-key ladder fallback) — as the byte-exact expectations
# the Rust, TypeScript and Python legs assert against (each vendor's
# annotations-oracle.json).
#
# The cases pin:
#
#   * "count" rows: the annotation-map size per locale — for all 78
#     baked locales plus the ladder/unknown probes (en-US, de-AT, …;
#     bo, eo, nb-NO, xx are nil).
#   * "annotation" rows: emoji_annotation(emoji, locale) for the probe
#     emoji set (😀 👍 ❤ 🎉 🚀 🐶 😃 ✅ x) over the probe locale set —
#     with the en-AU localized override (😃) and the en fallback (😀 in
#     en-AU) both pinned.
#
# Plus the whole en map under "en" and the whole en-AU override map
# under "en_au".
#
#   ruby tools/annotations_oracle.rb /tmp/annotations-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

DATA_PATH = File.expand_path("../vendor/cldr", __dir__)
Rhoella::Cldr.data_path = DATA_PATH

COUNT_PROBES = %w[
  af ar az be bg bn bs ca cs cy da de de-CH el en en-001 en-AU en-CA en-GB
  en-IN es es-419 es-MX es-US et eu fa fi fil fr fr-CA ga gl gu he hi hr hu
  hy id is it ja ka kk km kn ko lo lt lv mk mr ms mt my nl pl pt pt-PT ro ru
  sk sl sq sr sv sw ta th tr uk ur vi xh zh zh-Hant zu
  en-US de-AT en-IE en-NZ en-SG en-ZA en-150 fr-BE fr-CH it-CH nl-BE
  sr-Cyrl-ME sr-Latn-ME es-AR es-CO nb-NO bo eo xx
].freeze

ANNOTATION_PROBES = %w[😀 👍 ❤ 🎉 🚀 🐶 😃 ✅ x].freeze
ANNOTATION_LOCALES = %w[
  en de ja fr ru ar he hi th zh zh-Hant en-AU en-GB de-CH en-001
  es-419 es-MX es-US fr-CA pt-PT xh mt fil zu ka sw cy
  en-US de-AT en-IE nb-NO xx
].freeze

cases = []

COUNT_PROBES.each do |locale|
  map = Rhoella::Cldr.emoji_annotations(locale)
  cases << { "kind" => "count", "locale" => locale,
             "want" => map ? map.length : nil }
end

ANNOTATION_PROBES.each do |emoji|
  ANNOTATION_LOCALES.each do |locale|
    cases << { "kind" => "annotation", "emoji" => emoji, "locale" => locale,
               "want" => Rhoella::Cldr.emoji_annotation(emoji, locale) }
  end
end

File.write(
  ARGV.fetch(0, "annotations-oracle.json"),
  JSON.pretty_generate(
    "cldr_release" => Rhoella::Cldr.release,
    "en" => Rhoella::Cldr.emoji_annotations("en"),
    "en_au" => Rhoella::Cldr.emoji_annotations("en-AU"),
    "cases" => cases
  ) + "\n"
)
warn "annotations oracle: #{cases.length} cases"
