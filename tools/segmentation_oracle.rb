# frozen_string_literal: true

# The segmentation oracle (rhoella/rhoella#442): the reference's
# grapheme_boundaries / word_boundaries / sentence_boundaries /
# line_break_opportunities / segment surfaces as the byte-exact
# expectations the Rust, TypeScript and Python legs assert against
# (tests/cldr-data/segmentation-oracle.json, fixtures/cldr/... in the
# ports). Every case carries the kind, the locale argument (null for
# the root ruleset), the input text and the reference's boundary
# offsets — Unicode code point indices, the convention recorded in
# `offset_unit` — or the segments (for the `segment` cases).
#
#   ruby tools/segmentation_oracle.rb /tmp/segmentation-oracle.json
#
# The corpus covers the root rulesets' rule families plus the five
# baked locale override sections (el, en-US-POSIX, ja, zh-Hant) and
# their subtag ladders (ja-JP, zh-Hant-TW, el-GR, zh-Hans -> zh,
# en-US-POSIX exact) — and a locale with no override (fr, xx) falling
# back to the root chain.

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

# The root-ruleset corpus, one list per kind.
ROOT_TEXTS = {
  "grapheme" => [
    "Hello, world!",
    "e\u0301", "a\u0308\u0323b", "o\u0302\u0323", "\u0301abc", " \u0301",
    "\r\n", "a\r\nb", "a\rb\nc\nd", "\u0001x\u0002", "\r\n\u0301",
    "\u200D", "a\u200Db", "\u200B\u200B",
    "각", "가각", "각가", "\u1100\u1161\u11A8\u1100", "가\u11A8",
    "👨‍👩‍👧‍👦", "👩‍❤️‍👨", "🏳️‍🌈", "👍🏽", "🇺🇸", "🇺🇸🇫🇷🇩🇪", "🇺🇸🇫🇷🇩",
    "1️⃣#️⃣", "❤️", "☺️", "✌🏿", "a👍🏽b", "👩\u200D👩",
    "नमस्ते", "क्षत्रिय", "क्\u200Dष", "हिन्दी", "বাংলা", "ᬓ᭄ᬱ", "ක්",
    "မြန်မာ", "ไทย", "日本語のテキスト", "中文abc", "한국어", "العربية",
    "עברית", "Ελληνικά", "Русский", "𝕳𝖊𝖑𝖑𝖔", "𠀀𠀁",
    "a\u0301\u0302\u0303", "ab", "a", "", " \r\n\u0301",
  ],
  "word" => [
    "Hello, world! It's 3.14.", "can't stop", "O’Neill’s book", "foo_bar",
    "a-b", "x@y.com", "The U.S.A. is big.", "3.14", "1,000,000", "1.2.3",
    "42nd", "a1b2c3", "foo.bar", "foo,bar", "foo;bar", "foo:bar", "a'b",
    "'a'", "\"quoted\" text", "don't-stop me", "rock 'n' roll", "l'été",
    "d’accord", "email: a.b@example.com", "http://example.com/path",
    "שלום עולם", "שלום'עולם", "שלום\"עולם\"", "مرحبا بالعالم",
    "مرحبا، بالعالم", "γειά σου", "привет мир",
    "日本語のテキストです", "これはテストです", "カタカナとひらがな",
    "中文English混排", "中文，标点。测试", "ภาษาไทย", "한국어 문장",
    "한국어문장", "각",
    "👨‍👩‍👧‍👦 👍🏽 🇺🇸", "a👍b", "👍🏽🇺🇸", "1️⃣2️⃣", "a\u200Db", "a\u200Cb",
    "👍\u200D👩", "a\u0301b", "e\u0301 e\u0300", "a\u00A0b", "a\u200Bb",
    "a\u00ADb", " \u0301x", "word\u0301s", "_foo_", "foo\nbar", "foo\r\nbar",
    "foo\tbar", "foo  bar", "abc123def", "123abc", "a1", "1a", "Ⅷ", "½",
    "١٢٣", "१२३", "....", "!!", " — ", "a — b", "", "a",
  ],
  "sentence" => [
    "Hello world. How are you? Fine!", "Dr. Smith went home. He slept.",
    "e.g. this is one.", "Wait... What?! Yes.", "He said \"Hi.\" Then left.",
    "Line1\nLine2", "Line1\r\nLine2", "π ≈ 3.14. Yes.", "No punctuation",
    "？！", "日本語の文。次の文！終わり？", "Αυτό είναι. Τι κάνεις; Καλά.",
    "Это предложение. И второе! Третье?", "Hello (world.) Next",
    "He said, 'Hello.' Then left.", "Mr. Smith arrived.", "etc. and so on",
    "Version 3.14 is out. Try it.", "U.S.A. Today", "The end.",
    "One. Two. Three.", "a.b.c.d", "3.14", "Hello!World", "What?No",
    "Hi... Bye", "A. B. C. D.", "\u2029para\u2029next", "tab\there. space here.",
    "「文中。」次", "", "A; B", "a. b", "A. b",
  ],
  "line" => [
    "The quick brown fox jumps over the lazy dog.",
    "a — b", "foo(bar) baz", "Price: $12.50 (USD)", "100%", "50 km/h",
    "1.2.3", "−5°C", "“Hello” ‘world’", "「引用」", "（括弧）", "…",
    "a\u00A0b", "word\u200Bbreak", "hyphen\u00ADation", "a\r\nb\nc\rd",
    "a\tb", "a  b", "ab", "a", "",
    "日本語のテキストです。次", "あいうえお、カタカナ", "中文，标点。测试",
    "한국어 줄바꿈 테스트", "α β γ", "привет мир", "שלום עולם",
    "مرحبا بالعالم", "abc مرحبا def", "नमस्ते दुनिया", "क्षत्रिय", "ภาษาไทย",
    "a\u0301b", "e\u0301\u0302 x", " \u0301a", "foo-bar", "foo‐bar", "foo−bar",
    "0x1F", "$100", "100$", "50% off", "$ 50", "10/20/30", "a\u200Db",
    "a\u200Bb", "x\u200Cy", "😀😀", "👨‍👩‍👧‍👦", "🇺🇸🇫🇷", "👍🏽", "a👍🏽b",
    "L'été à Paris.", "«Bonjour» dit-il.", "¿Qué tal? ¡Bien!", "Ⅰ.Ⅱ.Ⅲ",
    "ab\u000Bcd", "ab\u000Ccd", "ab\u0085cd",
    "この文章は長いですから、改行の機会がいくつかあります。",
    "https://example.com/a/b?c=d", "(a) [b] {c}", "a/b\\c",
    "1\u2060 000", "10\u00A0%", "5\u2009km", "a\u2060b",
  ]
}.freeze

