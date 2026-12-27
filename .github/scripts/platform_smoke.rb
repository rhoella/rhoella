# frozen_string_literal: true

# The installed-gem platform smoke (rhoella/rhoella#394): the cross-built
# gem of this platform must load and run the Rust engine on a runner that
# executes it. `require "rhoella"` runs the load-time publish_ractor_state!
# (the native set_data_dir path), and a CLDR-backed surface proves the
# sealed package serves — the 0.3.87 x64-mingw-ucrt segfault (#390)
# happened at exactly this first native call.
require "rhoella"

engine = Rhoella::Native.engine
category = Rhoella.plural_category(1, "en")
build = Rhoella::Native.build_info
raise "engine is #{engine.inspect}, expected rust" unless engine == "rust"
raise "plural_category(1, en) is #{category.inspect}, expected one" unless category == "one"
raise "no build info (rhoella/rhoella#395)" unless build

puts "platform smoke ok: #{RUBY_PLATFORM} ruby #{RUBY_VERSION} engine=#{engine} " \
     "plural_category=#{category} target=#{build.target} rustc=#{build.rustc}"
