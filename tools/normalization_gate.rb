# frozen_string_literal: true

# The UCD 18.0.0 NormalizationTest gate (rhoella/rhoella#470): the
# Unicode Character Database's own normalization conformance suite —
# NormalizationTest.txt (Parts 0–5, source; NFC; NFD; NFKC; NFKD) — run
# through the reference's predefined NFC/NFD/NFKC/NFKD operations,
# which evaluate the baked UCD 18.0.0 tables on every Ractor: the
# canonical decomposition and combining-class tables
# (Rhoella::Collation::NFD_DECOMPOSITIONS /
# CANONICAL_COMBINING_CLASSES) plus the sealed normalization.json
# artifact's compatibility decompositions and Full_Composition_Exclusion
# set (rhoella-cldr 0.2.57).
#
# Every line's five columns must satisfy the file's conformance
# invariants (Part 1: c2 == toNFC(c1..c3), c4 == toNFC(c4..c5);
# c3/c5 for NFD; c4 for NFKC; c5 for NFKD across all five columns).
# The same conformance run executes inside a worker Ractor and the two
# results must match exactly (main == worker: no String#unicode_normalize
# anywhere, so the runtime's own Unicode version cannot leak in).
#
# The test file is fetched once from unicode.org (UCD 18.0.0,
# sha256-pinned) into the user cache (<~/.cache/rhoella>/ucd-18.0.0,
# UCD_CACHE overrides) and reused; run with
# NORMALIZATION_GATE_SKIP=1 to skip.
#
#   ruby tools/normalization_gate.rb

ENV["RHOELLA_ENGINE"] = "ruby"

require "digest"
require "net/http"
require "uri"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

if ENV["NORMALIZATION_GATE_SKIP"] == "1"
  puts "GATE[normalization]: skipped (NORMALIZATION_GATE_SKIP=1)"
  exit 0
end

Rhoella::Cldr.data_path = ENV["RHOELLA_CLDR_DATA"] ||
                          File.expand_path("../vendor/cldr", __dir__)

UCD_VERSION = "18.0.0"
UCD_BASE = "https://www.unicode.org/Public/#{UCD_VERSION}/ucd"
UCD_CACHE_HOME = ENV["UCD_CACHE"].to_s.empty? ? File.join(ENV["XDG_CACHE_HOME"] || File.join(Dir.home, ".cache"), "rhoella") : File.expand_path(ENV["UCD_CACHE"])
UCD_DIR = File.join(UCD_CACHE_HOME, "ucd-#{UCD_VERSION}")
NORMALIZATION_TEST = "NormalizationTest.txt"
NORMALIZATION_TEST_SHA256 = "25a50d816764b04abfb4a646d3eb2b2a803284c3873d9a06757b94fe4513dde3"

def ucd_file(name, sha256)
  path = File.join(UCD_DIR, name)
  unless File.file?(path)
    warn "GATE[normalization]: fetching #{name} from #{UCD_BASE}/#{name} into #{UCD_DIR}"
    require "fileutils"
    FileUtils.mkdir_p(UCD_DIR)
    body = Net::HTTP.get(URI("#{UCD_BASE}/#{name}"))
    File.binwrite(path, body)
  end
  actual = Digest::SHA256.file(path).hexdigest
  unless actual == sha256
    warn "GATE[normalization]: FAIL — sha256 mismatch for #{path}: #{actual} (pinned UCD #{UCD_VERSION}: #{sha256})"
    exit 1
  end
  path
rescue StandardError => e
  warn "GATE[normalization]: FAIL — cannot read or fetch #{path}: #{e.class}: #{e.message[0, 160]}"
  exit 1
end

