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

# The wider ordering (rhoella/rhoella#417): a thread that existed before
# the load and never loaded the extension itself calls the engine after
# the loader thread is gone — the main thread here.
main_category = Rhoella.plural_category(1, "en")
raise "late-load smoke: the main thread got #{main_category.inspect} after the worker loaded" unless main_category == "one"

# The artifact property behind the abort: a windows-gnu DLL built with
# native TLS (Rust's has_thread_local, 1.101.0) reads its PE TLS block
# through the thread's TEB (`mov reg, qword ptr gs:[0x58]` — the
# _tls_index access, 56 occurrences in the 0.3.91 x64-mingw-ucrt build;
# 0 in the 1.100.1 builds). A TLS directory exists in both (the CRT's);
# the instruction is the discriminator. The x64-mingw-ucrt gem must
# carry ZERO native-TLS accesses — asserted on the built binary, not
# only in the Dockerfile.
def native_tls_accesses(path)
  data = File.binread(path)
  data.scan(/\x65\x48\x8b[\x04\x0c\x14\x1c\x24\x2c\x34\x3c]\x25\x58\x00\x00\x00/n).length
end

if RUBY_PLATFORM.include?("mingw")
  so = $LOADED_FEATURES.find { |f| f.end_with?("rhoella_native.so") }
  raise "late-load smoke: rhoella_native.so not found in $LOADED_FEATURES" unless so

  accesses = native_tls_accesses(so)
  puts "native extension: #{File.basename(so)} gs:0x58_accesses=#{accesses} target=#{Rhoella::Native.build_info&.target}"
  if Rhoella::Native.build_info&.target == "x86_64-pc-windows-gnu" && accesses.positive?
    raise "late-load smoke: the x64-mingw-ucrt extension carries #{accesses} native-TLS accesses " \
          "(gs:0x58 — rhoella/rhoella#410); it must be built with a toolchain without has_thread_local"
  end
end

puts "late-load smoke ok: #{RUBY_PLATFORM} ruby #{RUBY_VERSION} — a pre-existing thread loaded the engine " \
     "(#{engine}, rustc #{rustc}) and ran plural_category(1, en) => #{category}"
