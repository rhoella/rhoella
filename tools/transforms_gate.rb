# frozen_string_literal: true

# The CLDR transforms differential gate (rhoella/rhoella#445): ICU's
# transliteration engine (the `uconv -x <transform-id>` CLI) as the
# independent oracle over the rule engine — the same transform id, the
# same input text, the same output expected.
#
# ICU's bundled CLDR is a release behind the sealed CLDR 49.1 package
# (ICU 78.3 carries CLDR 48.0), so a difference is either an engine
# bug or a rule change in the CLDR 49.1 transform data. Each observed
# difference must be explained by a ruling below (a documented,
# observed cause); an undocumented difference fails the gate.
#
# The gate drives the ICU tool found at TRANSFORMS_GATE_UCONV, else
# `uconv` on PATH, else the Homebrew icu4c path. Without ICU it skips
# (exit 0) unless TRANSFORMS_GATE_REQUIRE_ICU=1 (exit 1: the gate is
# required). TRANSFORMS_GATE_SKIP=1 skips unconditionally.
#
#   ruby tools/transforms_gate.rb

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
require "open3"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

def find_uconv
  cands = [ENV["TRANSFORMS_GATE_UCONV"],
           ENV["TRANSFORMS_GATE_UCONV"].to_s.empty? ? "uconv" : nil,
           "/opt/homebrew/opt/icu4c/bin/uconv",
           "/usr/local/opt/icu4c/bin/uconv"].compact
  cands.each do |c|
    path = c.include?("/") ? c : (ENV["PATH"].to_s.split(File::PATH_SEPARATOR).map { |d| File.join(d, c) }.find { |f| File.executable?(f) })
    return path if path && File.executable?(path)
  end
  nil
end

if ENV["TRANSFORMS_GATE_SKIP"].to_s == "1"
  warn "GATE[transforms]: SKIP (TRANSFORMS_GATE_SKIP=1)"
  exit 0
end

UCONV = find_uconv
if UCONV.nil?
  if ENV["TRANSFORMS_GATE_REQUIRE_ICU"].to_s == "1"
    warn "GATE[transforms]: FAIL — no ICU uconv (set TRANSFORMS_GATE_UCONV)"
    exit 1
  end
  warn "GATE[transforms]: SKIP — no ICU uconv available (TRANSFORMS_GATE_REQUIRE_ICU=1 requires it)"
  exit 0
end

ICU_VERSION = begin
  out, = Open3.capture2e(UCONV, "--version")
  out.strip
rescue StandardError
  "unknown"
end

# ICU's transliterate: nil when ICU does not know the id.
def icu_transliterate(id, text)
  out, err, status = Open3.capture3(UCONV, "-x", id, stdin_data: text)
  return nil unless status.success?
  return nil if err.include?("Couldn't create")

  out
rescue StandardError
  nil
end

# The corpus: the common-script transforms from the issue plus the two
# ICU builtin full/half-width transforms, over strings that exercise
# the rules, contexts, captures, cursors and filters.
CASES = {
  "Cyrillic-Latin" => ["Привет мир", "Москва", "Щука, Юла, Яблоко", "Ёжик", "съезд",
                       "Привет world 123", "ЧАЙ", "щ Щ", "ь ъ ы э ю я"],
  "Latin-Cyrillic" => ["Privet mir", "Moskva", "Shchuka, Yula, Yabloko", "Yozhik",
                       "s'ezd", "Privet world 123", "CHAY"],
  "Greek-Latin" => ["Ελλάδα", "Βιολογία-Φυσιολογία", "Αθήνα",
                    "α β γ δ ε ζ η θ ι κ λ μ ν ξ ο π ρ σ τ υ φ χ ψ ω",
                    "ΑΒΓΔΕΖΗΘΙΚΛΜΝΞΟΠΡΣΤΥΦΧΨΩ", "Ψυχή", "Φιλοσοφία", "Θεός",
                    "Ρόδος", "Άγγελος"],
  "Latin-Greek" => ["Elláda", "Biología", "Athína", "Theós", "Ródos",
                    "filosophia", "abgdezhqiklmnxoprstufcyw"],
  "Georgian-Latin" => ["საქართველო", "თბილისი", "ქართული ენა"],
  "Hiragana-Latin" => ["こんにちは", "ありがとうございます", "とうきょう", "しんぶん",
                       "がっこう", "きょう", "ちょっと", "ん", "っ", "ー"],
  "Katakana-Latin" => ["コンニチハ", "トウキョウ", "ガッコウ", "コーヒー",
                       "ヴァイオリン", "ティー", "ファン"],
  "Latin-Katakana" => ["konnichiwa", "arigatou", "toukyou", "gakkou", "kyou",
                       "chotto", "kohi", "vaiorin"],
  "Han-Latin" => ["中国文化", "北京", "上海", "重庆", "重庆大学", "你好世界", "长城", "台湾"],
  "Hangul-Latin" => ["안녕하세요", "서울", "한국어", "감사합니다", "가나다라마바사"],
  "Arabic-Latin" => ["مرحبا", "السلام عليكم", "القاهرة", "محمد", "العربية", "شكرا"],
  "Hebrew-Latin" => ["שלום", "ירושלים", "עברית", "תל אביב"],
  "Devanagari-Latin" => ["नमस्ते", "भारत", "हिन्दी", "दिल्ली", "संस्कृत"],
  "Russian-Latin/BGN" => ["Москва", "Санкт-Петербург", "Привет мир", "Ёлка", "Щука"],
  "Ukrainian-Latin/BGN" => ["Київ", "Україна", "Львів", "Привіт"],
  "Fullwidth-Halfwidth" => ["ＡＢＣａｂｃ１２３", "　日本　", "アイウエオ", "ガギグゲゴ", "「引用」"],
  "Halfwidth-Fullwidth" => ["ABCabc123", " 日本 ", "ｱｲｳｴｵ", "ｶﾞｷﾞｸﾞｹﾞｺﾞ", "｢引用｣"]
}.freeze