# The conformance run: parses the file and checks the four invariants
# on every test line. Returns { part => [cases, passed, first_failures] }.
# Pure function of the file path — runs in the main Ractor and in a
# worker alike.
module NormalizationGate
  def self.run(path)
    results = {}
    part = "(none)"
    File.foreach(path) do |line|
      stripped = line.strip
      next if stripped.empty?

      if stripped.start_with?("#")
        next
      elsif stripped.start_with?("@")
        part = stripped.split(/\s+/, 2).first
        results[part] ||= { total: 0, passed: 0, failures: [] }
        next
      end
      results[part] ||= { total: 0, passed: 0, failures: [] }
      rec = results[part]

      cols = stripped.split("#", 2).first.split(";").map(&:strip)
      next unless cols.length >= 5

      c = cols[0, 5].map do |col|
        col.split(/\s+/).map { |hex| hex.to_i(16) }.pack("U*")
      end
      rec[:total] += 1
      ok = conformant?(c)
      if ok
        rec[:passed] += 1
      elsif rec[:failures].length < 10
        rec[:failures] << stripped
      end
    end
    results
  end

  def self.conformant?(c)
    c1, c2, c3, c4, c5 = c
    norm = lambda do |op, s|
      Rhoella.transliterate(s, op)
    end

    # NFC: c2 == toNFC(c1) == toNFC(c2) == toNFC(c3);
    #      c4 == toNFC(c4) == toNFC(c5)
    return false unless norm.call("NFC", c1) == c2 &&
                        norm.call("NFC", c2) == c2 &&
                        norm.call("NFC", c3) == c2 &&
                        norm.call("NFC", c4) == c4 &&
                        norm.call("NFC", c5) == c4

    # NFD: c3 == toNFD(c1) == toNFD(c2) == toNFD(c3);
    #      c5 == toNFD(c4) == toNFD(c5)
    return false unless norm.call("NFD", c1) == c3 &&
                        norm.call("NFD", c2) == c3 &&
                        norm.call("NFD", c3) == c3 &&
                        norm.call("NFD", c4) == c5 &&
                        norm.call("NFD", c5) == c5

    # NFKC: c4 == toNFKC(c1..c5)
    [c1, c2, c3, c4, c5].each do |col|
      return false unless norm.call("NFKC", col) == c4
    end

    # NFKD: c5 == toNFKD(c1..c5)
    [c1, c2, c3, c4, c5].each do |col|
      return false unless norm.call("NFKD", col) == c5
    end
    true
  end
end

path = ucd_file(NORMALIZATION_TEST, NORMALIZATION_TEST_SHA256)
Rhoella.publish_ractor_state!

main = NormalizationGate.run(path)

worker_ok = false
worker = nil
if RUBY_VERSION >= "3.1"
  begin
    worker = Ractor.new(path) { |p| NormalizationGate.run(p) }
    worker_result = defined?(Ractor::Port) ? worker.value : worker.take
    worker_ok = (worker_result == main)
    unless worker_ok
      warn "GATE[normalization]: worker Ractor result differs from the main Ractor"
    end
  rescue StandardError => e
    warn "GATE[normalization]: worker Ractor run failed: #{e.class}: #{e.message[0, 160]}"
  end
else
  worker_ok = true
  puts "GATE[normalization]: worker Ractor check skipped (Ruby #{RUBY_VERSION} < 3.1)"
end

total = 0
passed = 0
failed = false
main.each do |part, rec|
  total += rec[:total]
  passed += rec[:passed]
  bad = rec[:total] - rec[:passed]
  puts format("%-8s %6d cases  %6d pass  %6d fail", part, rec[:total], rec[:passed], bad)
  rec[:failures].each { |l| puts "    FAIL #{l[0, 140]}" }
  failed ||= bad.positive?
end

puts
puts "GATE[normalization]: UCD #{UCD_VERSION} NormalizationTest vs the reference (NFC/NFD/NFKC/NFKD over the baked tables)"
if failed || !worker_ok
  puts "GATE[normalization]: FAIL — #{total - passed} of #{total} cases failed" \
       "#{worker_ok ? '' : '; worker Ractor result differs'}"
  exit 1
else
  puts "GATE[normalization]: PASS (#{total} cases, main == worker Ractor)"
end
