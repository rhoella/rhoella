# frozen_string_literal: true

# The segmentation differential gate (rhoella/rhoella#442): ICU's own
# UAX #29 segmenters (Node's Intl.Segmenter: the grapheme, word and
# sentence granularities) are the ORACLE; the reference's rule engine
# over the sealed CLDR rule chains (segmentation-rules.json +
# unicode-properties.json) is the SUBJECT. The corpus is the
# segmentation oracle's cases plus a class-pair matrix generated from
# representative characters of every break class and a prose corpus in
# many scripts. Every boundary must agree, except differences the
# rulings table explains — each ruling is an observed, documented
# cause:
#
#   icu-dictionary-word    ICU's word iterator applies dictionary-based
#                          segmentation for Japanese, Chinese, Thai, Lao,
#                          Khmer and Myanmar (ICU's dictionary break
#                          engines); the UAX #29 default word rules the
#                          CLDR root and ja rulesets implement are
#                          rule-based and never dictionary-driven. The
#                          case's text contains such a character and
#                          the boundary sets differ.
#   icu-gb9c-revision      ICU 78.3 (Node 24) is built on Unicode 17 and
#                          still applies the pre-revision GB9c rule; UAX
#                          #29 revision 48 (Unicode 18.0.0) revised GB9c
#                          to \p{InCB=Linker} \p{InCB=Extend}* ×
#                          \p{InCB=Consonant} (Change 187-C47), which
#                          rhoella-cldr 0.2.54 bakes (grapheme rule 9.3
#                          override, rhoella/rhoella-cldr#177). The
#                          reference keeps Linker Extend* Consonant
#                          together without a leading consonant; ICU
#                          breaks after the Linker run.
#
#   ruby tools/segmentation_gate.rb
#   SEGMENTATION_GATE_SKIP=1 ruby tools/segmentation_gate.rb   # skip
#
# The gate needs Node >= 18 (full ICU) and is a LOCAL gate like the
# collation oracle: ICU's bundled CLDR release decides which side of a
# CLDR-data drift a case falls on (reported, never hidden). Exit 1 on
# any undocumented difference.

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
require "open3"
require "rbconfig"
require "tmpdir"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

GEM_ROOT = File.expand_path("..", __dir__)
DATA_DIR = ENV["RHOELLA_CLDR_DATA"] || File.join(GEM_ROOT, "vendor", "cldr")
Rhoella::Cldr.data_path = DATA_DIR
ORACLE = File.join(__dir__, "segmentation_oracle_icu.mjs")

if ENV["SEGMENTATION_GATE_SKIP"] == "1"
  puts "GATE[segmentation]: skipped (SEGMENTATION_GATE_SKIP=1)"
  exit 0
end

unless system("node", "--version", out: File::NULL, err: File::NULL)
  if ENV["SEGMENTATION_GATE_REQUIRE"] == "1"
    warn "GATE[segmentation]: FAIL — node not found (Intl.Segmenter needs Node >= 18)"
    exit 1
  end
  puts "GATE[segmentation]: SKIP — node not found (set SEGMENTATION_GATE_REQUIRE=1 to fail)"
  exit 0
end

# Representative characters per break class (from the UCD test data
# sample characters): one per class the rules distinguish.
CLASS_SAMPLES = {
  "grapheme" => [
    "\r", "\n", "\u0001", "\u0301", "\u200D", "\u{1F1E6}", "\u0600", "\u093E",
    "\u1100", "\u1161", "\u11A8", "\uAC00", "\uAC01", "a", "\u{1F600}",
    "\u0915", "\u094D", "\u{1F3FB}", "\u0903"
  ],
  "word" => [
    "\r", "\n", "\u000B", "\u0308", "\u00AD", "\u3031", "A", ":", ",",
    ".", "0", "_", "\u{1F1E6}", "\u05D0", "\"", "'", "\u200D", "\u231A",
    " ", "!", "\u2019", "\u0660"
  ],
  "sentence" => [
    "\r", "\n", "\u0308", "\u00AD", "\u0085", " ", "a", "A", "\u05D0",
    "0", ".", "!", ")", ",", "\u{1F600}", "-"
  ]
}.freeze

