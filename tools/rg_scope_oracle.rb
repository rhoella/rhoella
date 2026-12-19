# frozen_string_literal: true

# The rg-scope-oracle generator (rhoella/rhoella#261): the reference's
# rg_scope surface — the ordered rgPath declarations of the CLDR
# supplemental rgScope.xml — as the byte-exact expectation the Rust,
# TypeScript and Python legs assert against (each vendor's
# tests/cldr-data/rg-scope-oracle.json).
#
#   ruby tools/rg_scope_oracle.rb /tmp/rg-scope-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

paths = Rhoella.rg_scope
raise "no rg scope paths" if paths.empty?

File.write(
  ARGV.fetch(0, "rg-scope-oracle.json"),
  JSON.pretty_generate("cldr_release" => Rhoella::Cldr.release, "rg_scope" => paths) + "\n"
)
warn "rg-scope oracle: #{paths.length} paths"
