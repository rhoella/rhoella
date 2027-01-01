# frozen_string_literal: true

# The Unicode normalization oracle (rhoella/rhoella#470): the reference's
# NFC / NFD / NFKC / NFKD over the baked UCD 18.0.0 tables — the sealed
# rhoella-cldr normalization.json compatibility decompositions and
# Full_Composition_Exclusion set plus the canonical decomposition and
# combining-class tables (Rhoella::Collation::NFD_DECOMPOSITIONS /
# CANONICAL_COMBINING_CLASSES) — as the byte-exact expectations the
# TypeScript and Python legs replay (fixtures/normalization-oracle.json
# in the ports; spec replay in this repository). The four operations
# evaluate the baked tables on every Ractor (main and worker alike), so
# the oracle never depends on the host runtime's own Unicode version.
#
#   ruby tools/normalization_oracle.rb            # regenerate testsuite/fuzz/normalization-oracle.json
#   ruby tools/normalization_oracle.rb --check    # replay + verify the committed oracle (CI)
#   ruby tools/normalization_oracle.rb [OUT]      # regenerate to OUT
#
# The corpus is two deterministic parts:
#
# 1. Curated specials — the UCD 18.0.0-new compatibility entries (the 68
#    code points an older runtime normalizer leaves alone), the 34
#    combining classes added in UCD 18.0.0 (each beside an existing
#    mark of a different class), a sample of the Full_Composition_Exclusion
#    code points and their canonical decompositions, Hangul syllables and
#    jamo, singleton decompositions and canonical composition pairs
#    (including the U+212B / U+00C5 shadow), multi-class reorderings,
#    compatibility strings (ligatures, wide forms, fractions, enclosed
#    and square forms, halfwidth kana) and astral forms.
# 2. A systematic slice of the UCD 18.0.0 NormalizationTest.txt
#    (sha256-pinned, cached like tools/normalization_gate.rb; the full
#    file is the gate's 20,171-case run): all of Parts 0, 3 and 5, every
#    3rd line of Part 4, every 50th of Part 1 and every 25th of Part 2;
#    each sampled line's first column (c1) is the input.
#
# Every case records the input as Unicode code points and the reference's
# four results (nfc, nfd, nfkc, nfkd) as code point arrays. `--check`
# replays every case through the reference and, when the UCD file is
# cached or fetchable, regenerates the oracle and requires the committed
# file to be byte-identical.

ENV["RHOELLA_ENGINE"] = "ruby"

require "digest"
require "fileutils"
require "json"
require "net/http"
require "uri"
require_relative "stable_json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

DEFAULT_OUT = File.expand_path("../testsuite/fuzz/normalization-oracle.json", __dir__)

UCD_VERSION = "18.0.0"
UCD_BASE = "https://www.unicode.org/Public/#{UCD_VERSION}/ucd"
NORMALIZATION_TEST = "NormalizationTest.txt"
NORMALIZATION_TEST_SHA256 = "25a50d816764b04abfb4a646d3eb2b2a803284c3873d9a06757b94fe4513dde3"
SAMPLE_NOTE = "Parts 0, 3 and 5 complete; Part 4 every 3rd line; Part 1 every 50th; Part 2 every 25th"
OPS = { "nfc" => "NFC", "nfd" => "NFD", "nfkc" => "NFKC", "nfkd" => "NFKD" }.freeze

