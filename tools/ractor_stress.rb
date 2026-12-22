# frozen_string_literal: true

# Ractor stress — four worker Ractors run a small pure-Ruby rhoella
# workload (Fluent formatting, CLDR surfaces, collation, MF2, CST).
# Before 0.3.70 this aborted CRuby 4.0 in a majority of runs — heap
# corruption under parallel Ractors and the shared GC (the ruby/ruby
# Bug #21200 class; it reproduced with the native extension unloaded):
# the trigger was calling a shareable Proc (lambda) concurrently
# (rhoella/rhoella#306). Since 0.3.70 the builtins are shareable Method
# objects and this is the regression stress: clean on 4.0.x, and Ruby
# 4.1 (per-Ractor GC) is clean either way.
#
#   bundle exec ruby tools/ractor_stress.rb        # 80 loops per worker
#   bundle exec ruby tools/ractor_stress.rb 20     # fewer loops
#
# "done" and exit 0 means the run stayed clean; a crash aborts the
# process (SIGABRT on macOS / "[BUG]" on Linux).

$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)
Rhoella::Collation.data_path = File.expand_path("../vendor/cldr", __dir__)
Rhoella.publish_ractor_state!

LOOPS = (ARGV[0] || 80).to_i

FTL = <<~'FTL'.freeze
  hello = Hello, { $name }!
  unread = You have { $count ->
      [one] one unread message
     *[other] { $count } unread messages
  }
  receipt = Receipt: { NUMBER($total) }
FTL

def work
  b = Rhoella::Bundle.new(locales: ["en-US"])
  b.add_resource(FTL)
  b.format("hello", { "name" => "x" })
  b.format("unread", { "count" => "1" })
  b.format("receipt", { "total" => "1234.5" })
  Rhoella.calendar_symbols("ja").keys.first(3)
  Rhoella.spellout(3, locale: "ja")
  Rhoella.list(%w[a b], locale: "ja")
  Rhoella::Collation.compare("ä", "b", locale: "de")
  Rhoella::Punctuation.metadata("de")["scriptCode"]
  Rhoella.mf2_format("Hello { $name }", { "name" => "x" }, locale: "en")
  Rhoella::CST.parse("k = v\n").entries.size
  Rhoella.format("Hi { $name }!", { "name" => "y" })
  Rhoella.unit_name("length-meter", locale: "de")
  Rhoella.date_pattern("ja", format: "long")
  Rhoella.number_format("hi").to_json
end

workers = Array.new(4) do
  Ractor.new do
    LOOPS.times { work }
    :ok
  end
end
puts workers.map(&:value).inspect
puts "done"
