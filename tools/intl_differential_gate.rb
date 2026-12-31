# frozen_string_literal: true

# The Node-`Intl` differential gate (rhoella/rhoella-rs#126): ICU's
# `Intl.PluralRules`, `Intl.NumberFormat`, `Intl.DateTimeFormat` (and the
# `Intl.DisplayNames` vocabularies beside them), as the full-ICU Node
# build implements them, are the ORACLE; rhoella's sealed CLDR config —
# plural rules, number symbols/patterns, date patterns/skeletons,
# calendar symbols, day periods, date-field names — is the SUBJECT.
#
#   ruby tools/intl_differential_gate.rb                 # all three gates
#   ruby tools/intl_differential_gate.rb plural          # one gate
#   INTL_GATE_LOCALES=en,fr,ja ruby tools/intl_differential_gate.rb
#   INTL_GATE_SKIP=1 ruby tools/intl_differential_gate.rb    # skip (exit 0)
#   INTL_GATE_STRICT=1 ...          # documented engine findings fail too
#
# The gate requires a Node ≥ 18 with full ICU; where none is found it
# prints SKIP and exits 0 (INTL_GATE_REQUIRE_NODE=1 turns that into an
# error). Each diff is classified by the ruling data in
# tools/intl_differential_rulings.json (the documented known-difference
# table; docs/intl-differential.md is its prose). A diff matched by NO
# ruling is UNDOCUMENTED and the gate exits 1. Rulings have three kinds:
#   drift     the pinned CLDR bake (49.1.0) differs from the CLDR release
#             the oracle's ICU bundles (Node 24's ICU 78 bundles CLDR 48.0)
#   boundary  the rhoella boundary: our package carries config, not a
#             full formatter (e.g. dayPeriods are wide-only; stand-alone
#             month/day names are not baked; a nil zone name)
#   finding   a documented divergence of the Ruby reference engine from
#             TR35/ICU — real, observed, and recorded (INTL_GATE_STRICT=1
#             fails on these). None is open: the three PluralRules
#             findings (signed n, continuous ranges, pt-PT collapse)
#             were fixed in rhoella/rhoella#462.
#
# The gate is the config-only differential: rhoella renders no numbers
# (the number boundary, rhoella#36) and no dates. To compare CONFIG
# with ICU's output the gate renders each surface through a small
# pattern interpreter from the package's own tables (number symbols +
# patterns; calendar symbols + LDML date patterns) and compares the
# resulting string with Intl's. The interpreters live in this file and
# are the gate's only assumptions — documented in
# docs/intl-differential.md.
#
# --dump-diffs prints every diff record as JSON (the ledger generator
# and the docs use it).

ENV["RHOELLA_ENGINE"] = "ruby"

require "date"
require "json"
require "open3"

ROOT = File.expand_path("..", __dir__)
$LOAD_PATH.unshift(File.join(ROOT, "reference/ruby"))
require "rhoella"

DATA_DIR = ENV["RHOELLA_CLDR_DATA"] || File.join(ROOT, "vendor/cldr")
ORACLE = File.expand_path("intl_oracle_icu.mjs", __dir__)
RULINGS_PATH = File.expand_path("intl_differential_rulings.json", __dir__)
MIN_NODE_MAJOR = 18

# ---------------------------------------------------------------------
# Corpora (the Ruby driver owns them)
# ---------------------------------------------------------------------

# Plural: canonical decimal strings (no trailing zeros — ECMA-402
# PluralRules.select takes a Number, whose decimal representation has no
# trailing zeros). 0..200, large magnitudes, decimals to v=3, negatives.
PLURAL_NUMBERS = (
  (0..200).map(&:to_s) +
  %w[1000 1001 1011 1012 1013 1014 1021 1100 2000 2001 5000 10000 10001 11000
     100000 100001 1000000 1000001 2000000 5000000 10000000 100000000 123456789
     999999 1000000000 123456 1234567 12345678 1234567890 1000000000000 999999999999] +
  %w[0.1 0.2 0.3 0.4 0.5 0.6 0.7 0.8 0.9 1.1 1.2 1.3 1.4 1.5 1.6 1.7 1.8 1.9 2.1 2.2
     2.5 3.5 4.5 10.1 10.5 11.1 11.5 12.5 20.1 20.5 21.1 100.5 101.5 1001.5 0.01 0.02
     0.05 0.11 0.25 0.75 1.01 1.02 1.05 1.11 1.25 1.75 2.01 2.25 2.75 5.5 10.01 10.25
     100.01 100.25 0.001 0.125 1.001 1.125 2.001 10.001 1000.001 1234.567] +
  %w[-1 -2 -5 -11 -21 -100 -0.5 -1.5 -2.25 -10]
).uniq.freeze

# Number: decimal/grouping/fraction samples, percent samples (binary-exact
# or short-decimal so the rendered result is rounding-stable), currency
# samples and codes. The formatting codes are the ones every baked locale
# carries (the currencies artifact is sparse: a code a locale lacks is a
# loud CldrError); the fraction-digit codes use Intl's resolvedOptions
# (no package lookup) and include 0- and 3-digit currencies.
NUMBER_DECIMALS = %w[1234567.891 0 0.5 1].freeze
NUMBER_GROUPING = %w[1234567890 1234 12345].freeze
NUMBER_PERCENTS = %w[0.25 1234.25 123456.5 0.0123].freeze
NUMBER_CURRENCIES = %w[1234.4 12345678.4].freeze
CURRENCY_CODES = %w[USD EUR JPY GBP CHF CNY INR RUB BRL KRW TRY XXX CAD AUD].freeze
CURRENCY_FRACTION_CODES = %w[USD EUR JPY GBP CHF CNY INR RUB BRL KRW TRY XXX CAD AUD KWD BHD TND CLF].freeze
MINUS_VALUE = "5"
PLUS_VALUE = "5"