# The 68 compatibility-decomposition entries that are new in UCD 18.0.0
# (absent from Unicode 17's normalizer): NFKC/NFKD expand them here,
# while a runtime whose normalizer carries an older Unicode leaves them
# alone. Frozen so the oracle is identical on every Ruby in the matrix.
NEW_COMPAT_18 = [
  0x0558, 0x058B, 0x058C, 0x209D, 0x209E, 0x209F, 0x107BB, 0x107BC, 0x107BD, 0x107BE,
  0x107BF, 0x1B123, 0x1B124, 0x1B125, 0x1B126, 0x1D6A6, 0x1DF95, 0x1DFCD, 0x1DFCE, 0x1DFCF,
  0x1DFD0, 0x1DFD1, 0x1DFD2, 0x1DFD3, 0x1DFD4, 0x1DFD5, 0x1DFD6, 0x1DFD7, 0x1DFD8, 0x1DFD9,
  0x1DFDA, 0x1DFDB, 0x1DFDC, 0x1DFDD, 0x1DFDE, 0x1DFDF, 0x1DFE0, 0x1DFE1, 0x1DFE2, 0x1DFE3,
  0x1DFE4, 0x1DFE5, 0x1DFE6, 0x1DFE7, 0x1DFE8, 0x1DFE9, 0x1DFEA, 0x1DFEB, 0x1DFEC, 0x1DFED,
  0x1DFEE, 0x1DFEF, 0x1DFF0, 0x1DFF1, 0x1DFF2, 0x1DFF3, 0x1DFF4, 0x1DFF5, 0x1DFF6, 0x1DFF7,
  0x1DFF8, 0x1DFF9, 0x1DFFA, 0x1DFFB, 0x1DFFC, 0x1DFFD, 0x1DFFE, 0x1DFFF
].freeze

# The 34 combining classes added in UCD 18.0.0 (the canonical
# combining-class table is 1,002 entries; these are the ones absent from
# Unicode 17): each is exercised beside a mark of another class so the
# canonical ordering is pinned.
NEW_CCC_18 = [
  0x05C8, 0x05C9, 0x1ADE, 0x1ADF, 0x1AEC, 0x1AED, 0x1AEE, 0x1AEF, 0x1AF0, 0x10ECB,
  0x10ECC, 0x10ECD, 0x10ECE, 0x10ECF, 0x10EF0, 0x10EF1, 0x10EF2, 0x10EF3, 0x10EF4, 0x10EF5,
  0x10EF6, 0x10EF7, 0x10EF8, 0x10EF9, 0x1D127, 0x1D128, 0x1D250, 0x1D251, 0x1D252, 0x1D25B,
  0x1D25C, 0x1D25F, 0x1D280, 0x1D281
].freeze

def codepoints(str)
  str.codepoints
end

def norm_case(str)
  input = codepoints(str)
  row = { "input" => input }
  OPS.each { |key, op| row[key] = codepoints(Rhoella.transliterate(str, op)) }
  row
end

def ucd_dir
  home = if ENV["UCD_CACHE"].to_s.empty?
           File.join(ENV["XDG_CACHE_HOME"] || File.join(Dir.home, ".cache"), "rhoella")
         else
           File.expand_path(ENV["UCD_CACHE"])
         end
  File.join(home, "ucd-#{UCD_VERSION}")
end

def ucd_file(name, sha256, fetch: true)
  path = File.join(ucd_dir, name)
  unless File.file?(path)
    raise "#{name} is not cached (#{path})" unless fetch

    FileUtils.mkdir_p(ucd_dir)
    uri = URI("#{UCD_BASE}/#{name}")
    http = Net::HTTP.new(uri.host, uri.port)
    http.use_ssl = uri.scheme == "https"
    http.open_timeout = 15
    http.read_timeout = 60
    body = http.get(uri.request_uri).body
    raise "fetching #{uri} failed" if body.nil? || body.empty?

    File.binwrite(path, body)
  end
  actual = Digest::SHA256.file(path).hexdigest
  raise "sha256 mismatch for #{path}: #{actual} (pinned UCD #{UCD_VERSION}: #{sha256})" unless actual == sha256

  path
end

