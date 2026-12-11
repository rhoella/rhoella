#!/usr/bin/env ruby
# frozen_string_literal: true

# Builtins workload driver, Ruby reference leg (the mjs docstring's
# promised companion): the same catalog, the same vars and the same
# sink check as run_builtins.mjs — NUMBER, CLDR plural selects and
# isolation ON, best-of-3 format timing, JSON line to stdout.
#
#   ruby bench/run_builtins.rb [format-iters]

$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"
require "json"

# The plural arm reads the sealed package: attach the dev fixture (the
# same bytes the conformance tools point the loader at).
Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

catalog = File.read(File.join(__dir__, "catalog-builtins.ftl"))
ids = catalog.scan(/^([a-z][a-z0-9-]*) *=/).flatten
vars = { "name" => "Ronald", "date" => "Tuesday", "n" => 3, "p" => 2,
         "letter" => "A", "caption" => "Architecture overview" }
format_iters = (ARGV[0] || 400).to_i

bundle = Rhoella::Bundle.new(use_isolating: true).add_resource(catalog)
sink = ids.sum { |id| (bundle.format(id, vars) || "").length }

best = Float::INFINITY
format_iters.times do
  fresh = Rhoella::Bundle.new(use_isolating: true).add_resource(catalog)
  t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
  ids.each { |id| fresh.format(id, vars) }
  best = [best, Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0].min
end

puts JSON.generate({
  engine: "rhoella-ruby",
  format_us_per_op: (best / ids.length * 1_000_000).round(3),
  sink: sink,
  builtins: true,
  isolation: true,
})
