# frozen_string_literal: true

# The number-format oracle generator: the reference's derived
# number_format record (rhoella-cldr#1 — the plurimath migration's
# reader surface), as the byte-exact expectations the Rust, TypeScript
# and Python legs assert against (each vendor's tests/cldr-data/
# number-format-oracle.json — the family-oracle pattern). A row pins a
# locale's whole derived record: the latn symbols, the minimum grouping
# digits, the grouping sizes, and the patterns map (decimal / percent /
# currency — the ¤ placeholder stays the host's to fill).
#
#   ruby tools/number_format_oracle.rb /tmp/number-format-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

# One locale per plural-rule family plus the major scripts (the
# units-oracle set) — and `no`, whose subtag ladder resolves to nothing
# (the package carries nb; the nil row pins that law).
LOCALES = %w[
  en-US fr de es it pt nl sv da fi el tr ja ko vi th zh
  ru uk pl be cs ar he no
].freeze

records = LOCALES.to_h do |locale|
  [locale, Rhoella::Cldr.number_format(locale)]
end

File.write(
  ARGV.fetch(0, "number-format-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "records" => records) + "\n"
)
warn "number-format oracle: #{records.length} locale records"
