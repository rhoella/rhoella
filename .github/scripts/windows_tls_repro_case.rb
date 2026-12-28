# frozen_string_literal: true

# One candidate of the Windows native-TLS repro (rhoella/rhoella#417): the
# process loads rhoella and calls the engine in the thread order ARGV[0]
# names, then prints "CASE-OK …" and exits 0. A Rust thread_local
# AccessError aborts the process instead (a non-zero exit, the panic on
# stderr, no Ruby backtrace) — the harness reads that outcome.
require "thread"

case_name = ARGV[0]

def check(category, what)
  raise "#{what}: plural_category returned #{category.inspect}" unless category == "one"
end

# Ractor#value is Ruby 4.0's name for Ractor#take.
def ractor_value(ractor)
  ractor.respond_to?(:value) ? ractor.value : ractor.take
end

# "rust" on a native gem, "ruby" on the reference engine (no Native module).
def engine_name
  Rhoella.const_defined?(:Native) ? Rhoella::Native.engine : "ruby"
end

def build_detail
  return "target=none rustc=none" unless Rhoella.const_defined?(:Native)
  info = Rhoella::Native.build_info
  "target=#{info&.target} rustc=#{info&.rustc}"
end

case case_name
when "main_calls_after_loader_thread"
  # A worker thread loads the extension and exits; the main thread — which
  # existed before the load — calls the engine afterwards.
  loaded = Queue.new
  Thread.new { require "rhoella"; loaded << engine_name }.join
  check(Rhoella.plural_category(1, "en"), "main thread after the loader thread")
  puts "CASE-OK the main thread called the engine after a worker loaded it (#{loaded.pop})"
when "pre_existing_thread_calls_after_main_requires"
  # The main thread loads; a thread that existed before the load calls.
  ready = Queue.new
  go = Queue.new
  result = Queue.new
  worker = Thread.new do
    ready << true
    go.pop
    begin
      result << Rhoella.plural_category(1, "en")
    rescue Exception => e # rubocop:disable Lint/RescueException
      result << e
    end
  end
  ready.pop
  require "rhoella"
  go << true
  worker.join
  outcome = result.pop
  raise outcome if outcome.is_a?(Exception)
  check(outcome, "a pre-existing thread after main loaded")
  puts "CASE-OK a pre-existing thread called the engine after the main thread loaded it (#{outcome})"
when "two_threads_one_loads_one_calls"
  # Thread A loads and calls, then exits; thread B — which never loaded —
  # calls afterwards.
  ready = Queue.new
  go = Queue.new
  results = Queue.new
  loader = Thread.new { ready << true; go.pop; require "rhoella"; results << Rhoella.plural_category(1, "en") }
  caller = Thread.new { ready << true; go.pop; results << Rhoella.plural_category(1, "en") }
  2.times { ready.pop }
  go << true
  loader.join
  go << true
  caller.join
  a = results.pop
  b = results.pop
  raise "loader got #{a.inspect}" unless a == "one"
  raise "the thread that never loaded got #{b.inspect}" unless b == "one"
  puts "CASE-OK a thread that never loaded the extension called the engine after the loader exited (#{b})"
when "concurrent_existing_threads"
  # Four threads created before the load all call the engine afterwards.
  count = 4
  ready = Queue.new
  go = Queue.new
  results = Queue.new
  threads = Array.new(count) do |i|
    Thread.new do
      ready << true
      go.pop
      begin
        results << [i, Rhoella.plural_category(1, "en")]
      rescue Exception => e # rubocop:disable Lint/RescueException
        results << [i, e]
      end
    end
  end
  count.times { ready.pop }
  require "rhoella"
  count.times { go << true }
  threads.each(&:join)
  failures = Array.new(count) { results.pop }.select { |_, value| value.is_a?(Exception) || value != "one" }
  raise failures.inspect unless failures.empty?
  puts "CASE-OK #{count} pre-existing threads called the engine after the main thread loaded it"
when "ractor_after_load"
  # A Ractor (a new native thread) calls the engine after the main Ractor
  # loaded the extension.
  require "rhoella"
  category = ractor_value(Ractor.new { Rhoella.plural_category(1, "en") })
  check(category, "a Ractor after the main Ractor loaded")
  puts "CASE-OK a Ractor called the engine after the main Ractor loaded it (#{category})"
when "ractor_requires_first"
  # A worker Ractor loads the extension (the main Ractor never does) and
  # calls it; then the main Ractor calls it.
  category = ractor_value(Ractor.new do
    require "rhoella"
    Rhoella.plural_category(1, "en")
  end)
  check(category, "the Ractor that loaded")
  check(Rhoella.plural_category(1, "en"), "the main Ractor after a Ractor loaded")
  puts "CASE-OK a Ractor loaded the extension, called it, and the main Ractor called it after"
else
  abort "unknown case #{case_name.inspect}"
end

puts "CASE-DETAIL #{RUBY_PLATFORM} ruby #{RUBY_VERSION} #{build_detail} engine=#{engine_name}"
