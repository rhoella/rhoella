# frozen_string_literal: true

# The late-load platform smoke (rhoella/rhoella#410): a thread that exists
# BEFORE the extension is loaded must still be able to load it and call the
# engine. A Windows DLL built with native windows-gnu TLS (Rust 1.101.0
# enabled has_thread_local on *-windows-gnu) initialises its TLS block for
# the loading thread and threads created afterwards only; a pre-existing
# thread's first std thread_local access (the HashMap RandomState keys on
# the native data path, the panic machinery) aborts the host with no Ruby
# backtrace (metanorma/metanorma-pdfa#199). The x64-mingw-ucrt image pins
# the last toolchain without that TLS model; this probe is the gate.
require "thread"

ready = Queue.new
go = Queue.new
result = Queue.new

# The thread exists before `require "rhoella"` runs anywhere in the process.
worker = Thread.new do
  ready << true
  go.pop
  begin
    require "rhoella"
    result << [Rhoella::Native.engine, Rhoella.plural_category(1, "en"), Rhoella::Native.build_info&.rustc]
  rescue Exception => e # rubocop:disable Lint/RescueException
    result << e
  end
end
ready.pop
sleep 0.2
go << true
worker.join

outcome = result.pop
raise "late-load smoke: the pre-existing thread raised #{outcome.class}: #{outcome.message}" if outcome.is_a?(Exception)

engine, category, rustc = outcome
raise "late-load smoke: engine is #{engine.inspect}, expected rust" unless engine == "rust"
raise "late-load smoke: plural_category(1, en) is #{category.inspect}, expected one" unless category == "one"

puts "late-load smoke ok: #{RUBY_PLATFORM} ruby #{RUBY_VERSION} — a pre-existing thread loaded the engine " \
     "(#{engine}, rustc #{rustc}) and ran plural_category(1, en) => #{category}"