# Date: the two fixed instants of tools/intl_oracle_icu.mjs (UTC, gregorian).
INSTANT_1 = Time.utc(2026, 6, 14, 15, 45, 30).freeze
INSTANT_2 = Time.utc(2026, 1, 5, 9, 5, 7).freeze
WEEKDAYS = %w[sun mon tue wed thu fri sat].freeze

# The 12 skeletons of tools/date_formats_oracle.rb that ECMA-402 can
# express (yQ is NOT here: ECMA-402 has no quarter option, so Intl
# ignores it — documented as not covered).
DATE_SKELETONS = {
  "yMd" => { "year" => "numeric", "month" => "numeric", "day" => "numeric" },
  "yMMMd" => { "year" => "numeric", "month" => "short", "day" => "numeric" },
  "yMMMMd" => { "year" => "numeric", "month" => "long", "day" => "numeric" },
  "yMMMEd" => { "year" => "numeric", "month" => "short", "day" => "numeric", "weekday" => "short" },
  "Eh" => { "weekday" => "short", "hour" => "numeric", "hourCycle" => "h12" },
  "EH" => { "weekday" => "short", "hour" => "numeric", "hourCycle" => "h23" },
  "hms" => { "hour" => "numeric", "minute" => "numeric", "second" => "numeric", "hourCycle" => "h12" },
  "Hms" => { "hour" => "numeric", "minute" => "numeric", "second" => "numeric", "hourCycle" => "h23" },
  "GyMMM" => { "era" => "short", "year" => "numeric", "month" => "short" },
  "yM" => { "year" => "numeric", "month" => "numeric" },
  "d" => { "day" => "numeric" },
  "E" => { "weekday" => "short" }
}.freeze
DATE_TIMES = %w[00:00 00:01 03:00 06:00 08:00 11:59 12:00 12:01 13:00 15:30 18:00 20:00
                21:00 23:59].freeze
DATE_FIELDS = { "year" => "year", "quarter" => "quarter", "month" => "month", "week" => "weekOfYear",
                "day" => "day", "weekday" => "weekday", "hour" => "hour", "minute" => "minute",
                "second" => "second" }.freeze

# ---------------------------------------------------------------------
# Whitespace: CLDR 49 uses U+202F (NARROW NO-BREAK SPACE) and U+00A0
# around day periods and year markers where older CLDR releases used
# ASCII spaces (docs/dates.md: "Exact byte fidelity for Unicode
# whitespace"). The structural cause predicates compare with the space
# variants normalised to ASCII; the primary comparison is byte-exact.
# ---------------------------------------------------------------------
def ws(text)
  text.to_s.tr("\u00A0\u202F\u2009", "   ")
end

