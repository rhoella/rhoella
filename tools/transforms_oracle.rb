# frozen_string_literal: true

# The CLDR transforms oracle (rhoella/rhoella#445): the reference's
# transforms / transform_lookup / transliterate surfaces as the
# byte-exact expectations the Rust, TypeScript and Python legs assert
# against (tests/cldr-data/transforms-oracle.json, fixtures in the
# ports). The payload carries:
#
#   cldr_release, unicode_version  the sealed package identity
#   supported                      the sorted ids of every supported
#                                  CLDR transform (the `supported` flag
#                                  of Rhoella.transforms)
#   lookups                        transform_lookup cases: alias and
#                                  BCP 47 tokens, backward aliases, the
#                                  script short names, the predefined
#                                  operations, unknown ids (want null)
#   cases                          transliterate cases: { "id", "text",
#                                  "want" } — the canonical transform
#                                  id (or predefined operation name) as
#                                  transform_lookup resolves it
#   errors                         ids that raise: { "id", "error" } —
#                                  "UnknownTransformError" or
#                                  "UnsupportedTransformError"
#
#   ruby tools/transforms_oracle.rb /tmp/transforms-oracle.json

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

TRANSFORMS = {
  "Cyrillic-Latin" => [
    "Привет мир", "Москва", "Щука, Юла, Яблоко", "Ёжик", "съезд",
    "Привет world 123", "ЧАЙ", "ь ъ ы э ю я", "Бородино, 1812"
  ],
  "Latin-Cyrillic" => [
    "Privet mir", "Moskva", "Shchuka, Yula, Yabloko", "Yozhik", "s'ezd",
    "Privet world 123", "CHAY"
  ],
  "Greek-Latin" => [
    "Ελλάδα", "Βιολογία-Φυσιολογία", "Αθήνα", "Θεός", "Ρόδος", "Άγγελος",
    "α β γ δ ε ζ η θ ι κ λ μ ν ξ ο π ρ σ τ υ φ χ ψ ω",
    "ΑΒΓΔΕΖΗΘΙΚΛΜΝΞΟΠΡΣΤΥΦΧΨΩ", "Ψυχή", "Φιλοσοφία"
  ],
  "Latin-Greek" => [
    "Elláda", "Biología", "Athína", "Theós", "Ródos",
    "abgdezhqiklmnxoprstufcyw"
  ],
  "Greek-Latin/UNGEGN" => ["Ελλάδα", "Αθήνα", "Κρήτη"],
  "Georgian-Latin" => ["საქართველო", "თბილისი", "ქართული ენა"],
  "Hiragana-Latin" => [
    "こんにちは", "ありがとうございます", "とうきょう", "がっこう",
    "きょう", "ちょっと", "しんぶん"
  ],
  "Katakana-Latin" => ["コンニチハ", "トウキョウ", "ガッコウ", "コーヒー"],
  "Latin-Katakana" => ["konnichiwa", "arigatou", "toukyou", "gakkou"],
  "Han-Latin" => ["中国文化", "北京", "上海", "重庆大学", "你好世界", "长城"],
  "Hangul-Latin" => ["안녕하세요", "서울", "한국어", "감사합니다"],
  "Arabic-Latin" => ["مرحبا", "السلام عليكم", "القاهرة", "العربية"],
  "Hebrew-Latin" => ["שלום", "ירושלים", "עברית", "תל אביב"],
  "Devanagari-Latin" => ["नमस्ते", "भारत", "हिन्दी", "दिल्ली"],
  "Russian-Latin/BGN" => ["Москва", "Санкт-Петербург", "Привет мир", "Ёлка"],
  "Ukrainian-Latin/BGN" => ["Київ", "Україна", "Львів", "Привіт"],
  "Serbian-Latin/BGN" => ["Београд", "Србија", "Љубав"],
  "Bulgarian-Latin/BGN" => ["София", "България", "Здравей"],
  "Macedonian-Latin/BGN" => ["Скопје", "Македонија", "Здраво"],
  "Belarusian-Latin/BGN" => ["Мінск", "Беларусь", "Прывітанне"],
  "Kazakh-Latin/BGN" => ["Алматы", "Қазақстан"],
  "Amharic-Latin/BGN" => ["ኢትዮጵያ", "አዲስ አበባ"],
  "Latin-Armenian" => ["Erevan", "Hayastan"],
  "Fullwidth-Halfwidth" => [
    "ＡＢＣａｂｃ１２３", "　日本　", "アイウエオ", "ガギグゲゴ", "「引用」"
  ],
  "Halfwidth-Fullwidth" => [
    "ABCabc123", " 日本 ", "ｱｲｳｴｵ", "ｶﾞｷﾞｸﾞｹﾞｺﾞ", "｢引用｣"
  ],
  "NFC" => ["e\u0301", "a\u0308\u0323b"],
  "NFD" => ["é", "ǆ"],
  "Lower" => ["Hello World", "ÄÖÜ"],
  "Upper" => ["hello world", "straße"],
  "nl-t-d0-title" => ["ijsselmeer en ijsland", "het IJsselmeer"],
  # The UnicodeSet string-element transforms (rhoella/rhoella#470)
  "Armenian-Latin/BGN" => ["ԵՎ", "Եվ", "և", "Հայաստան"],
  "Ethiopic-Latin/ES3842" => ["ኢትዮጵያ", "፨ ፠ ፧"],
  "Han-Spacedhan" => ["中国。"],
  "IPA-XSampa" => ["φ ꞎ"],
  "am-fonipa-t-am" => ["ሁለቱም", "ሁሉም"],
  "cy-fonipa-t-cy" => ["i", "a", "yn"],
  "und-pinyin-t-d0-npinyin" => ["zhōng guó"],
  "und-t-und-latn-d0-ascii" => ["ＴＥＳＴ", "﹨ ﹩"]
}.freeze

