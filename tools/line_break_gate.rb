# frozen_string_literal: true

# The UCD 18.0.0 break-test gate (rhoella/rhoella#442): the Unicode
# Character Database's own default break tests — LineBreakTest.txt
# (UAX #14) and the UAX #29 Grapheme/Word/SentenceBreakTest.txt files
# — run against the reference's rule engine over the sealed CLDR 49.1
# rule chains (segmentation-rules.json + unicode-properties.json).
# Every test line's ÷/× sequence must equal the engine's boundary set,
# except differences the rulings table explains — each ruling is an
# observed, documented cause:
#
#   line-break-property-default   the baked Line_Break table fills the
#                                 gaps of UCD \`extracted/DerivedLineBreak.txt\`
#                                 with XX instead of applying that
#                                 file's @missing defaults (e.g.
#                                 U+1FC00..U+1FFFD default to
#                                 Ideographic). Unassigned code points
#                                 in those ranges (U+1FFFD in the test
#                                 lines) are XX in the bake; the
#                                 engine follows the baked table. Fix:
#                                 rhoella-cldr's bake_unicode_properties
#                                 honoring @missing, then re-run.
#   line-break-lb12a-ba-gl        UAX #14 Table 4's test-rule mapping
#                                 and CLDR 49.1 exclude BA from LB12a
#                                 ([^SP BA HY HH] × GL); the UCD 18.0
#                                 test rules were generated from the
#                                 body text [^SP HY HH] × GL, so lines
#                                 with BA immediately before GL differ.
#                                 The engine follows the baked CLDR rule.
#   grapheme-gb9c-revision        UCD 18.0 revised GB9c to
#                                 \p{InCB=Linker} \p{InCB=Extend}* ×
#                                 \p{InCB=Consonant} (Change 187-C47);
#                                 CLDR 49.1's rule 9.3 is the previous
#                                 form ($LinkingConsonant … $ConjunctLinker
#                                 … × $LinkingConsonant, a leading
#                                 consonant required). The engine
#                                 follows the baked CLDR rule.
#
# The test files are fetched once from unicode.org (UCD 18.0.0,
# sha256-pinned) into the user cache (<~/.cache/rhoella>/ucd-18.0.0,
# UCD_CACHE overrides) and reused; run with LINE_BREAK_GATE_SKIP=1 to
# skip.
#
#   ruby tools/line_break_gate.rb

ENV["RHOELLA_ENGINE"] = "ruby"

require "digest"
require "json"
require "net/http"
require "uri"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

if ENV["LINE_BREAK_GATE_SKIP"] == "1"
  puts "GATE[ucd-breaks]: skipped (LINE_BREAK_GATE_SKIP=1)"
  exit 0
end

Rhoella::Cldr.data_path = ENV["RHOELLA_CLDR_DATA"] ||
                          File.expand_path("../vendor/cldr", __dir__)

UCD_VERSION = "18.0.0"
UCD_BASE = "https://www.unicode.org/Public/#{UCD_VERSION}/ucd/auxiliary"
UCD_CACHE_HOME = ENV["UCD_CACHE"].to_s.empty? ? File.join(ENV["XDG_CACHE_HOME"] || File.join(Dir.home, ".cache"), "rhoella") : File.expand_path(ENV["UCD_CACHE"])
UCD_DIR = File.join(UCD_CACHE_HOME, "ucd-#{UCD_VERSION}")

# file => [kind, pinned sha256]
SOURCES = {
  "GraphemeBreakTest.txt" => ["grapheme", "b0cf047ee94485bbdc846de2b902f5f8a815f6b674f9d04223cddadd91c9df31"],
  "WordBreakTest.txt" => ["word", "3dd70c071781276067c680d87303f60434adce7b067bd063194af374edad86a5"],
  "SentenceBreakTest.txt" => ["sentence", "84ca7516e7bd1203ab7e8d888ae77f0a0af0a254d10e09a2847000588848885c"],
  "LineBreakTest.txt" => ["line", "fd9ff9eca411080085b41471bba79ae19d9db2e16924f9770b8509f1affd3f95"]
}.freeze

def ucd_file(name)
  path = File.join(UCD_DIR, name)
  unless File.file?(path)
    warn "GATE[ucd-breaks]: fetching #{name} from #{UCD_BASE}/#{name} into #{UCD_DIR}"
    require "fileutils"
    FileUtils.mkdir_p(UCD_DIR)
    body = Net::HTTP.get(URI("#{UCD_BASE}/#{name}"))
    File.binwrite(path, body)
  end
  actual = Digest::SHA256.file(path).hexdigest
  pinned = SOURCES.fetch(name)[1]
  unless actual == pinned
    warn "GATE[ucd-breaks]: FAIL — sha256 mismatch for #{path}: #{actual} (pinned UCD #{UCD_VERSION}: #{pinned})"
    exit 1
  end
  path
rescue StandardError => e
  warn "GATE[ucd-breaks]: FAIL — cannot read or fetch #{path}: #{e.class}: #{e.message[0, 160]}"
  exit 1
end