# ---------------------------------------------------------------------
# The plain-text renderers (config → string). Number: a CLDR number
# pattern from the package's symbols/pattern records. Date: an LDML date
# pattern from calendar_symbols. Both are the minimum needed for the
# samples the gate renders.
# ---------------------------------------------------------------------
module NumberStyle
  module_function

  def pattern_parts(pattern)
    positive = pattern.split(";").first
    first = positive.index(/[#0]/)
    last = positive.rindex(/[#0]/)
    [positive[0...first], positive[first..last], positive[(last + 1)..]]
  end

  def grouping_sizes(int_pat)
    runs = int_pat.split(",").map { |r| r.count("#0") }
    secondary = runs.length > 1 && runs[-2] > 1 ? runs[-2] : nil
    [runs.last, secondary]
  end

  def substitute(text, symbols, number, currency_symbol)
    out = +""
    text.each_char do |ch|
      case ch
      when "\u00A4" then out << (currency_symbol || "\u00A4")
      when "%" then out << symbols["percentSign"]
      else out << ch
      end
    end
    out
  end

  def currency_match?(ch, expr)
    return false unless ch

    case expr
    when "[[:^S:]&[:^Z:]]" then !ch.match?(/\A[\p{S}\p{Z}]\z/)
    else raise "intl gate: unsupported currency_match #{expr.inspect}"
    end
  end

  def digit?(ch)
    !ch.nil? && ch.match?(/\A\p{Nd}\z/)
  end

  # Render `value_str` (a canonical positive decimal string) through
  # `pattern` with the locale's symbols record. `percent:` scales by 100;
  # `currency_symbol:`/`currency_digits:` fill the ¤ placeholder and
  # override the fraction digits; `spacing:` is the locale's
  # currency_spacing record; `digit_set:` localises 0-9.
  def render(pattern, value_str, symbols, mgd:, digit_set: "0123456789", percent: false,
             currency_symbol: nil, currency_digits: nil, spacing: nil)
    prefix, body, suffix = pattern_parts(pattern)
    int_pat, frac_pat = body.split(".", 2)
    frac_pat ||= ""
    primary, secondary = grouping_sizes(int_pat)
    min_int = [int_pat.count("0"), 1].max
    frac_min = frac_pat.count("0")
    frac_max = frac_pat.count("0") + frac_pat.count("#")
    frac_min = frac_max = currency_digits if currency_digits

    int_part, frac_part = value_str.split(".", 2)
    frac_part ||= ""
    digits = (int_part + frac_part).to_i
    scale = 10**frac_part.length
    digits *= 100 if percent
    target = 10**frac_max
    q, r = (digits * target).divmod(scale)
    q += 1 if r * 2 >= scale # half-expand (ECMA-402's default roundingMode)
    int_str = (q / target).to_s
    frac_digits = (q % target).to_s.rjust(frac_max, "0")
    frac_digits = frac_digits[0...-1] while frac_digits.length > frac_min && frac_digits.end_with?("0")
    int_str = int_str.rjust(min_int, "0")
    if primary.positive? && int_str.length >= primary + mgd
      groups = []
      rest = int_str
      size = primary
      while rest.length > size
        groups.unshift(rest[-size..])
        rest = rest[0...(rest.length - size)]
        size = secondary || primary
      end
      groups.unshift(rest)
      int_str = groups.join(symbols["group"])
    end
    if digit_set != "0123456789"
      int_str = int_str.tr("0123456789", digit_set)
      frac_digits = frac_digits.tr("0123456789", digit_set)
    end
    number = int_str
    number += symbols["decimal"] + frac_digits unless frac_digits.empty?

    pre = substitute(prefix, symbols, number, currency_symbol)
    suf = substitute(suffix, symbols, number, currency_symbol)
    if currency_symbol && spacing
      if pre.end_with?(currency_symbol) &&
         currency_match?(currency_symbol[-1], spacing.dig("before_currency", "currency_match")) &&
         digit?(number[0])
        pre = pre[0...-currency_symbol.length] + currency_symbol +
              spacing.dig("before_currency", "insert_between")
      end
      if suf.start_with?(currency_symbol) &&
         currency_match?(currency_symbol[0], spacing.dig("after_currency", "currency_match")) &&
         digit?(number[-1])
        suf = spacing.dig("after_currency", "insert_between") + suf
      end
    end
    pre + number + suf
  end

  # minimum/maximum fraction digits a CLDR pattern declares.
  def fraction_digits(pattern)
    _prefix, body, _suffix = pattern_parts(pattern)
    frac = body.split(".", 2)[1] || ""
    [frac.count("0"), frac.count("0") + frac.count("#")]
  end
end

module DateStyle
  module_function

  def render(pattern, ctx, digit_set: "0123456789")
    out = +""
    i = 0
    literal = false
    while i < pattern.length
      ch = pattern[i]
      if ch == "'"
        if pattern[i + 1] == "'"
          out << "'"
          i += 2
        else
          literal = !literal
          i += 1
        end
        next
      end
      if !literal && ch.match?(/[A-Za-z]/)
        j = i
        j += 1 while j < pattern.length && pattern[j] == ch
        out << token(ch, j - i, ctx, digit_set)
        i = j
        next
      end
      out << ch
      i += 1
    end
    out
  end

  def num(value, width, digit_set)
    s = value.to_s
    s = s.rjust(width, "0") if width > 1
    digit_set == "0123456789" ? s : s.tr("0123456789", digit_set)
  end

  def token(ch, n, ctx, digit_set)
    g = ctx[:symbols]
    case ch
    when "y" then n == 2 ? num(ctx[:year] % 100, 2, digit_set) : num(ctx[:year], 1, digit_set)
    when "M", "L"
      case n
      when 1, 2 then num(ctx[:month], n, digit_set)
      when 3 then g.dig("months", "format", "abbreviated", ctx[:month].to_s) || ""
      else g.dig("months", "format", "wide", ctx[:month].to_s) || ""
      end
    when "d" then num(ctx[:day], n, digit_set)
    when "E", "c"
      # E/EEE/ccc..ccccc abbreviated, EEEE/cccc wide; the package carries
      # no short day names (cccccc falls back to the abbreviated row)
      if n == 4
        g.dig("days", "format", "wide", ctx[:weekday]) || ""
      else
        g.dig("days", "format", "abbreviated", ctx[:weekday]) || ""
      end
    when "G"
      case n
      when 4 then g.dig("eras", "wide", "1") || ""
      when 5 then g.dig("eras", "narrow", "1") || ""
      else g.dig("eras", "abbreviated", "1") || ""
      end
    when "Q", "q"
      q = ((ctx[:month] - 1) / 3) + 1
      case n
      when 1, 2 then num(q, n, digit_set)
      when 3 then g.dig("quarters", "abbreviated", q.to_s) || ""
      else g.dig("quarters", "wide", q.to_s) || ""
      end
    when "a"
      g.dig("dayPeriods", "format", "wide", ctx[:hour] < 12 ? "am" : "pm") || ""
    when "B"
      ctx[:flexible].call(ctx[:hour], ctx[:minute])
    when "H" then num(ctx[:hour], n, digit_set)
    when "h"
      h = ctx[:hour] % 12
      h = 12 if h.zero?
      num(h, n, digit_set)
    when "K" then num(ctx[:hour] % 12, n, digit_set)
    when "m" then num(ctx[:minute], n, digit_set)
    when "s" then num(ctx[:second], n, digit_set)
    when "z", "v" then n >= 4 ? ctx[:tz_long] : ctx[:tz_short]
    else raise "intl gate: unsupported date token #{ch * n}"
    end
  end

  # the pattern's unquoted tokens as [char, length]
  def tokens(pattern)
    out = []
    i = 0
    literal = false
    while i < pattern.length
      ch = pattern[i]
      if ch == "'"
        if pattern[i + 1] == "'"
          i += 2
        else
          literal = !literal
          i += 1
        end
        next
      end
      if !literal && ch.match?(/[A-Za-z]/)
        j = i
        j += 1 while j < pattern.length && pattern[j] == ch
        out << [ch, j - i]
        i = j
      else
        i += 1
      end
    end
    out
  end

  # the pattern's literal glue (everything outside {0}/{1})
  def glue(pattern)
    pattern.gsub("{0}", "").gsub("{1}", "")
  end
end

# ---------------------------------------------------------------------
# The plural-rule evaluator variants the cause predicates need (the
# reference engine's semantics with one rule changed each): integer-only
# ranges ("2..4" is the integer set {2,3,4}, as ICU reads it) and the
# absolute operand n (TR35: n is the absolute value).
# ---------------------------------------------------------------------
module PluralProbe
  module_function

  def operands(number, signed_n: true)
    m = /\A(-?)(\d+)(?:\.(\d+))?\z/.match(number.to_s.strip)
    return unless m

    int = m[2]
    frac = m[3] || ""
    trimmed = frac.sub(/0+\z/, "")
    n_value = Rational(int + (frac.empty? ? "" : ".#{frac}"))
    n_value = -n_value if signed_n && m[1] == "-"
    { "n" => n_value, "i" => int.sub(/\A0+(?=\d)/, "").to_i,
      "v" => frac.length, "w" => trimmed.length, "f" => frac.empty? ? 0 : Integer(frac),
      "t" => trimmed.empty? ? 0 : Integer(trimmed), "e" => 0 }
  end

  def range_list(text, integer)
    text.split(",").map do |part|
      if (r = /\A\s*(-?\d+(?:\.\d+)?)\s*\.\.\s*(-?\d+(?:\.\d+)?)\s*\z/.match(part))
        [Rational(r[1]), Rational(r[2]), true]
      else
        [Rational(part.strip), nil, false]
      end
    end
  end

  def relation_match?(relation, ops, integer_ranges)
    m = /\A\s*([niwvftec])\s*(?:%\s*(\d+))?\s*(!?=)\s*(.+?)\s*\z/.match(relation)
    return false unless m

    value = ops[m[1]] || ops["e"]
    value %= Integer(m[2]) if m[2]
    hit = range_list(m[4], integer_ranges).any? do |lo, hi, ranged|
      if ranged
        if integer_ranges
          value.denominator == 1 && lo <= value && value <= hi
        else
          lo <= value && value <= hi
        end
      else
        value == lo
      end
    end
    m[3] == "=" ? hit : !hit
  end

  def rule_match?(rule, ops, integer_ranges)
    return false if ops.nil? || rule.nil? || rule.strip.empty?

    rule.split("@").first.split(/\bor\b/).any? do |disjunction|
      disjunction.split(/\band\b/).all? { |rel| relation_match?(rel, ops, integer_ranges) }
    end
  end

  def category(rules, number, integer_ranges:, signed_n: true)
    return "other" unless rules

    ops = operands(number, signed_n: signed_n)
    return "other" unless ops

    rules.each { |cat, rule| return cat if rule_match?(rule, ops, integer_ranges) }
    "other"
  end
end

# ---------------------------------------------------------------------
# The gate
# ---------------------------------------------------------------------

class Gate
  attr_reader :gate, :locales, :diffs, :cases, :skips

  def initialize(gate, locales, rulings)
    @gate = gate
    @locales = locales
    @rulings = rulings
    @diffs = []
    @cases = 0
    @skips = 0
  end

  def add_diff(aspect:, locale:, key:, sub: "", ours: nil, theirs: nil, pattern: nil, causes: [],
               extra: nil)
    @diffs << { gate: @gate, aspect: aspect, locale: locale, key: key.to_s, sub: sub.to_s,
                ours: ours, theirs: theirs, pattern: pattern, causes: causes, extra: extra }
  end

  # ---- node oracle -----------------------------------------------------
  def self.node_info(node_bin)
    out, _err, st = Open3.capture3(node_bin, "-e",
                                   "const v=process.versions; console.log(JSON.stringify({node:process.version,icu:v.icu||null,cldr:v.cldr||null,full:Intl.PluralRules.supportedLocalesOf(['ja','ar']).length===2&&Intl.NumberFormat('ja').format(1234.5)==='1,234.5'}))")
    return nil unless st.success?

    JSON.parse(out.strip)
  rescue StandardError, Errno::ENOENT
    nil
  end

  def oracle(job)
    out, err, st = Open3.capture3(node_bin, ORACLE, stdin_data: JSON.generate(job))
    raise "intl oracle failed: #{err}" unless st.success?

    JSON.parse(out)
  end

  def node_bin
    ENV["INTL_GATE_NODE"] || "node"
  end

  # ---- plural ---------------------------------------------------------
  def run_plural
    res = oracle("gate" => "plural", "locales" => locales, "numbers" => PLURAL_NUMBERS)["result"]
    locales.each do |locale|
      %w[cardinal ordinal].each do |type|
        r = res.dig(locale, type)
        if r.nil? || r["error"]
          add_diff(aspect: "error", locale: locale, key: type, theirs: r && r["error"])
          next
        end
        our_rules = Rhoella::Cldr.plural_rules(locale, type: type.to_sym) || {}
        our_cats = (our_rules.keys + ["other"]).uniq.sort
        @cases += 1
        if our_cats != r["categories"]
          add_diff(aspect: "categories", locale: locale, key: "", sub: type, ours: our_cats,
                   theirs: r["categories"])
        end
        PLURAL_NUMBERS.each do |n|
          @cases += 1
          ours = Rhoella.plural_category(n, locale, type.to_sym)
          theirs = r["select"][n]
          next if ours == theirs

          add_diff(aspect: "select", locale: locale, key: n, sub: type, ours: ours, theirs: theirs,
                   causes: plural_causes(n, locale, type, theirs))
        end
      end
    end
  end

  # The #455 engine-divergence diagnostics (the findings fixed in
  # rhoella/rhoella#462): each rule the probe evaluator flips — the
  # reference engine on the absolute value; the package's full-locale
  # table; integer-only ranges. Kept as diff-cause labels for the
  # remaining (drift) rows.
  def plural_causes(number, locale, type, theirs)
    type_sym = type.to_sym
    causes = []
    if number.start_with?("-") &&
       Rhoella.plural_category(number.delete_prefix("-"), locale, type_sym) == theirs
      causes << "plural_abs_agrees"
    end
    locale_rules = Rhoella::Cldr.plural_rules(locale, type: type_sym)
    if PluralProbe.category(locale_rules, number, integer_ranges: false, signed_n: true) == theirs
      causes << "plural_locale_table_agrees"
    end
    language_rules = Rhoella::Cldr.plural_rules(language_of(locale), type: type_sym)
    if PluralProbe.category(language_rules, number, integer_ranges: true, signed_n: true) == theirs
      causes << "plural_integer_ranges_agree"
    end
    causes
  end

  def language_of(locale)
    locale.to_s.split(/[-_]/).first
  end

  # ---- number ---------------------------------------------------------
  def run_number
    job = {
      "gate" => "number", "locales" => locales, "codes" => CURRENCY_CODES,
      "fractionCodes" => CURRENCY_FRACTION_CODES,
      "decimals" => NUMBER_DECIMALS + NUMBER_GROUPING, "percents" => NUMBER_PERCENTS,
      "currencies" => NUMBER_CURRENCIES, "minusValue" => MINUS_VALUE, "plusValue" => PLUS_VALUE
    }
    res = oracle(job)["result"]
    locales.each do |locale|
      r = res[locale]
      if r.nil? || r["error"]
        add_diff(aspect: "error", locale: locale, key: "", theirs: r && r["error"])
        next
      end
      nf = Rhoella::Cldr.number_format(locale)
      if nf.nil?
        add_diff(aspect: "error", locale: locale, key: "", ours: nil, theirs: "number_format nil")
        next
      end
      ns = nf["default_numbering_system"]
      cfg = Rhoella::Cldr.number_symbols_for(locale, ns)
      if cfg.nil?
        add_diff(aspect: "error", locale: locale, key: "", ours: nil, theirs: "number_symbols_for(#{ns}) nil")
        next
      end
      syms = cfg["symbols"]
      mgd = nf["minimum_grouping_digits"]
      spacing = Rhoella::Cldr.currency_spacing(locale)
      rec = Rhoella::Cldr.numbering_system(ns)
      digits = rec && rec["type"] == "numeric" ? rec["digits"] : "0123456789"
      dec_pat = cfg["decimal_pattern"]
      pct_pat = cfg["percent_pattern"]
      cur_pat = cfg["currency_pattern"]
      @cases += 1
      if ns != r["numberingSystem"]
        add_diff(aspect: "numbering_system", locale: locale, key: "", ours: ns, theirs: r["numberingSystem"])
      end

      NUMBER_DECIMALS.each do |v|
        @cases += 1
        ours = NumberStyle.render(dec_pat, v, syms, mgd: mgd, digit_set: digits)
        add_diff(aspect: "decimal", locale: locale, key: v, ours: ours, theirs: r["decimal"][v],
                 pattern: dec_pat) if ours != r["decimal"][v]
      end
      NUMBER_GROUPING.each do |v|
        @cases += 1
        ours = NumberStyle.render(dec_pat, v, syms, mgd: mgd, digit_set: digits)
        add_diff(aspect: "grouping", locale: locale, key: v, ours: ours, theirs: r["decimal"][v],
                 pattern: dec_pat) if ours != r["decimal"][v]
      end

      five = NumberStyle.render(dec_pat, MINUS_VALUE, syms, mgd: mgd, digit_set: digits)
      @cases += 2
      ours_neg = syms["minusSign"] + five
      add_diff(aspect: "minus_sign", locale: locale, key: MINUS_VALUE, ours: ours_neg, theirs: r["negative"],
               pattern: dec_pat) if ours_neg != r["negative"]
      ours_pos = syms["plusSign"] + NumberStyle.render(dec_pat, PLUS_VALUE, syms, mgd: mgd, digit_set: digits)
      add_diff(aspect: "plus_sign", locale: locale, key: PLUS_VALUE, ours: ours_pos, theirs: r["positive"],
               pattern: dec_pat) if ours_pos != r["positive"]

      @cases += 2
      dmin, dmax = NumberStyle.fraction_digits(dec_pat)
      if [dmin, dmax] != [r["minFractionDigits"], r["maxFractionDigits"]]
        add_diff(aspect: "fraction_digits", locale: locale, key: "decimal",
                 ours: "#{dmin}..#{dmax}", theirs: "#{r['minFractionDigits']}..#{r['maxFractionDigits']}",
                 pattern: dec_pat)
      end
      pmin, pmax = NumberStyle.fraction_digits(pct_pat)
      if [pmin, pmax] != [r["percentMinFractionDigits"], r["percentMaxFractionDigits"]]
        add_diff(aspect: "fraction_digits", locale: locale, key: "percent",
                 ours: "#{pmin}..#{pmax}",
                 theirs: "#{r['percentMinFractionDigits']}..#{r['percentMaxFractionDigits']}",
                 pattern: pct_pat)
      end

      NUMBER_PERCENTS.each do |v|
        @cases += 1
        ours = NumberStyle.render(pct_pat, v, syms, mgd: mgd, digit_set: digits, percent: true)
        add_diff(aspect: "percent", locale: locale, key: v, ours: ours, theirs: r["percent"][v],
                 pattern: pct_pat) if ours != r["percent"][v]
      end

      CURRENCY_CODES.each do |code|
        csym = Rhoella.currency_symbol(code, locale)
        cdig = Rhoella.currency_fraction(code)["digits"]
        @cases += 1
        if csym != r["currencySymbol"][code]
          add_diff(aspect: "currency_symbol", locale: locale, key: code, ours: csym,
                   theirs: r["currencySymbol"][code])
        end
        @cases += 1
        narrow = Rhoella.currency_symbol(code, locale, form: "narrow")
        if narrow != r["currencyNarrow"][code]
          add_diff(aspect: "currency_narrow", locale: locale, key: code, ours: narrow,
                   theirs: r["currencyNarrow"][code])
        end
        @cases += 1
        cname = Rhoella.currency_name(code, locale)
        if cname != r["currencyName"][code]
          add_diff(aspect: "currency_name", locale: locale, key: code, ours: cname,
                   theirs: r["currencyName"][code])
        end
        NUMBER_CURRENCIES.each do |v|
          @cases += 1
          ours = NumberStyle.render(cur_pat, v, syms, mgd: mgd, digit_set: digits,
                                    currency_symbol: csym, currency_digits: cdig, spacing: spacing)
          theirs = r["currency"][code]["values"][v]
          add_diff(aspect: "currency", locale: locale, key: code, sub: v, ours: ours, theirs: theirs,
                   pattern: cur_pat) if ours != theirs
        end
      end

      CURRENCY_FRACTION_CODES.each do |code|
        @cases += 1
        cd = Rhoella.currency_fraction(code)["digits"]
        theirs = r["fractionDigits"][code]
        next if theirs == [cd, cd]

        add_diff(aspect: "currency_fraction_digits", locale: locale, key: code, ours: "#{cd}..#{cd}",
                 theirs: theirs.inspect)
      end
    end
  end

  # ---- date -----------------------------------------------------------
  def run_date
    job = { "gate" => "date", "locales" => locales, "skeletons" => DATE_SKELETONS,
            "times" => DATE_TIMES, "dateFields" => DATE_FIELDS.values }
    res = oracle(job)["result"]
    locales.each do |locale|
      r = res[locale]
      if r.nil? || r["error"]
        add_diff(aspect: "error", locale: locale, key: "", theirs: r && r["error"])
        next
      end
      sym = Rhoella::Cldr.calendar_symbols(locale)
      nf = Rhoella::Cldr.number_format(locale)
      if sym.nil? || nf.nil?
        add_diff(aspect: "error", locale: locale, key: "", ours: nil, theirs: "calendar_symbols/number_format nil")
        next
      end
      ns = nf["default_numbering_system"]
      rec = Rhoella::Cldr.numbering_system(ns)
      digits = rec && rec["type"] == "numeric" ? rec["digits"] : "0123456789"
      tz_long = Rhoella::Cldr.time_zone_name("Etc/UTC", locale, width: "long", kind: "standard")
      tz_short = Rhoella::Cldr.time_zone_name("Etc/UTC", locale, width: "short", kind: "standard")
      flexible = lambda do |h, m|
        name = Rhoella::Cldr.day_period(format("%02d:%02d", h, m), locale)
        sym.dig("dayPeriods", "format", "wide", name) || name
      end
      make_ctx = lambda do |date|
        { year: date.year, month: date.month, day: date.day, weekday: WEEKDAYS[date.wday],
          hour: date.hour, minute: date.min, second: date.sec, symbols: sym, tz_long: tz_long || "",
          tz_short: tz_short || "", flexible: flexible }
      end
      ctx1 = make_ctx.call(INSTANT_1)
      ctx2 = make_ctx.call(INSTANT_2)

      %w[full long medium short].each do |w|
        pat = Rhoella::Cldr.date_pattern(locale, kind: "date", format: w)
        { "1" => [ctx1, r["date"]["1"][w]], "2" => [ctx2, r["date"]["2"][w]] }.each do |sub, (ctx, obs)|
          @cases += 1
          ours = DateStyle.render(pat, ctx, digit_set: digits)
          next if ours == obs["str"]

          causes = date_causes(pat, ours, obs["str"], obs["parts"], ctx)
          add_diff(aspect: "date", locale: locale, key: w, sub: sub, ours: ours, theirs: obs["str"],
                   pattern: pat, causes: causes)
        end
      end

      %w[full long medium short].each do |w|
        pat = Rhoella::Cldr.date_pattern(locale, kind: "time", format: w)
        obs = r["time"][w]
        @cases += 1
        ours = DateStyle.render(pat, ctx1, digit_set: digits)
        next if ours == obs["str"]

        causes = date_causes(pat, ours, obs["str"], obs["parts"], ctx1)
        toks = DateStyle.tokens(pat)
        if toks.any? { |c, n| c == "z" && n >= 4 } && tz_long.nil?
          causes = ["zone_missing"]
        elsif toks.any? { |c, _| c == "z" } && tz_short.nil?
          causes = ["zone_missing"]
        end
        add_diff(aspect: "time", locale: locale, key: w, sub: "1", ours: ours, theirs: obs["str"],
                 pattern: pat, causes: causes)
      end

      %w[full long medium short].each do |w|
        dtpat = Rhoella::Cldr.date_pattern(locale, kind: "datetime", format: w)
        idate = r["date"]["1"][w]["str"]
        itime = r["time"][w]["str"]
        theirs = r["dateTime"][w]
        ours = dtpat.sub("{1}", idate).sub("{0}", itime)
        @cases += 1
        next if ours == theirs

        # decomposition: the Intl datetime string minus the Intl date and
        # time strings leaves ICU's glue (first {1} then {0}, or {0} first).
        first = dtpat.index("{1}") < dtpat.index("{0}") ? [idate, itime] : [itime, idate]
        rest = theirs.dup
        ok = true
        glue_icu = +""
        first.each do |part|
          idx = rest.index(part)
          if idx.nil?
            ok = false
            break
          end
          glue_icu << rest[0...idx]
          rest = rest[(idx + part.length)..]
        end
        glue_icu << rest if ok
        our_glue = DateStyle.glue(dtpat)
        causes = if !ok
                   ["datetime_unknown"]
                 elsif ws(glue_icu) != ws(our_glue)
                   ["datetime_glue"]
                 else
                   ["datetime_glue_same_but_different"]
                 end
        add_diff(aspect: "datetime", locale: locale, key: w, sub: "1", ours: ours, theirs: theirs,
                 pattern: dtpat, causes: causes, extra: { "glue_icu" => ok ? glue_icu : nil, "glue_ours" => our_glue })
      end

      DATE_SKELETONS.each_key do |name|
        pat = Rhoella::Cldr.date_skeleton(locale, name)
        if pat.nil?
          @skips += 1
          next
        end
        toks = DateStyle.tokens(pat)
        short_weekday = toks.any? { |c, n| c == "c" && n >= 4 && n <= 6 }
        { "1" => [ctx1, r["skeleton"][name][0]], "2" => [ctx2, r["skeleton"][name][1]] }.each do |sub, (ctx, obs)|
          @cases += 1
          ours = DateStyle.render(pat, ctx, digit_set: digits)
          next if ours == obs["str"]

          causes = short_weekday ? ["short_weekday"] : date_causes(pat, ours, obs["str"], obs["parts"], ctx)
          add_diff(aspect: "skeleton", locale: locale, key: name, sub: sub, ours: ours, theirs: obs["str"],
                   pattern: pat, causes: causes)
        end
      end

      { "long" => "wide", "short" => "abbreviated", "narrow" => "narrow" }.each do |ew, width|
        @cases += 1
        ours = sym.dig("eras", width, "1")
        next if ours == r["era"][ew]

        add_diff(aspect: "era", locale: locale, key: ew, sub: "1", ours: ours, theirs: r["era"][ew],
                 causes: ["era"])
      end

      if Rhoella::Cldr.day_period_rules(locale)
        DATE_TIMES.each do |t|
          @cases += 1
          name = Rhoella::Cldr.day_period(t, locale)
          ours = sym.dig("dayPeriods", "format", "wide", name) || name
          theirs = r["dayPeriod"][t]
          next if ours == theirs

          causes = []
          causes = ["midnight"] if t == "00:00" && name == "midnight" &&
                                   covering_day_period(locale, "00:00", sym) == theirs
          add_diff(aspect: "day_period", locale: locale, key: t, sub: "1", ours: ours, theirs: theirs,
                   causes: causes.empty? ? ["day_period_unknown"] : causes, extra: { "rule" => name })
        end
      end

      DATE_FIELDS.each do |field, intl_field|
        @cases += 1
        ours = Rhoella::Cldr.date_field_name(field, locale)
        theirs = r["dateFields"] && r["dateFields"][intl_field]
        next if ours == theirs

        add_diff(aspect: "date_field_name", locale: locale, key: field, sub: "1", ours: ours,
                 theirs: theirs, causes: ["date_field_name"])
      end
    end
  end

  # the wide display name of the covering interval rule at a time
  # (ignoring the fixed `at` points)
  def covering_day_period(locale, time, sym)
    minutes = time.split(":").map(&:to_i).then { |h, m| h * 60 + m }
    rules = Rhoella::Cldr.day_period_rules(locale)["format"]
    rule = rules.find do |_name, r|
      next false unless r["from"]

      from = r["from"].split(":").map(&:to_i).then { |h, m| h * 60 + m }
      before = r["before"].split(":").map(&:to_i).then { |h, m| h * 60 + m }
      before > from ? (minutes >= from && minutes < before) : (minutes >= from || minutes < before)
    end
    rule && (sym.dig("dayPeriods", "format", "wide", rule[0]) || rule[0])
  end

  # Structural cause predicates for a date/time/skeleton diff:
  #   whitespace       equal once NBSP/NNBSP/thin space are ASCII spaces
  #   dayperiod_width  the 'a' token rendered from the wide dayPeriods
  #                    table; replacing that value with ICU's dayPeriod
  #                    part yields the ICU string
  #   name_value       substituting the format-context month/weekday
  #                    values we rendered with ICU's parts yields the
  #                    ICU string (stand-alone context or name drift)
  #   unknown          anything else
  def date_causes(pattern, ours, theirs, parts, ctx)
    return ["whitespace"] if ws(ours) == ws(theirs)

    cand = ws(ours)
    target = ws(theirs)
    toks = pattern ? DateStyle.tokens(pattern) : []
    if toks.any? { |c, _| c == "a" }
      wv = ws(ctx[:symbols].dig("dayPeriods", "format", "wide", ctx[:hour] < 12 ? "am" : "pm"))
      pv = ws(part_value(parts, "dayPeriod"))
      return ["dayperiod_width"] if !wv.empty? && !pv.empty? && wv != pv && cand.sub(wv, pv) == target
    end
    # the name values the pattern's own tokens rendered (month: MMM/LLL
    # abbreviated, MMMM/LLLL wide; weekday: EEE/ccc abbreviated,
    # EEEE/cccc wide) — substituted by ICU's part value for that field
    month = ctx[:month].to_s
    weekday = ctx[:weekday]
    used = []
    toks.each do |c, n|
      case c
      when "M", "L"
        next if n < 3 # numeric month tokens name nothing

        width = n >= 4 ? "wide" : "abbreviated"
        used << [ctx[:symbols].dig("months", "format", width, month), "month"]
      when "E", "c"
        width = n == 4 ? "wide" : "abbreviated"
        used << [ctx[:symbols].dig("days", "format", width, weekday), "weekday"]
      end
    end
    alt = cand.dup
    used.compact.map { |v, t| [ws(v), t] }.uniq.each do |v, ptype|
      pv = ws(part_value(parts, ptype))
      next if pv.empty? || v == pv || v.empty?

      alt = alt.sub(v, pv) if alt.include?(v)
    end
    return ["name_value"] if alt == target

    ["unknown"]
  end

  def part_value(parts, type)
    hit = (parts || []).find { |t, _| t == type }
    hit ? hit[1].to_s : ""
  end

  # ---- classification --------------------------------------------------
  def classify(diff)
    @rulings.each do |r|
      next unless r["gate"] == diff[:gate]
      next unless match_list?(r["aspects"], diff[:aspect])
      next unless match_list?(r["locales"], diff[:locale])
      next unless match_list?(r["keys"], diff[:key])
      next unless match_list?(r["subs"], diff[:sub])
      next unless ruling_match?(r, diff)

      return r
    end
    nil
  end

  def match_list?(list, value)
    list.nil? || list == "*" || list.include?(value)
  end

  def ruling_match?(ruling, diff)
    ok = true
    if ruling["causes"]
      ok &&= (ruling["causes"] & diff[:causes]).any?
    end
    if ruling["ledger"]
      ok &&= ruling["ledger"].any? { |e| ledger_match?(e, diff) }
    end
    ok
  end

  def ledger_match?(entry, diff)
    entry["aspect"] == diff[:aspect] && entry["locale"] == diff[:locale] &&
      entry["key"] == diff[:key] && entry["sub"].to_s == diff[:sub].to_s &&
      entry["ours"] == diff[:ours] && entry["theirs"] == diff[:theirs]
  end

end

# ---------------------------------------------------------------------
# Driver
# ---------------------------------------------------------------------
def node_skip_reason
  info = Gate.node_info(ENV["INTL_GATE_NODE"] || "node")
  return "node not found (set INTL_GATE_NODE or install Node >= #{MIN_NODE_MAJOR})" if info.nil?

  major = info["node"].to_s.sub(/\Av/, "").split(".").first.to_i
  return "Node #{info['node']} is older than #{MIN_NODE_MAJOR}" if major < MIN_NODE_MAJOR
  return "Node #{info['node']} has no ICU (process.versions.icu nil)" if info["icu"].nil? || info["icu"].to_s.empty?
  return "Node #{info['node']} ICU #{info['icu']} is not full-ICU (ja/ar unsupported)" unless info["full"]

  nil
end

def escape(text)
  text.to_s.gsub("\u202F", "<NNBSP>").gsub("\u00A0", "<NBSP>").gsub("\u200E", "<LRM>")
      .gsub("\u200F", "<RLM>").gsub("\u2066", "<LRI>").gsub("\u2069", "<PDI>").gsub("\u2068", "<FSI>")
end

def main(argv)
  if ENV["INTL_GATE_SKIP"]
    puts "SKIP[intl-differential]: INTL_GATE_SKIP is set"
    return 0
  end
  reason = node_skip_reason
  if reason
    if ENV["INTL_GATE_REQUIRE_NODE"]
      warn "intl-differential: #{reason}"
      return 1
    end
    puts "SKIP[intl-differential]: #{reason}"
    return 0
  end

  Rhoella::Cldr.data_path = DATA_DIR
  rulings_doc = JSON.parse(File.read(RULINGS_PATH))
  rulings = rulings_doc["rulings"]
  all_locales = Rhoella::Cldr.locales
  locales = ENV["INTL_GATE_LOCALES"] ? ENV["INTL_GATE_LOCALES"].split(",") : all_locales
  unknown_locales = locales - all_locales
  unless unknown_locales.empty?
    warn "intl-differential: not baked locales: #{unknown_locales.join(', ')}"
    return 1
  end

  gates = argv.reject { |a| a.start_with?("--") }
  gates = %w[plural number date] if gates.empty? || gates == ["all"]
  bad = gates - %w[plural number date]
  unless bad.empty?
    warn "usage: ruby tools/intl_differential_gate.rb [plural|number|date|all]"
    return 2
  end
  dump = argv.include?("--dump-diffs")
  verbose = ENV["INTL_GATE_VERBOSE"]
  strict = ENV["INTL_GATE_STRICT"]

  info = Gate.node_info(ENV["INTL_GATE_NODE"] || "node")
  puts "intl-differential gate: Node #{info['node']} ICU #{info['icu']} CLDR #{info['cldr']} " \
       "(pinned bake CLDR #{Rhoella::Cldr.release}); #{locales.size} locales"

  undocumented = 0
  findings = 0
  all_dumps = []
  gates.each do |name|
    gate = Gate.new(name, locales, rulings)
    case name
    when "plural" then gate.run_plural
    when "number" then gate.run_number
    when "date" then gate.run_date
    end
    counts = Hash.new(0)
    by_ruling = Hash.new { |h, k| h[k] = Hash.new(0) }
    gate.diffs.each do |diff|
      r = gate.classify(diff)
      if r
        counts[r["kind"]] += 1
        by_ruling[r["id"]][r["kind"]] += 1
      else
        counts["undocumented"] += 1
      end
    end
    passed = gate.cases - gate.diffs.size
    puts
    puts format("== %s gate: %d cases over %d locales%s — pass %d, diff %d " \
                "(drift %d, boundary %d, finding %d, UNDOCUMENTED %d)%s",
                name, gate.cases, locales.size, gate.skips.positive? ? " (#{gate.skips} lookup misses)" : "",
                passed, gate.diffs.size, counts["drift"], counts["boundary"], counts["finding"],
                counts["undocumented"], dump ? "" : "")
    by_ruling.each do |id, kinds|
      ruling = rulings.find { |x| x["id"] == id }
      n = kinds.values.sum
      puts format("   %-8s %-44s %5d  %s", ruling["kind"], id, n, ruling["summary"].to_s[0, 96])
    end
    undocumented += counts["undocumented"]
    findings += counts["finding"]

    if verbose || dump
      gate.diffs.each do |diff|
        r = gate.classify(diff)
        next if r && !verbose && !dump

        line = format("%-13s %-22s %-10s key=%-10s sub=%-6s ours=%s theirs=%s causes=%s",
                      r ? r["id"] : "UNDOCUMENTED", diff[:aspect], diff[:locale], diff[:key].to_s[0, 10],
                      diff[:sub].to_s[0, 6], escape(diff[:ours].inspect)[0, 70],
                      escape(diff[:theirs].inspect)[0, 70], diff[:causes].inspect)
        puts "   #{line}"
      end
    end
    all_dumps << gate.diffs.map { |d| d.merge("ruling" => (gate.classify(d) || {})["id"], "kind" => (gate.classify(d) || {})["kind"]) } if dump
  end

  if dump
    File.write(ENV["INTL_GATE_DUMP"] || "/tmp/intl-differential-diffs.json", JSON.pretty_generate(all_dumps.flatten) + "\n")
    puts "\ndiffs written to #{ENV['INTL_GATE_DUMP'] || '/tmp/intl-differential-diffs.json'}"
  end

  puts
  verdict = if undocumented.positive?
              "FAIL — #{undocumented} UNDOCUMENTED difference(s)"
            elsif strict && findings.positive?
              "FAIL (strict) — #{findings} documented finding(s)"
            else
              "PASS"
            end
  puts "GATE[intl-differential]: #{verdict}"
  undocumented.positive? || (strict && findings.positive?) ? 1 : 0
end

exit(main(ARGV.dup)) if $PROGRAM_NAME == __FILE__
