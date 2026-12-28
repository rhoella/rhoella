# frozen_string_literal: true

# The Windows native-TLS repro harness (rhoella/rhoella#417): each candidate
# thread/load-order case runs in a FRESH Ruby process against the installed
# rhoella gem — a Rust thread_local AccessError (the panic behind
# metanorma/metanorma-pdfa#199) aborts the process, so one process per case
# is the only way to record every outcome. Report-only: it never fails; the
# gate for the x64-mingw-ucrt artifact is platform_smoke_late_load.rb.
#
#   ruby .github/scripts/windows_tls_repro.rb
require "open3"
require "rbconfig"

CASE_SCRIPT = File.expand_path("windows_tls_repro_case.rb", __dir__)
CASES = %w[
  main_calls_after_loader_thread
  pre_existing_thread_calls_after_main_requires
  two_threads_one_loads_one_calls
  concurrent_existing_threads
  ractor_after_load
  ractor_requires_first
].freeze
ABORT_PATTERN = /cannot access a Thread Local Storage|AccessError|panicked at|abort/i

def report(line)
  puts line
  summary = ENV["GITHUB_STEP_SUMMARY"]
  File.write(summary, "#{line}\n", mode: "a") if summary && File.writable?(File.dirname(summary))
end

spec = Gem::Specification.find_by_name("rhoella")
extension = Dir.glob(File.join(spec.full_gem_path, "**", "rhoella_native.*")).first
accesses = extension ? File.binread(extension).scan(/\x65\x48\x8b[\x04\x0c\x14\x1c\x24\x2c\x34\x3c]\x25\x58\x00\x00\x00/n).length : -1
report "## Windows native-TLS repro — rhoella #{spec.version} (#{spec.platform}), #{RUBY_PLATFORM}, ruby #{RUBY_VERSION}"
report ""
report "extension: `#{extension}` — gs:0x58 native-TLS accesses: **#{accesses}** (0.3.91 carries 56; 0.3.92 carries 0)"
report ""
report "| case | outcome |"
report "|---|---|"

CASES.each do |name|
  stdout = stderr = nil
  status = nil
  Open3.popen3(RbConfig.ruby, CASE_SCRIPT, name) do |stdin, out, err, thread|
    stdin.close
    stdout = out.read
    stderr = err.read
    status = thread.value
  end
  detail = stdout.to_s.lines.find { |line| line.start_with?("CASE-OK") }&.strip
  panic = stderr.to_s.lines.find { |line| line.match?(ABORT_PATTERN) }&.strip
  if status.success? && detail
    report "| `#{name}` | ok — #{detail.delete_prefix("CASE-OK").strip} |"
  elsif panic
    report "| `#{name}` | **ABORTED** (exit #{status.exitstatus}) — `#{panic[0, 200]}` |"
  else
    error = (stderr.to_s.lines + stdout.to_s.lines).grep(/Error|error|exception/i).first&.strip
    report "| `#{name}` | ruby error (exit #{status.exitstatus}) — `#{error.to_s[0, 200]}` |"
  end
end