LOOKUPS = [
  "Cyrillic-Latin", "Latin-Cyrillic", "und-Latn-t-und-cyrl",
  "und-Cyrl-t-und-latn", "Hiragana-Latin", "Hira-Latin", "Katakana-Latin",
  "Kana-Latin", "Latin-Katakana", "Han-Latin", "Hani-Latn",
  "Greek-Latin/UNGEGN", "und-Latn-t-und-hani", "cyrillic-latin",
  "NFD", "Any-Lower", "Any-Title", "Halfwidth-Fullwidth", "Title",
  "Nope-Unknown"
].freeze

errors = []
unknown_probe = "No-Such-Transform"
begin
  Rhoella.transliterate("x", unknown_probe)
rescue Rhoella::Transforms::UnknownTransformError
  errors << { "id" => unknown_probe, "error" => "UnknownTransformError" }
end
err_ids = []
Rhoella.transforms.each do |rec|
  next if rec["supported"]

  err_ids << rec["id"]
end
# a couple of unsupported ids as transliterate cases (the full list is
# the `supported` array; the legs assert the rest raise)
(["Thai-Latin"] + (err_ids - ["Thai-Latin"]).first(2)).each do |id|
  begin
    Rhoella.transliterate("x", id)
  rescue Rhoella::Transforms::UnsupportedTransformError
    errors << { "id" => id, "error" => "UnsupportedTransformError" }
  end
end

lookups = LOOKUPS.map do |id|
  { "id" => id, "want" => Rhoella.transform_lookup(id) }
end

cases = []
TRANSFORMS.each do |id, texts|
  entry = Rhoella.transform_lookup(id)
  raise "oracle: #{id} is not supported" unless entry && entry["supported"]

  canonical = entry["transform"]
  texts.each do |text|
    cases << { "id" => canonical, "text" => text,
               "want" => Rhoella.transliterate(text, canonical) }
  end
end

payload = {
  "cldr_release" => Rhoella::Cldr.release,
  "unicode_version" => Rhoella::Cldr.unicode_properties["unicode_version"],
  "supported" => Rhoella.transforms.select { |r| r["supported"] }.map { |r| r["id"] }.sort,
  "lookups" => lookups,
  "cases" => cases,
  "errors" => errors
}

File.write(ARGV.fetch(0, "transforms-oracle.json"),
           JSON.pretty_generate(payload) + "\n")
warn "transforms oracle: #{cases.length} cases, #{lookups.length} lookups, " \
     "#{payload['supported'].length} supported, #{errors.length} errors"
