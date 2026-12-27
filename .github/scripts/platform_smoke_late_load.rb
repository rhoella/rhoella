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

# The artifact property behind the abort: a PE DLL with a TLS directory
# carries Windows STATIC TLS (Rust's has_thread_local on *-windows-gnu).
# The x64-mingw-ucrt gem must have none — the toolchain pin is asserted
# here on the built binary, not only in the Dockerfile.
def pe_tls_directory(path)
  data = File.binread(path)
  pe = data[0x3C, 4].unpack1("V")
  raise "#{path}: not a PE file" unless data[pe, 4] == "PE\0\0"

  opt = pe + 24
  magic = data[opt, 2].unpack1("v")
  dirs = opt + (magic == 0x20B ? 112 : 96)
  data[dirs + 9 * 8, 4].unpack1("V").positive?
end

if RUBY_PLATFORM.include?("mingw")
  so = $LOADED_FEATURES.find { |f| f.end_with?("rhoella_native.so") }
  raise "late-load smoke: rhoella_native.so not found in $LOADED_FEATURES" unless so

  tls = pe_tls_directory(so)
  puts "native extension: #{File.basename(so)} pe_tls_directory=#{tls} target=#{Rhoella::Native.build_info&.target}"
  if Rhoella::Native.build_info&.target == "x86_64-pc-windows-gnu" && tls
    raise "late-load smoke: the x64-mingw-ucrt extension carries a PE TLS directory " \
          "(native static TLS — rhoella/rhoella#410); it must be built with a toolchain without has_thread_local"
  end
end

puts "late-load smoke ok: #{RUBY_PLATFORM} ruby #{RUBY_VERSION} — a pre-existing thread loaded the engine " \
     "(#{engine}, rustc #{rustc}) and ran plural_category(1, en) => #{category}"