# Prose and edge texts in many scripts.
PROSE = [
  ["grapheme", nil, "Zażółć gęślą jaźń"],
  ["grapheme", nil, "Ünïcödé — e\u0301\u0323x"],
  ["grapheme", nil, "👩🏽‍🚀 2️⃣ 🇺🇸🇬🇧"],
  ["grapheme", nil, "नमस्ते क्षत्रिय हिन्दी"],
  ["grapheme", nil, "ক্\u200Dষ অক্ষর"],
  ["grapheme", nil, "각각가"],
  ["grapheme", nil, "👨‍👩‍👦‍👦🏳️‍⚧️☺️"],
  ["word", nil, "The quick brown fox jumps over the lazy dog."],
  ["word", nil, "Can't you see? It's 3.14 (approx.) — $12.50/unit."],
  ["word", nil, "Ελληνικά, Русский, العربية, עברית"],
  ["word", nil, "हिन्दी भाषा में लिखा है।"],
  ["word", nil, "This is a pen. That is an apple."],
  ["word", "en-US-POSIX", "foo.bar 3.14 U.S.A."],
  ["sentence", nil, "The quick brown fox. It jumps! Did it? Yes."],
  ["sentence", nil, "e.g. apples, oranges, etc. are fruit. Next one."],
  ["sentence", nil, "\"Hello!\" she said. Then she left."],
  ["sentence", nil, "Line one.\nLine two.\r\nLine three."],
  ["sentence", nil, "Ελληνικά. Русский! العربية؟"],
  ["sentence", nil, "「一。」二！三？"],
  ["sentence", nil, "version 1.2.3 is here. Upgrade now."]
].freeze

def matrix_cases
  cases = []
  CLASS_SAMPLES.each do |kind, samples|
    samples.each do |a|
      samples.each do |b|
        cases << { "kind" => kind, "locale" => nil, "text" => a + b }
      end
    end
  end
  # triples through the ignore and joiner classes
  middles = { "grapheme" => ["\u0301", "\u200D"], "word" => ["\u0308", "\u200D"], "sentence" => ["\u0308"] }
  middles.each do |kind, mids|
    samples = CLASS_SAMPLES[kind]
    mids.each do |m|
      samples.each do |a|
        samples.each do |b|
          cases << { "kind" => kind, "locale" => nil, "text" => a + m + b }
        end
      end
    end
  end
  cases
end

def oracle_cases
  Dir.mktmpdir do |dir|
    path = File.join(dir, "oracle.json")
    _, status = Open3.capture2e(RbConfig.ruby, File.join(__dir__, "segmentation_oracle.rb"), path)
    raise "segmentation_gate: oracle generator failed" unless status.success?

    JSON.parse(File.read(path))["cases"]
      .reject { |c| c["kind"].end_with?("_segments") || c["kind"] == "line" }
      .map { |c| { "kind" => c["kind"], "locale" => c["locale"], "text" => c["text"] } }
  end
end

# ICU's dictionary-based word segmentation scripts: Han, Hiragana,
# Katakana, Thai, Lao, Myanmar, Khmer.
DICTIONARY_WORD_RE =
  /[\u0E00-\u0E7F\u0E80-\u0EFF\u1000-\u109F\u1780-\u17FF\u3040-\u30FF\u31F0-\u31FF\u3400-\u4DBF\u4E00-\u9FFF\uF900-\uFAFF\u{20000}-\u{2FFFF}\u3005\u3007]/

# The baked Indic_Conjunct_Break ranges (Unicode 18.0.0): used by the
# icu-gb9c-revision ruling to recognise the Linker Extend* Consonant
# sequences the Unicode 17 ICU keeps apart.
INCB_RANGES = Rhoella::Cldr.unicode_properties["properties"]["Indic_Conjunct_Break"]

def incb_of(cp)
  INCB_RANGES.each do |value, ranges|
    ranges.each do |lo, hi|
      return value if cp >= lo && cp <= hi
    end
  end
  nil