# Locale override cases: the five baked override sections and their
# subtag ladders.
LOCALE_CASES = [
  ["word", "ja", "これはテストです"],
  ["word", "ja", "日本語の文章です"],
  ["word", "ja", "カタカナとひらがな"],
  ["word", "ja", "漢字とひらがな混在"],
  ["word", "ja", "ひらがなひらがな"],
  ["word", "ja", "々と〇と〻"],
  ["word", "ja-JP", "これはテストです"],
  ["word", nil, "これはテストです"],
  ["line", "ja", "あいうえお"],
  ["line", "ja", "日本語のテキスト、カタカナ。"],
  ["line", "ja", "「引用」"],
  ["line", "ja", "小書き文字ゃゅょ"],
  ["line", "ja", "ー"],
  ["line", "ja", "あーい"],
  ["line", "ja-JP", "日本語のテキスト、カタカナ。"],
  ["line", nil, "あいうえお"],
  ["line", "zh", "中文，标点。测试"],
  ["line", "zh", "「引用」"],
  ["line", "zh", "（括弧）"],
  ["line", "zh-Hant", "「引用」"],
  ["line", "zh-Hant-TW", "中文，标点。测试"],
  ["line", "zh-Hant-HK", "「引用」"],
  ["line", "zh-Hans", "中文，标点。测试"],
  ["line", nil, "中文，标点。测试"],
  ["sentence", "el", "Το κείμενο; Ναί."],
  ["sentence", "el", "Τι κάνεις; Καλά."],
  ["sentence", "el", "Αυτό είναι; Ναι."],
  ["sentence", "el", "Ένα δυο. Τρία τέσσερα;"],
  ["sentence", "el-GR", "Τι κάνεις; Καλά."],
  ["sentence", nil, "Το κείμενο; Ναί."],
  ["sentence", "fr", "Το κείμενο; Ναί."],
  ["word", "en-US-POSIX", "3.14"],
  ["word", "en-US-POSIX", "1,000"],
  ["word", "en-US-POSIX", "foo.bar"],
  ["word", "en-US-POSIX", "3.14.15"],
  ["word", "en-US-POSIX", "U.S.A."],
  ["word", "en-US-POSIX", "a.b c.d"],
  ["word", nil, "foo.bar"],
  ["word", "en-US", "foo.bar"],
  ["word", "en", "foo.bar"],
  ["word", "xx", "foo.bar"],
  ["line", "xx", "あいうえお"],
].freeze

cases = []

ROOT_TEXTS.each do |kind, texts|
  texts.each do |text|
    want = Rhoella::Segmentation.boundaries(kind, text)
    cases << { "kind" => kind, "locale" => nil, "text" => text, "want" => want }
  end
end

LOCALE_CASES.each do |kind, locale, text|
  want = Rhoella::Segmentation.boundaries(kind, text, locale: locale)
  cases << { "kind" => kind, "locale" => locale, "text" => text, "want" => want }
end

# The segment convenience: the substrings cut at the boundary list.
[
  ["grapheme", nil, "héllo"],
  ["grapheme", nil, "👨‍👩‍👧‍👦a"],
  ["word", nil, "Hello, world! It's 3.14."],
  ["sentence", nil, "Hello world. How are you? Fine!"],
  ["line", nil, "ab cd"],
  ["line", "ja", "あいうえお"],
  ["line", nil, "ab"],
  ["word", "ja", "これはテストです"]
].each do |kind, locale, text|
  want = Rhoella::Segmentation.segments(kind, text, locale: locale)
  cases << { "kind" => "#{kind}_segments", "locale" => locale, "text" => text,
             "want" => want }
end

payload = {
  "cldr_release" => Rhoella::Cldr.release,
  "unicode_version" => Rhoella::Cldr.unicode_properties["unicode_version"],
  "generator" => "tools/segmentation_oracle.rb",
  "offset_unit" => "code_point",
  "cases" => cases
}
out = ARGV[0] || "segmentation-oracle.json"
File.write(out, JSON.pretty_generate(payload) + "\n")
warn "segmentation oracle: #{cases.length} cases -> #{out}"