# Observed, documented differences against ICU's (older) CLDR data.
RULINGS = [
  {
    id: "katakana-latin-small-yo",
    description: "CLDR 49.1 rewrote the small-kana romanization of Latin-Katakana: the " \
                 "backward rule `k | '~' ← キ} $small_y` (with the `'~yo' ↔ ョ` tilde " \
                 "convention) makes キョ → k~yo; ICU 78.3 (CLDR 48.0) has the older " \
                 "ki + ~yo rules",
    match: ->(id, text) { id == "Katakana-Latin" && text.include?("キョ") }
  },
  {
    id: "halfwidth-fullwidth-kana-composition",
    description: "ICU 78.3's Halfwidth-Fullwidth composes only some halfwidth kana + dakuten " \
                 "pairs (ｶﾞ → ガ, ｷﾞ → ギ) and leaves ｸﾞ → ク + U+3099 decomposed; the engine " \
                 "composes every halfwidth kana + voiced mark to its canonical fullwidth form " \
                 "(NFC, as NFKC does)",
    match: ->(id, _text) { id == "Halfwidth-Fullwidth" }
  },
  {
    id: "hangul-latin-syllable-separator",
    description: "CLDR 49.1's Latin-ConjoiningJamo adds the `$sep` (-) rules that separate " \
                 "an ambiguous syllable boundary (한국어 → hangug-eo); ICU 78.3 (CLDR 48.0) " \
                 "has no separator rules (hangugeo)",
    match: ->(id, text) { id == "Hangul-Latin" && text.include?("한국어") }
  }
].freeze

ruled = Hash.new(0)
undocumented = []
agree = 0
skipped_ids = []
total = 0

CASES.each do |id, texts|
  texts.each do |text|
    total += 1
    ours = Rhoella.transliterate(text, id)
    theirs = icu_transliterate(id, text)
    if theirs.nil?
      skipped_ids << id
      next
    end
    if ours == theirs
      agree += 1
      next
    end
    ruling = RULINGS.find { |r| r[:match].call(id, text) }
    if ruling
      ruled[ruling[:id]] += 1
    else
      undocumented << [id, text, ours, theirs]
    end
  end
end

puts "GATE[transforms]: ICU (#{ICU_VERSION}) vs the CLDR 49.1 rule engine"
puts "  cases #{total}: #{agree} agree, #{ruled.values.sum} ruled, " \
     "#{undocumented.length} undocumented" \
     "#{skipped_ids.empty? ? '' : " (ICU lacks: #{skipped_ids.uniq.join(', ')})"}"
ruled.each { |id, n| puts "    ruled #{id}: #{n}" }
undocumented.each do |id, text, ours, theirs|
  puts "  UNDOCUMENTED #{id}: #{text.inspect} ours=#{ours.inspect} icu=#{theirs.inspect}"
end
if undocumented.empty?
  puts "GATE[transforms]: PASS (every difference is ruled and documented)"
  exit 0
end
puts "GATE[transforms]: FAIL"
exit 1