def curated_strings
  out = []

  # UCD 18.0.0-new compatibility entries, alone and beside a base.
  NEW_COMPAT_18.each { |cp| out << [cp].pack("U*") }
  NEW_COMPAT_18.first(4).each { |cp| out << "a#{ [cp].pack('U*') }" }

  # UCD 18.0.0-new combining classes: canonical ordering against the
  # acute accent (ccc 230) in both orders.
  NEW_CCC_18.each do |cp|
    ch = [cp].pack("U*")
    out << "a\u0301#{ch}"
    out << "a#{ch}\u0301"
  end

  # Composition exclusions: a sample of the baked Full_Composition_Exclusion
  # list, each alone and as the canonical decomposition it refuses to compose.
  exclusions = (Rhoella::Cldr.normalization["composition_exclusions"] || [])
  exclusions.each_with_index do |token, index|
    next unless (index % 28).zero?

    cp = token.delete_prefix("U+").to_i(16)
    out << [cp].pack("U*")
    decomposition = Rhoella::Collation::NFD_DECOMPOSITIONS[cp]
    out << decomposition.pack("U*") if decomposition
  end

  # Singleton decompositions, the U+212B / U+00C5 composition shadow and
  # canonical composition pairs.
  out.concat([
    "\u212B", "\u2126", "\u212A", "A\u030A", "A\u030A\u0301", "\u212B\u0301", "\u212B\u0323",
    "\u00C5", "\u0041\u030A", "\u0041\u030A\u0301", "\u0958", "\u0915\u093C", "\u093C\u0915",
    "\u09DC", "\u09A1\u09BC", "\u0F43", "\u0F42\u0FB7", "\u1E9B\u0323", "\u1E9B", "\u017F\u0307",
    "\uFB01", "\uFB02", "\uFB03", "\u00A8", "\u00BD", "\u2460", "\u338F", "\uFF21", "\uFF41",
    "\u0132", "\u01C4", "\u01C5", "\u01C6", "e\u0301", "E\u0301", "n\u0303", "o\u0302",
    "u\u0308", "c\u0327", "s\u030C"
  ])

  # Hangul: syllable boundaries, jamo composition and decomposition.
  out.concat([
    "\uAC00", "\uAC01", "\uD7A3", "\u1100", "\u1161", "\u11A8",
    "\u1100\u1161", "\u1100\u1161\u11A8", "\uAC00\u11A8", "\uD7A3\u11A8",
    "\u1100\u1161\u11A8\u1100", "\u3131\u314F", "\uAC00\u0301",
    "\uAC00\u11A8\u11A8", "\u1100\u1161\u11A8\u11A8"
  ])

  # Canonical reorderings across combining classes.
  out.concat([
    "a\u0308\u0323", "a\u0323\u0308", "\u0301a", "a\u0301\u0300", "a\u0300\u0301",
    "\u0301\u0308\u0323a", "a\u0345\u0301", "a\u0301\u0345", "o\u0302\u0323", "\u0323\u0302",
    "e\u0301\u0323", "q\u0307\u0323", "\u1E0B\u0323", "\u1E0D\u0307", "a\u05B0\u05B8",
    "a\u05B8\u05B0", "a\u0F71\u0F72", "a\u0334\u0301", "a\u0301\u0334"
  ])

  # Compatibility strings: ligatures, kana, wide, enclosed, square and
  # mathematical forms.
  out.concat([
    "\u3371", "\u337B", "\u337F", "\u33C2", "\u3200", "\u3300", "\uFF9E\uFF70",
    "\uFF76\uFF9E", "\u30AB\u3099", "\u30AB\u3099\u30FC", "\u338E", "\u2469",
    "\u2473", "\u24EA", "\u1D400", "\u1D7CE", "\u2100", "\u2105", "\u2116",
    "\u2121", "\u33A1", "\u33A8", "\u{1D400}\u{1D401}\u{1D402}", "\u{1F600}",
    "a\u{1F600}b", "\u{107BB}", "\u{1B123}"
  ])

  out
end

