# frozen_string_literal: true

# The Unicode case-mapping oracle (rhoella/rhoella#495, rhoella/rhoella#496):
# the reference's `case_map` surface — the Unicode 18.0.0 full case
# mappings (simple mappings, unconditional and conditional SpecialCasing
# entries, full case folding + Turkic) and the locale-aware conditional
# rules — as the byte-exact expectations the Rust, TypeScript and Python
# legs replay (fixtures/case-oracle.json in the ports; spec replay in
# this repository). Every result comes from the baked casing.json and
# unicode-properties.json tables, never from the host Ruby's Unicode
# version, so the oracle is identical on every Ruby in the matrix.
#
#   ruby tools/case_oracle.rb            # regenerate testsuite/fuzz/case-oracle.json
#   ruby tools/case_oracle.rb --check    # replay the committed oracle (CI)
#   ruby tools/case_oracle.rb [OUT]      # regenerate to OUT
#
# The corpus is three deterministic parts:
#
# 1. Curated text — expansions (ß, ẞ, ligatures, ŉ, ΐ, ᾀ), the titlecase
#    digraphs, the Greek sigma contexts, the Turkic (tr, az) and
#    Lithuanian (lt) contexts, Cherokee and Deseret case pairs, the
#    Kelvin/Angstrom signs and the long s, titlecased words with
#    punctuation, digits and apostrophes — across the locales und, tr,
#    az, lt and el and the four types.
# 2. The systematic sweep of the baked tables — every non-identity
#    simple upper/lower/title entry and every full case-folding entry
#    (root), plus the Turkic folding override — one code point each.
# 3. The conditional SpecialCasing entries in their contexts — the
#    Final_Sigma, After_Soft_Dotted, More_Above, Before_Dot, After_I
#    and Not_Before_Dot input batteries per language.
#
# Every case records the locale ("und" for the root mappings), the type
# (upper, lower, title, fold), the input as a Unicode code point array
# and the reference's result as a code point array.

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
require_relative "stable_json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

DEFAULT_OUT = File.expand_path("../testsuite/fuzz/case-oracle.json", __dir__)
UNICODE_VERSION = "18.0.0"
TYPES = %w[upper lower title fold].freeze
ROOT = "und"

# Part 1 — the curated texts.
CURATED = [
  # ASCII words, title casing, punctuation and digits
  "hello world", "Hello World", "HELLO WORLD", "hELLO wORLD",
  "hello, WORLD! 123", "don't STOP", "3rd of MAY", "foo_bar baz",
  "the quick brown fox jumps over the lazy dog",
  "ÀÉÎ ÕÜ", "Le Café Crème",
  # expansions and the sharp s
  "ß", "ẞ", "straße", "Straße", "STRASSE", "ßeta", "ẞETA", "aß",
  "ﬁle", "ﬃ", "ﬁ", "ﬀ", "ﬂ", "ﬄ", "ﬅ", "ﬆ", "ﬓ", "ŉ", "ǰ", "ΐ", "ΰ",
  # titlecase digraphs and the ǅ family
  "ǆungla", "ǅungla", "ǄUNGLA", "ǅ", "ǆ", "Ǆ", "ǲ", "Ǳ", "ǳ",
  "ǅungla ǆungla", "ǄUNGLA ǅUNGLA",
  # Greek sigma contexts and ypogegrammeni
  "ΟΔΟΣ", "ΟΔΟΣ.", "Σ", "ΑΣ", "ΑΣΑ", "ΑΣ ΑΣ", "ΑΣ\u0301Α", "ΑΣ\u0301",
  "ΑΣ'", "ΑΣ'Α", "Σ\u0301", "σ", "ς", "ΣΣ", "ΑΣ. ΒΣ", "ΑΣ\u0301",
  "ᾳ", "ῼ", "ᾈ", "ᾀ", "ᾼ", "ῌ",
  # Turkish and Azeri
  "İ", "i", "I", "ı", "İstanbul", "istanbul", "Istanbul", "ıstanbul",
  "İSTANBUL", "DİYARBAKIR", "diyarbakır", "I\u0307", "I\u0307\u0300",
  "i\u0307", "i\u0307\u0300", "I\u0301", "i\u0301",
  # Lithuanian
  "I\u0300", "I\u0301", "J\u0301", "Į\u0301", "Ì", "Í", "Ĩ",
  "I\u0323\u0300", "i\u0301\u0307", "i\u0307", "i\u0301", "Ja", "Ia",
  # Cherokee, Deseret, Osage and other case pairs
  "\u13A0\u13A1\u13A2", "\uAB70\uAB71\uAB72", "\u13F0\u13F1",
  "\u{10400}\u{10401}", "\u{10428}\u{10429}", "\u{104B0}\u{104B1}",
  "\u{104D8}\u{104D9}", "\u212A", "\u212B", "\u2126", "\u017F", "\u1E9B",
  "ẚ", "A\u030A", "\u212B\u0301", "İ\u0307", "K\u212A",
  # word boundaries in title casing
  "", " ", "a", "A", "a-b", "A-B", "o'neill", "O'NEILL", "mc'donald",
  "rock 'n' roll", "x'y", "3rd", "42nd STREET", "no. 1", "#1 thing"
].freeze

