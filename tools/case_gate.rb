# frozen_string_literal: true

# The Unicode case-mapping differential gate (rhoella/rhoella#495,
# rhoella/rhoella#496): the host's ICU (Node's Intl `toLocaleUpperCase` /
# `toLocaleLowerCase`, which implement the Unicode default full case
# mappings for the locale) as the independent oracle over `case_map`.
# The battery is every mapped code point of the sealed casing tables
# (the simple upper/lower/title entries, the SpecialCasing entries and
# the case folding entries), the conditional batteries and the curated
# texts, across the locales en, tr, az, lt and el and the types upper
# and lower (Intl has no title or fold operation, so those types are
# pinned by the oracle alone).
#
# Two documented differences are expected and ruled:
#
# * el-uppercase-tailoring — ICU's Greek (el) uppercasing applies the
#   CLDR tailoring that removes Greek diacritics (tonos, ypogegrammeni
#   ...) and normalises the OHM SIGN to capital omega; `case_map`
#   implements the Unicode default full mappings of SpecialCasing.txt
#   (no CLDR locale casing rules are baked). Every el upper difference
#   is classified under this cause and must involve a Greek code point
#   (or U+2126); any other difference fails the gate.
#
# The gate needs Node; without it, it skips (exit 0) unless
# CASE_GATE_REQUIRE_NODE=1 (exit 1). CASE_GATE_SKIP=1 skips
# unconditionally.
#
#   ruby tools/case_gate.rb

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
require "open3"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"
require_relative "case_oracle"

if ENV["CASE_GATE_SKIP"].to_s == "1"
  warn "GATE[case]: SKIP (CASE_GATE_SKIP=1)"
  exit 0
end

def find_node
  cands = [ENV["CASE_GATE_NODE"], ENV["CASE_GATE_NODE"].to_s.empty? ? "node" : nil].compact
  cands.each do |cand|
    path = if cand.include?("/")
             cand
           else
             ENV["PATH"].to_s.split(File::PATH_SEPARATOR)
                .map { |dir| File.join(dir, cand) }.find { |file| File.executable?(file) }
           end
    return path if path && File.executable?(path)
  end
  nil
end

NODE = find_node
if NODE.nil?
  if ENV["CASE_GATE_REQUIRE_NODE"].to_s == "1"
    warn "GATE[case]: FAIL — no node (set CASE_GATE_NODE)"
    exit 1
  end
  warn "GATE[case]: SKIP — no node available (CASE_GATE_REQUIRE_NODE=1 requires it)"
  exit 0
end

Rhoella::Cldr.data_path = ENV["RHOELLA_CLDR_DATA"] || File.expand_path("../vendor/cldr", __dir__)

LOCALES = %w[en tr az lt el].freeze
OPS = %w[upper lower].freeze

# The battery: the curated texts and the conditional batteries, plus
# every mapped code point of the sealed tables as single-character text.
def battery
  texts = CURATED + CONDITION_BATTERIES.values.flatten
  casing = Rhoella::Cldr.casing
  seen = {}
  one = []
  %w[upper lower title].each { |type| casing.dig("simple", type).each_key { |from| one << from } }
  casing["special"].each { |entry| one << entry["code"] }
  casing.dig("folding", "default").each_key { |from| one << from }
  one.each do |token|
    next if seen[token]

    seen[token] = true
    texts << token.delete_prefix("U+").to_i(16).chr(Encoding::UTF_8)
  end
  texts.uniq
end

TEXTS = battery

NODE_SCRIPT = <<~'JS'
  let data = "";
  process.stdin.setEncoding("utf8");
  process.stdin.on("data", (chunk) => { data += chunk; });
  process.stdin.on("end", () => {
    const cases = JSON.parse(data);
    const out = cases.map(([text, locale, op]) =>
      op === "upper" ? text.toLocaleUpperCase(locale) : text.toLocaleLowerCase(locale));
    process.stdout.write(JSON.stringify(out));
  });
JS

cases = []
TEXTS.each do |text|
  LOCALES.each do |locale|
    OPS.each { |op| cases << [text, locale, op] }
  end
end

stdout, stderr, status = Open3.capture3(NODE, "-e", NODE_SCRIPT, stdin_data: JSON.generate(cases))
unless status.success?
  warn "GATE[case]: FAIL — node failed: #{stderr[0, 300]}"
  exit 1
end
wants = JSON.parse(stdout)

diffs = []
cases.each_with_index do |(text, locale, op), index|
  got = Rhoella.case_map(text, op, locale: locale)
  want = wants[index]
  next if got == want

  diffs << { text: text, locale: locale, op: op, want: want, got: got }
end

# The ruled causes: each diff must match one, or the gate fails.
def ruling_for(diff)
  if diff[:locale] == "el" && diff[:op] == "upper"
    greek = diff[:text].codepoints.any? do |cp|
      cp.between?(0x0370, 0x03FF) || cp.between?(0x1F00, 0x1FFF) || cp == 0x2126
    end
    return "el-uppercase-tailoring" if greek
  end

  nil
end

ruled = Hash.new { |hash, key| hash[key] = [] }
unexplained = []
diffs.each do |diff|
  cause = ruling_for(diff)
  cause ? ruled[cause] << diff : unexplained << diff
end

def inspect_text(text)
  text.codepoints.map { |cp| format("U+%04X", cp) }.join(" ")
end

if unexplained.any?
  unexplained.first(12).each do |diff|
    warn "GATE[case]: unexplained #{diff[:locale]} #{diff[:op]} #{inspect_text(diff[:text])}: " \
         "Intl #{diff[:want].inspect} vs case_map #{diff[:got].inspect}"
  end
end

summary = ruled.map { |cause, list| "#{cause} #{list.length}" }.join(", ")
puts "GATE[case]: #{cases.length} comparisons vs Node Intl; " \
     "#{diffs.length} differences (#{summary.empty? ? 'none' : summary}); " \
     "#{unexplained.length} unexplained"
exit(unexplained.empty? ? 0 : 1)