def ucd_slice_strings(path)
  out = []
  part = nil
  index = 0
  File.foreach(path) do |line|
    stripped = line.strip
    next if stripped.empty?

    if stripped.start_with?("#")
      next
    elsif stripped.start_with?("@")
      part = stripped.split(/\s+/, 2).first
      index = 0
      next
    end

    cols = stripped.split("#", 2).first.split(";").map(&:strip)
    next unless cols.length >= 5

    take = case part
           when "@Part0", "@Part3", "@Part5" then true
           when "@Part4" then (index % 3).zero?
           when "@Part1" then (index % 50).zero?
           when "@Part2" then (index % 25).zero?
           else false
           end
    index += 1
    next unless take

    cps = cols[0].split(/\s+/).map { |hex| hex.to_i(16) }
    out << cps.pack("U*")
  end
  out
end

def build_oracle
  curated = curated_strings
  ucd_path = ucd_file(NORMALIZATION_TEST, NORMALIZATION_TEST_SHA256)
  sampled = ucd_slice_strings(ucd_path)

  cases = []
  seen = {}
  (curated + sampled).each do |str|
    input = codepoints(str)
    next if seen[input]

    seen[input] = true
    cases << norm_case(str)
  end

  {
    "generator" => "tools/normalization_oracle.rb",
    "unicode_version" => UCD_VERSION,
    "cldr_release" => Rhoella::Cldr.release,
    "source" => {
      "name" => NORMALIZATION_TEST,
      "url" => "#{UCD_BASE}/#{NORMALIZATION_TEST}",
      "sha256" => NORMALIZATION_TEST_SHA256,
      "sample" => SAMPLE_NOTE
    },
    "note" => "input is a Unicode code point array; nfc/nfd/nfkc/nfkd are the reference's results over the baked UCD 18.0.0 tables",
    "cases" => cases
  }
end

def check(file)
  problems = []
  data = JSON.parse(File.read(file))
  cases = data["cases"]
  unless cases.is_a?(Array) && !cases.empty?
    problems << "no cases in #{file}"
    cases = []
  end
  problems << "unicode_version #{data['unicode_version'].inspect} != #{UCD_VERSION}" unless data["unicode_version"] == UCD_VERSION

  cases.each_with_index do |row, i|
    input = row["input"]
    unless input.is_a?(Array) && input.all? { |c| c.is_a?(Integer) }
      problems << "case #{i}: input is not a code point array"
      break
    end
    str = input.pack("U*")
    OPS.each do |key, op|
      got = codepoints(Rhoella.transliterate(str, op))
      next if got == row[key]

      problems << "case #{i} (#{input.inspect}): #{op} #{got.inspect} != committed #{row[key].inspect}"
      break
    end
    break if problems.length >= 10
  end

  regenerated = begin
    build_oracle
  rescue StandardError => e
    warn "normalization oracle: UCD source unavailable (#{e.message[0, 120]}); replay-only check"
    nil
  end
  if regenerated
    bytes = "#{StableJson.pretty(regenerated)}\n"
    if bytes != File.read(file)
      problems << "committed oracle differs from a fresh regeneration (#{regenerated['cases'].length} cases)"
    end
  end

  problems.first(12).each { |p| warn "normalization oracle: #{p}" }
  if problems.empty?
    puts "normalization oracle: #{cases.length} cases replay against the reference#{regenerated ? ' and regenerate byte-identically' : ''} (#{file})"
    0
  else
    1
  end
end

if __FILE__ == $PROGRAM_NAME
  Rhoella::Cldr.data_path = ENV["RHOELLA_CLDR_DATA"] || File.expand_path("../vendor/cldr", __dir__)

  if ARGV.include?("--check")
    file = ARGV.find { |a| !a.start_with?("--") } || DEFAULT_OUT
    exit check(file)
  else
    out = ARGV.find { |a| !a.start_with?("--") } || DEFAULT_OUT
    oracle = build_oracle
    File.write(out, "#{StableJson.pretty(oracle)}\n")
    warn "normalization oracle: #{oracle['cases'].length} cases -> #{out}"
  end
end