end

RULINGS = [
  {
    id: "icu-dictionary-word",
    description: "ICU word segmentation uses dictionary break engines for CJK/Thai/Lao/Khmer/Myanmar; " \
                 "the CLDR rules are the rule-based UAX #29 default word rules",
    match: lambda do |kind, _locale, text, _ours, _icu|
      kind == "word" && DICTIONARY_WORD_RE.match?(text)
    end
  },
  {
    id: "icu-gb9c-revision",
    description: "ICU 78.3 (Unicode 17) applies the pre-revision GB9c; Unicode 18.0.0 revised GB9c to " \
                 "\\p{InCB=Linker} \\p{InCB=Extend}* × \\p{InCB=Consonant} (Change 187-C47), baked by rhoella-cldr 0.2.54",
    match: lambda do |kind, _locale, text, ours, icu|
      next false unless kind == "grapheme" && ours.length < icu.length && (ours - icu).empty?

      cps = text.codepoints
      # every ICU-only boundary sits before a Consonant and is not a
      # boundary for us; its left context is a Linker/Extend run with a
      # Linker (the Unicode 18 GB9c link the Unicode 17 ICU lacks)
      (icu - ours).all? do |b|
        b.positive? && b < cps.length && incb_of(cps[b]) == "Consonant" &&
          cps[0...b].reverse.take_while { |cp| %w[Linker Extend].include?(incb_of(cp)) }
                      .any? { |cp| incb_of(cp) == "Linker" }
      end
    end
  }
].freeze

cases = oracle_cases + PROSE.map { |kind, locale, text| { "kind" => kind, "locale" => locale, "text" => text } } + matrix_cases
cases.uniq! { |c| [c["kind"], c["locale"], c["text"]] }

stdout, stderr, status = Open3.capture3("node", ORACLE, stdin_data: JSON.generate({ "cases" => cases }))
unless status.success?
  warn "GATE[segmentation]: FAIL — node oracle failed: #{stderr[0, 400]}"
  exit 1
end
oracle = JSON.parse(stdout)
versions = oracle["versions"] || {}
icu_wants = oracle["cases"]

counts = Hash.new(0)
ruled = Hash.new(0)
unruled = []
samples = Hash.new { |h, k| h[k] = [] }

cases.each_with_index do |c, i|
  kind = c["kind"]
  locale = c["locale"]
  text = c["text"]
  ours = Rhoella::Segmentation.boundaries(kind, text, locale: locale)
  theirs = icu_wants[i]["want"]
  counts[kind] += 1
  if ours == theirs
    counts["#{kind}:same"] += 1
    next
  end
  ruling = RULINGS.find { |r| r[:match].call(kind, locale, text, ours, theirs) }
  if ruling
    ruled[ruling[:id]] += 1
    samples[ruling[:id]] << "#{kind} #{text.inspect}: ours=#{ours.inspect} icu=#{theirs.inspect}" if samples[ruling[:id]].size < 3
  else
    unruled << "#{kind} #{locale.inspect} #{text.inspect}\n    ours #{ours.inspect}\n    icu  #{theirs.inspect}"
  end
end

%w[grapheme word sentence].each do |kind|
  total = counts[kind]
  same = counts["#{kind}:same"]
  puts format("%-9s %6d cases  %6d agree  %6d differ", kind, total, same, total - same)
end
rp = ""
ruled.each do |id, n|
  puts "  ruled #{id}: #{n}"
  samples[id].each { |s| puts "    #{s}" }
end
puts "  undocumented differences: #{unruled.length}"
unruled.each { |u| puts "    FAIL #{u}" }

r = Rhoella::Cldr.release
puts
puts "GATE[segmentation]: ICU (Node #{versions['node']}, ICU #{versions['icu']}, CLDR #{versions['cldr']}, " \
     "Unicode #{versions['unicode']}) vs the reference over CLDR #{r}"
if unruled.empty?
  puts "GATE[segmentation]: PASS"
else
  puts "GATE[segmentation]: FAIL — #{unruled.length} undocumented difference(s)"
  exit 1
end
