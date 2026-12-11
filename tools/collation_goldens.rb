# frozen_string_literal: true

# Generates the cross-leg sort-key goldens (rhoella#38): every sealed
# collation locale — the root table plus each tailoring — probed with
# the locale's own tailored weight keys, a shared cross-script corpus
# and any extra stress words passed in. The Rust leg reproduces these
# keys byte-identically (tests/collation_tailored.rs).
#
# Usage: ruby tools/collation_goldens.rb [extra-words.json]
# The optional argument is a previous goldens file whose per-locale
# words are merged in (the hand-picked stress words stay covered).

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

# The committed vendor/cldr/ tree is the dev fixture (the same sealed
# bytes the sibling legs carry at tests/cldr-data).
Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

# The shared probes: script coverage and case/contraction shapes that
# every locale must key deterministically.
SHARED_WORDS = [
  "a", "A", "b", "z", "Z", "ä", "ö", "å", "ü", "ß", "æ", "ø", "ç", "ñ",
  "é", "đ", "ð", "þ", "ı", "中", "日", "한", "あ", "ア", "ก", "zö",
  "aA", "l!", "Ab", "1", "9", "!", "ﬁ", "…",
].freeze

collation_dir = File.expand_path("../vendor/cldr/collation", __dir__)
locales = Dir.children(collation_dir).grep(/\.json\z/).map { |f| f.sub(/\.json\z/, "") }.sort
abort("no sealed collation locales") if locales.empty?

extra = if ARGV[0]
          JSON.parse(File.read(ARGV[0])).to_h
        else
          {}
        end

def key_hex(word, locale)
  Rhoella::Collation.sort_key(word, locale: (locale == "root" ? nil : locale)).unpack1("H*")
end

out = locales.map do |locale|
  probes = []
  data = JSON.parse(File.read(File.join(collation_dir, "#{locale}.json")))
  keys = (data["weights"] || {}).keys
  # The root table's weight map is the whole UCA inventory — sample it;
  # a tailoring's map is small (and is exactly what diverges).
  keys = keys.each_slice((keys.length / 16.0).ceil).map(&:first) if keys.length > 16
  keys.each { |hex| probes << hex.split.map { |cp| cp.to_i(16) }.pack("U*") }
  probes.concat(extra[locale].to_a.map(&:first))
  probes.concat(SHARED_WORDS)
  words = probes.uniq
  [locale, words.map { |word| [word, key_hex(word, locale)] }]
end

puts JSON.pretty_generate(out)