# Parse a UCD break test file into [{ cps:, want:, line: }].
def parse_break_test(path, kind)
  cases = []
  File.foreach(path, encoding: "UTF-8") do |line|
    body = line.split("#", 2)[0].strip
    next if body.empty?

    cps = []
    want = []
    body.split.each do |tok|
      case tok
      when "÷" then want << cps.length
      when "×" then nil
      else cps << tok.to_i(16)
      end
    end
    next if cps.empty?

    # The UAX #14 lines open with × (LB2: no break at sot); the UAX #29
    # files open with ÷ (sot ÷). The engine's line list has no start
    # offset — the test's leading × at position 0 is the same statement.
    want.unshift(0) if kind != "line" && want.first != 0
    cases << { cps: cps, want: want, line: line.strip }
  end
  cases
end

PROPS = Rhoella::Cldr.unicode_properties["properties"]

def prop_value(prop, cp)
  PROPS[prop].each do |value, ranges|
    ranges.each do |lo, hi|
      return value if cp >= lo && cp <= hi
    end
  end
  nil
end

# UCD 18.0.0 derived/DerivedLineBreak.txt @missing defaults: unassigned
# code points in these ranges default to the given Line_Break value.
LINE_BREAK_MISSING_DEFAULTS = [
  [0x20A0, 0x20CF, "PR"],
  [0x3400, 0x4DBF, "ID"],
  [0x4E00, 0x9FFF, "ID"],
  [0xF900, 0xFAFF, "ID"],
  [0x1F000, 0x1F7FF, "ID"],
  [0x1F900, 0x1FAFF, "ID"],
  [0x1FC00, 0x1FFFD, "ID"],
  [0x20000, 0x2FFFD, "ID"],
  [0x30000, 0x3FFFD, "ID"]
].freeze

def missing_default?(cp)
  LINE_BREAK_MISSING_DEFAULTS.any? { |lo, hi, _| cp >= lo && cp <= hi }
end

RULINGS = [
  {
    id: "line-break-property-default",
    description: "baked Line_Break table lacks the UCD DerivedLineBreak.txt @missing defaults for unassigned " \
                 "code points (U+1FC00..U+1FFFD default to ID; the bake says XX)",
    match: lambda do |kind, cps, _extra, _missing|
      kind == "line" && cps.any? { |cp| missing_default?(cp) && prop_value("Line_Break", cp) == "XX" }
    end
  },
  {
    id: "line-break-lb12a-ba-gl",
    description: "UAX #14 Table 4 / CLDR 49.1 LB12a excludes BA ([^SP BA HY HH] × GL); the UCD 18.0 test " \
                 "rules were generated from the body text without BA",
    match: lambda do |kind, cps, extra, _missing|
      kind == "line" && !extra.empty? &&
        extra.all? do |b|
          next false unless prop_value("Line_Break", cps[b]) == "GL"

          # the effective class before GL: the base character, skipping
          # an attached CM/ZWJ run (LB9)
          j = b - 1
          j -= 1 while j > 0 && %w[CM ZWJ].include?(prop_value("Line_Break", cps[j]))
          prop_value("Line_Break", cps[j]) == "BA"
        end
    end
  },
  {
    id: "grapheme-gb9c-revision",
    description: "UCD 18.0 revised GB9c to \\p{InCB=Linker} \\p{InCB=Extend}* × \\p{InCB=Consonant}; " \
                 "CLDR 49.1 rule 9.3 is the previous form (a leading LinkingConsonant required)",
    match: lambda do |kind, cps, extra, _missing|
      kind == "grapheme" && !extra.empty? &&
        extra.all? do |b|
          right = cps[b]
          left = cps[b - 1]
          next false unless prop_value("Indic_Conjunct_Break", right) == "Consonant"

          # the left context is a run of Linker/Extend containing a Linker
          seen_linker = false
          j = b - 1
          while j >= 0
            incb = prop_value("Indic_Conjunct_Break", cps[j])
            break unless %w[Linker Extend].include?(incb)

            seen_linker = true if incb == "Linker"
            j -= 1
          end
          seen_linker || prop_value("Indic_Conjunct_Break", left) == "Linker"
        end
    end
  }
].freeze

total = 0
failed = false
SOURCES.each do |name, (kind, _sha)|
  cases = parse_break_test(ucd_file(name), kind)
  passed = 0
  ruled = Hash.new(0)
  unruled = []
  cases.each do |c|
    total += 1
    text = c[:cps].pack("U*")
    got = Rhoella::Segmentation.boundaries(kind, text)
    if got == c[:want]
      passed += 1
      next
    end
    extra = got - c[:want]
    missing = c[:want] - got
    ruling = RULINGS.find { |r| r[:match].call(kind, c[:cps], extra, missing) }
    if ruling
      ruled[ruling[:id]] += 1
    else
      unruled << c[:line]
    end
  end
  puts format("%-9s %6d cases  %6d pass  %6d ruled  %6d undocumented",
              kind, cases.length, passed, ruled.values.sum, unruled.length)
  ruled.each { |id, n| puts "    ruled #{id}: #{n}" }
  unruled.first(10).each { |l| puts "    FAIL #{l}" }
  failed ||= !unruled.empty?
end

puts
puts "GATE[ucd-breaks]: UCD #{UCD_VERSION} default break tests vs the reference over CLDR #{Rhoella::Cldr.release}"
if failed
  puts "GATE[ucd-breaks]: FAIL — undocumented differences"
  exit 1
else
  puts "GATE[ucd-breaks]: PASS (#{total} cases; every difference is ruled and documented)"
end