# Part 3 — the conditional SpecialCasing batteries (per condition and,
# where the entries are language-tagged, per language).
CONDITION_BATTERIES = {
  "Final_Sigma" => ["Σ", "ΑΣ", "ΑΣΑ", "ΑΣ.", "ΑΣ\u0301Α", "ΑΣ\u0301", "ΑΣ'", "ΣΣ", "ΑΣ Σ", "ΣΑ"],
  "After_Soft_Dotted" => ["i\u0307", "j\u0307", "I\u0307", "i\u0301\u0307", "ii\u0307", "i", "į\u0307"],
  "More_Above" => ["I\u0300", "I\u0301", "J\u0301", "Į\u0301", "Ia", "I\u0323\u0300", "I\u0301a"],
  "After_I" => ["I\u0307", "I\u0307\u0300", "I\u0301\u0307", "i\u0307", "I\u0307\u0323", "I\u0307a"],
  "Not_Before_Dot" => ["I", "I\u0307", "Ia", "I\u0307\u0300", "I\u0301", "İ", "ı"]
}.freeze

def build_oracle
  cases = []
  seen = {}
  add = lambda do |str, type, locale|
    input = str.codepoints
    key = [locale, type, input]
    return if seen[key]

    seen[key] = true
    output = Rhoella.case_map(str, type, locale: locale == ROOT ? nil : locale).codepoints
    cases << { "locale" => locale, "type" => type, "input" => input, "output" => output }
  end

  # Part 1 — the curated texts across the locales and types.
  CURATED.each do |str|
    %w[und tr az lt el].each do |locale|
      TYPES.each { |type| add.call(str, type, locale) }
    end
  end

  # Part 2 — the systematic sweep of the baked tables.
  casing = Rhoella::Cldr.casing
  to_cp = ->(token) { token.delete_prefix("U+").to_i(16) }
  one = ->(cp) { cp.chr(Encoding::UTF_8) }
  %w[upper lower title].each do |type|
    casing.dig("simple", type).each do |from, to|
      next if from == to

      add.call(one.call(to_cp.call(from)), type, ROOT)
    end
  end
  casing.dig("folding", "default").each_key do |from|
    add.call(one.call(to_cp.call(from)), "fold", ROOT)
  end
  casing.dig("folding", "turkic").each_key do |from|
    %w[tr az].each { |locale| add.call(one.call(to_cp.call(from)), "fold", locale) }
  end

  # Part 3 — the conditional SpecialCasing entries in their contexts.
  casing["special"].each do |entry|
    condition = entry["condition"]
    language = entry["language"]
    if condition
      locales = language ? [language] : %w[und tr az lt]
      CONDITION_BATTERIES.fetch(condition, []).each do |str|
        locales.each do |locale|
          %w[upper lower title].each { |type| add.call(str, type, locale) }
        end
      end
    elsif language
      str = one.call(to_cp.call(entry["code"]))
      %w[upper lower title].each { |type| add.call(str, type, language) }
    else
      str = one.call(to_cp.call(entry["code"]))
      %w[upper lower title].each { |type| add.call(str, type, ROOT) }
    end
  end

  {
    "generator" => "tools/case_oracle.rb",
    "unicode_version" => UNICODE_VERSION,
    "cldr_release" => Rhoella::Cldr.release,
    "note" => "input is a Unicode code point array; output is Rhoella.case_map(input, type, locale) " \
              "as a code point array over the sealed Unicode 18.0.0 tables (locale und = the root mappings)",
    "cases" => cases
  }
end

def check(file)
  problems = []
  data = JSON.parse(File.read(file))
  cases = data["cases"]
  problems << "no cases in #{file}" unless cases.is_a?(Array) && !cases.empty?
  unless data["unicode_version"] == UNICODE_VERSION
    problems << "unicode_version #{data['unicode_version'].inspect} != #{UNICODE_VERSION}"
  end

  cases.each_with_index do |row, index|
    input = row["input"]
    next problems << "case #{index}: input is not a code point array" unless input.is_a?(Array)

    got = Rhoella.case_map(input.pack("U*"), row["type"],
                           locale: row["locale"] == ROOT ? nil : row["locale"]).codepoints
    next if got == row["output"]

    problems << "case #{index} (#{row['locale']} #{row['type']} #{input.inspect}): " \
                "got #{got.inspect} != committed #{row['output'].inspect}"
    break if problems.length >= 10
  end

  regenerated = build_oracle
  if "#{StableJson.pretty(regenerated)}\n" != File.read(file)
    problems << "committed oracle differs from a fresh regeneration " \
                "(#{regenerated['cases'].length} cases)"
  end

  problems.first(12).each { |problem| warn "case oracle: #{problem}" }
  if problems.empty?
    puts "case oracle: #{cases.length} cases replay against the reference and regenerate byte-identically (#{file})"
    0
  else
    1
  end
end

if __FILE__ == $PROGRAM_NAME
  Rhoella::Cldr.data_path = ENV["RHOELLA_CLDR_DATA"] || File.expand_path("../vendor/cldr", __dir__)

  if ARGV.include?("--check")
    file = ARGV.find { |arg| !arg.start_with?("--") } || DEFAULT_OUT
    exit check(file)
  else
    out = ARGV.find { |arg| !arg.start_with?("--") } || DEFAULT_OUT
    oracle = build_oracle
    File.write(out, "#{StableJson.pretty(oracle)}\n")
    warn "case oracle: #{oracle['cases'].length} cases -> #{out}"
  end
end
