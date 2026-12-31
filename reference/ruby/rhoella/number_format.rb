# frozen_string_literal: true

module Rhoella
  module NumberFormat
    module_function

    ROUNDING_MODES = {
      "ceil" => :ceil, "floor" => :floor, "expand" => :expand, "trunc" => :trunc,
      "halfCeil" => :half_ceil, "halfFloor" => :half_floor, "halfExpand" => :half_expand,
      "halfTrunc" => :half_trunc, "halfEven" => :half_even
    }.freeze
    ROUNDING_INCREMENTS = [1, 2, 5, 10, 20, 25, 50, 100, 200, 250, 500, 1000, 2000, 2500, 5000].freeze

    # The per-locale formatting data from the sealed package: the
    # number symbols and patterns of number_format; en-US data when
    # the package (or its CLDR build) lacks the locale. `numbering_system:`
    # selects the per-system symbol record (numbering-system-symbols)
    # and the system's digit table (numbering-systems) for the Fluent
    # NUMBER surface (rhoella/rhoella#441); without it the MF2 path is
    # unchanged (ASCII digits).
    def locale_data(locale, numbering_system: nil)
      digits = nil
      fmt = nil
      if numbering_system
        record = begin
          Rhoella::Cldr.number_symbols_for(locale, numbering_system)
        rescue Rhoella::CldrError
          nil
        end
        fmt = record if record
        digits = (Rhoella::Cldr.numbering_system(numbering_system) || {})["digits"]
      end
      if fmt.nil?
        fmt = begin
          Rhoella.number_format(locale)
        rescue Rhoella::CldrError
          nil
        end
        fmt ||= Rhoella.number_format("en-US")
      end
      patterns = (fmt && fmt["patterns"]) || {}
      symbols = (fmt && fmt["symbols"]) || {}
      decimal_pattern = patterns["decimal"] || fmt["decimal_pattern"] || "#,##0.###"
      {
        decimal: symbols["decimal"] || ".",
        group: symbols["group"] || ",",
        plus: symbols["plusSign"] || "+",
        minus: symbols["minusSign"] || "-",
        percent: symbols["percentSign"] || "%",
        decimal_pattern: decimal_pattern,
        percent_pattern: patterns["percent"] || fmt["percent_pattern"] || "#,##0%",
        currency_pattern: patterns["currency"] || fmt["currency_pattern"] || "¤#,##0.00",
        group_size: (fmt && fmt.dig("grouping", "primary")) || primary_group_size(decimal_pattern),
        min_grouping: (fmt && fmt["minimum_grouping_digits"]).to_i.positive? ? fmt["minimum_grouping_digits"].to_i : 1,
        locale: locale,
        digits: digits
      }
    end

    # The decimal pattern's primary group size ("#,##0.###" → 3; no
    # separator → 0, never grouped).
    def primary_group_size(pattern)
      int_part = pattern.to_s.split(".", 2).first.to_s
      tail = int_part.split(",", -1).last.to_s
      tail.length
    end

    # Map ASCII digits to a numbering system's digit table (the ten
    # characters of numbering-systems.json "digits"); a no-op when the
    # data carries none (the latn default).
    def map_digits(text, data)
      digits = data[:digits]
      return text unless digits && digits.length == 10

      text.tr("0123456789", digits)
    end

    def format(value, options, locale)
      build_pieces(value, options, locale).map { |piece| piece[1] }.join
    end

    def parts(value, options, locale)
      build_pieces(value, options, locale).map { |type, text| { "type" => type.to_s, "value" => text } }
    end

    # The plain (ASCII, ungrouped) decimal digits of the rounded
    # value — for exact-match serialization and plural operands.
    def plain_digits(value, options, locale)
      data = locale_data(locale)
      style = options[:style] || :decimal
      digits_for(value.abs, options, style, value.negative?, data)
    end

    # The value rounded as the options direct (used for :integer's
    # resolved value).
    def round_value(value, options, locale)
      int_str, frac_str = plain_digits(value, options, locale)
      r = Rational(frac_str.empty? ? int_str : "#{int_str}.#{frac_str}")
      value.negative? ? -r : r
    end

    def build_pieces(value, options, locale)
      data = locale_data(locale)
      style = options[:style] || :decimal
      v = style == :percent ? value * 100 : value
      negative = v.negative?
      mag = v.abs
      int_str, frac_str = digits_for(mag, options, style, negative, data)
      min_int = options[:minimum_integer_digits] || 1
      int_str = int_str.rjust(min_int, "0") if int_str.length < min_int
      if options[:trailing_zero_display] == :strip_if_integer && frac_str.match?(/\A0*\z/)
        frac_str = ""
      end
      zero = int_str.match?(/\A0+\z/) && frac_str.match?(/\A0*\z/)
      sign = sign_for(negative, zero, options)
      pos, neg = pattern_for(style, options, data)
      accounting = style == :currency && options[:currency_sign] == :accounting

      pieces = []
      if accounting && negative
        fpre, fsuf = pos
        pieces << [:literal, "("]
        pieces << [:literal, fpre] unless fpre.empty?
        append_body(pieces, int_str, frac_str, data, options)
        pieces << [:literal, fsuf] unless fsuf.empty?
        pieces << [:literal, ")"]
        return pieces
      end
      if negative && neg && sign == :minus
        fpre, fsuf = neg
        pieces << [:literal, fpre] unless fpre.empty?
        append_body(pieces, int_str, frac_str, data, options)
        pieces << [:literal, fsuf] unless fsuf.empty?
        return pieces
      end
      fpre, fsuf = pos
      pieces << [:literal, fpre] unless fpre.empty?
      pieces << [:minusSign, data[:minus]] if sign == :minus
      pieces << [:plusSign, data[:plus]] if sign == :plus
      append_body(pieces, int_str, frac_str, data, options)
      pieces << [:literal, fsuf] unless fsuf.empty?
      pieces
    end

    def append_body(pieces, int_str, frac_str, data, options)
      chunks = group_chunks(int_str, options, data)
      chunks.each_with_index do |chunk, i|
        pieces << [:group, data[:group]] if i.positive?
        pieces << [:integer, map_digits(chunk, data)]
      end
      return if frac_str.empty?

      pieces << [:decimal, data[:decimal]]
      pieces << [:fraction, map_digits(frac_str, data)]
    end

    def group_chunks(int_str, options, data)
      min_group =
        case options[:use_grouping] || :auto
        when :never then return [int_str]
        when :always then 1
        when :min2 then 2
        else data[:min_grouping]
        end
      size = data[:group_size]
      return [int_str] if size.nil? || size <= 0 || int_str.length < size + min_group

      chunks = []
      i = int_str.length
      while i.positive?
        start = [i - size, 0].max
        chunks.unshift(int_str[start...i])
        i -= size
      end
      chunks
    end

    def sign_for(negative, zero, options)
      case options[:sign_display] || :auto
      when :always then negative ? :minus : :plus
      when :except_zero then negative ? :minus : (zero ? nil : :plus)
      when :never then nil
      else negative ? :minus : nil
      end
    end

    def pattern_for(style, options, data)
      pat =
        case style
        when :percent then data[:percent_pattern]
        when :currency then data[:currency_pattern]
        else data[:decimal_pattern]
        end
      pos, neg = pat.split(";", 2)
      [expand_pattern(pos, style, options, data), neg && expand_pattern(neg, style, options, data)]
    end

    def expand_pattern(subpattern, style, options, data)
      m = /\A([^0#.,]*)([0#.,]+)(.*)\z/m.match(subpattern)
      return ["", ""] unless m

      prefix = m[1]
      suffix = m[3]
      case style
      when :percent
        prefix = prefix.gsub("%", data[:percent])
        suffix = suffix.gsub("%", data[:percent])
      when :currency
        marker = currency_marker(options, data)
        prefix = prefix.gsub("¤", marker)
        suffix = suffix.gsub("¤", marker)
      end
      [prefix, suffix]
    end

    def currency_marker(options, data)
      code = options[:currency].to_s
      case options[:currency_display] || :symbol
      when :never then ""
      when :code then code
      when :name then currency_name(code, data[:locale]) || code
      when :narrow_symbol then currency_symbol(code, data[:locale], "narrow")
      else currency_symbol(code, data[:locale], "standard")
      end
    end

    def currency_symbol(code, locale, form)
      Rhoella.currency_symbol(code, locale, form: form) || code
    rescue Rhoella::CldrError
      code
    end

    def currency_name(code, locale)
      Rhoella.currency_name(code, locale)
    rescue Rhoella::CldrError
      nil
    end

    def currency_digits(code)
      frac = Rhoella.currency_fraction(code)
      digits = frac && frac["digits"]
      digits.nil? ? 2 : digits.to_i
    rescue Rhoella::CldrError
      2
    end

    def default_fraction_digits(style)
      case style
      when :percent, :integer then [0, 0]
      when :currency then [2, 2]
      else [0, 3]
      end
    end

    # Round the non-negative magnitude per the options; returns
    # [integer_digits, fraction_digits] (no grouping, no sign).
    def digits_for(mag, options, style, negative, data)
      mode = options[:rounding_mode] || :half_expand
      priority = options[:rounding_priority] || :auto
      default_min, default_max = default_fraction_digits(style)
      mnfd = options[:minimum_fraction_digits]
      mxfd = options[:maximum_fraction_digits]
      mnsd = options[:minimum_significant_digits]
      mxsd = options[:maximum_significant_digits]
      has_sd = !mnsd.nil? || !mxsd.nil?
      increment = options[:rounding_increment]

      fraction_digits = lambda do
        lo = mnfd || default_min
        hi = mxfd || default_max
        hi = lo if hi < lo
        round_fraction(mag, hi, lo, mode, negative, increment)
      end
      significant_digits = -> { round_significant(mag, mxsd || 21, mnsd || 1, mode, negative) }

      if priority == :auto
        has_sd ? significant_digits.call : fraction_digits.call
      else
        sd = significant_digits.call
        fd = fraction_digits.call
        more = precision_of(sd) >= precision_of(fd)
        priority == :more_precision ? (more ? sd : fd) : (more ? fd : sd)
      end
    end

    def precision_of(digits)
      (digits[0] + digits[1]).sub(/\A0+/, "").sub(/0+\z/, "").length
    end

    def round_fraction(mag, max_frac, min_frac, mode, negative, increment)
      inc = increment || 1
      scale = 10**max_frac
      scaled = mag * scale
      n = round_to_increment(scaled, inc, mode, negative)
      int_part = n / scale
      frac_part = n % scale
      int_str = int_part.to_s
      frac_str = max_frac.zero? ? "" : frac_part.to_s.rjust(max_frac, "0")
      frac_str = frac_str.sub(/0+\z/, "")
      frac_str = frac_str.ljust(min_frac, "0") if frac_str.length < min_frac
      [int_str, frac_str]
    end

    def round_to_increment(x, inc, mode, negative)
      return round_rational(x, mode, negative) if inc == 1

      round_rational(x / inc, mode, negative) * inc
    end

    # Round to at most max_sig significant digits, keeping at least
    # min_sig (trailing zeros beyond min_sig are dropped — Intl's
    # default significant-digit display: 1.5 with min 3 max 21 →
    # "1.50", not 21 digits; 123456 with max 2 → "120,000"). A zero
    # magnitude keeps min_sig digits ("0.00" for min 3).
    def round_significant(mag, max_sig, min_sig, mode, negative)
      return ["0", "0" * (min_sig - 1)] if mag.zero?

      e = exponent_of(mag)
      scale = max_sig - 1 - e
      scaled = scale >= 0 ? mag * (10**scale) : mag / (10**-scale)
      n = round_rational(scaled, mode, negative)
      if n >= 10**max_sig
        n /= 10
        e += 1
      end
      digits = n.to_s
      trimmed = digits.sub(/0+\z/, "")
      trimmed = "0" if trimmed.empty?
      trimmed = digits[0, min_sig] if trimmed.length < min_sig && min_sig <= digits.length
      digits = trimmed
      exp10 = e - (digits.length - 1)
      if exp10 >= 0
        [digits + ("0" * exp10), ""]
      elsif -exp10 >= digits.length
        ["0", ("0" * (-exp10 - digits.length)) + digits]
      else
        [digits[0, digits.length + exp10], digits[(digits.length + exp10)..] || ""]
      end
    end

    def exponent_of(mag)
      e = 0
      if mag >= 1
        e += 1 while mag >= 10**(e + 1)
      else
        e -= 1 while mag < 10**e
      end
      e
    end

    # Round the non-negative Rational x to an integer in the rounding
    # mode; `negative` is the sign of the original value (ceil/floor
    # and the half-ceil/half-floor modes care).
    def round_rational(x, mode, negative)
      fl = x.floor
      return fl if x == fl

      case mode
      when :trunc then fl
      when :expand then fl + 1
      when :ceil then negative ? fl : fl + 1
      when :floor then negative ? fl + 1 : fl
      else
        frac = x - fl
        half = Rational(1, 2)
        if frac < half
          fl
        elsif frac > half
          fl + 1
        else
          case mode
          when :half_trunc then fl
          when :half_even then fl.even? ? fl : fl + 1
          when :half_ceil then negative ? fl : fl + 1
          when :half_floor then negative ? fl + 1 : fl
          else fl + 1
          end
        end
      end
    end
    # ---- The Fluent NUMBER pipeline (rhoella/rhoella#441) ---------------
    #
    # `fluent_format` is the engine behind the registered Fluent
    # `NUMBER()` builtin: the Intl.NumberFormat option subset Fluent
    # carries (notation / compact / signDisplay / style + currency /
    # percent / unit / significant digits / numberingSystem) over the
    # sealed CLDR data. It shares the rounding, grouping and pattern
    # machinery of the MF2 number functions above; the differences are
    # deliberate and documented in docs/number-format.md:
    #
    #   * sign placement — the sign precedes the style prefix
    #     ("-$1.00", Intl-shaped) unless the locale's currency pattern
    #     carries a negative subpattern, which supplies its own sign
    #     literals ("CHF-1'234.50" from de-CH's "¤-#,##0.00");
    #   * compact default rounding — 2 significant digits (Intl's
    #     compact default) when no fraction/significant option is given;
    #   * currency defaults — the currency's minor-unit digits
    #     (currency-fractions.json; 2 when the table does not list it);
    #   * currency `currencyDisplay: "name"` — the pluralized CLDR
    #     currency pattern ("{0} US dollars") chosen by the rounded
    #     number's plural category;
    #   * loud package lookups — an unknown currency or unit raises
    #     CldrError (no English fallback, the units/currencies law).
    #
    # The data hash comes from Functions.number_data: the symbols and
    # patterns of a number-symbol record plus :locale, :digits (the
    # numbering system's ten characters, or nil) and
    # :scientific_pattern.

    STATIC_EN_DATA = {
      decimal: ".", group: ",", plus: "+", minus: "-", percent: "%",
      decimal_pattern: "#,##0.###", percent_pattern: "#,##0%", currency_pattern: "¤#,##0.00",
      group_size: 3, min_grouping: 1, locale: nil, digits: nil,
      scientific_pattern: "#E0"
    }.freeze

    def fluent_format(value, options, data, negative_zero: false)
      explicit_rounding = !(options[:minimum_fraction_digits] || options[:maximum_fraction_digits] ||
                            options[:minimum_significant_digits] || options[:maximum_significant_digits]).nil?
      options = fluent_effective_options(options)
      style = options[:style] || :decimal
      v = style == :percent ? value * 100 : value
      notation = options[:notation] || :standard
      core =
        case notation
        when :scientific, :engineering
          fluent_scientific_core(v, options, data, notation, negative_zero)
        when :compact
          fluent_compact_core(v, options, data, negative_zero, explicit_rounding)
        else
          fluent_decimal_core(v, options, data, negative_zero)
        end
      return fluent_unit_format(core, options, data) if style == :unit

      assemble_core(core, options, data, style)
    end

    # Fill the style's default fraction digits unless significant-digit
    # options are present (significant digits take precedence, Intl's
    # roundingPriority "auto").
    def fluent_effective_options(options)
      o = options.dup
      return o if o[:minimum_significant_digits] || o[:maximum_significant_digits]

      if o[:style] == :currency
        digits = currency_digits(o[:currency])
        lo = o[:minimum_fraction_digits] || digits
        hi = o[:maximum_fraction_digits] || digits
      else
        lo = o[:minimum_fraction_digits] || 0
        hi = o[:maximum_fraction_digits] || (o[:style] == :percent ? 0 : 3)
      end
      hi = lo if hi < lo
      o[:minimum_fraction_digits] = lo
      o[:maximum_fraction_digits] = hi
      o
    end

    def fluent_decimal_core(value, options, data, negative_zero)
      negative = value.negative? || (value.zero? && negative_zero)
      mag = value.abs
      int_str, frac_str = digits_for(mag, options, :decimal, negative, data)
      min_int = options[:minimum_integer_digits] || 1
      int_str = int_str.rjust(min_int, "0") if int_str.length < min_int
      zero = int_str.match?(/\A0+\z/) && frac_str.match?(/\A0*\z/)
      { int: int_str, frac: frac_str, negative: negative, zero: zero, prefix: "", suffix: "" }
    end

    def fluent_scientific_core(value, options, data, notation, negative_zero)
      negative = value.negative? || (value.zero? && negative_zero)
      mag = value.abs
      exp = 0
      mant = Rational(0)
      unless mag.zero?
        e = exponent_of(mag)
        exp = notation == :engineering ? (e / 3).floor * 3 : e
        mant = mag / (10**exp)
      end
      int_str, frac_str = digits_for(mant, options, :decimal, negative, data)
      limit = notation == :engineering ? 1000 : 10
      step = notation == :engineering ? 3 : 1
      8.times do
        rounded = Rational(frac_str.empty? ? int_str : "#{int_str}.#{frac_str}")
        break if rounded < limit

        exp += step
        mant = mag / (10**exp)
        int_str, frac_str = digits_for(mant, options, :decimal, negative, data)
      end
      mant_prefix, mant_suffix, exp_text = scientific_affixes(data, exp)
      zero = int_str.match?(/\A0+\z/) && frac_str.match?(/\A0*\z/)
      { int: int_str, frac: frac_str, negative: negative, zero: zero,
        prefix: mant_prefix, suffix: "#{mant_suffix}#{exp_text}" }
    end

    # The scientific pattern from number-patterns.json: a mantissa
    # placeholder "#" and an exponent part after "E" (e.g. "#E0", or
    # the CLDR 49 bracket-wrapped "[#E0]" form for gu/hi/mr, whose
    # brackets are normalised away; a pattern without "E" — lo's "#" —
    # takes the root "#E0"). Returns [mantissa prefix, mantissa suffix,
    # exponent component].
    def scientific_affixes(data, exp)
      pattern = data[:scientific_pattern].to_s
      pattern = "#E0" if pattern.empty?
      if pattern.length > 2 && pattern.start_with?("[") && pattern.end_with?("]")
        pattern = pattern[1...-1]
      end
      pattern = "#E0" unless pattern.include?("E")
      idx = pattern.index("E")
      mant_part = pattern[0...idx]
      exp_part = pattern[(idx + 1)..].to_s
      hash = mant_part.index("#") || 0
      mant_prefix = mant_part[0...hash]
      mant_suffix = mant_part[(hash + 1)..].to_s
      m = /\A([^0]*)(0+)(.*)\z/m.match(exp_part)
      exp_prefix = m ? m[1] : exp_part
      exp_zeros = m ? m[2].length : 1
      exp_suffix = m ? m[3].to_s : ""
      plus = exp_prefix.include?("+")
      exp_prefix = exp_prefix.delete("+")
      sign = exp.negative? ? data[:minus] : (plus ? data[:plus] : "")
      digits = map_digits(exp.abs.to_s.rjust(exp_zeros, "0"), data)
      [mant_prefix, mant_suffix, "E#{exp_prefix}#{sign}#{digits}#{exp_suffix}"]
    end

    def fluent_compact_core(value, options, data, negative_zero, explicit_rounding)
      negative = value.negative? || (value.zero? && negative_zero)
      mag = value.abs
      locale = data[:locale] || "en-US"
      compact_style = (options[:compact_display] || :short).to_s
      formats = begin
        Rhoella::Cldr.compact_decimal_formats(locale)
      rescue Rhoella::CldrError
        nil
      end
      table = formats && formats[compact_style]
      return fluent_decimal_core(value, options, data, negative_zero) if table.nil? || table.empty?

      c_opts = options
      unless explicit_rounding
        c_opts = options.merge(minimum_significant_digits: 1, maximum_significant_digits: 2)
      end

      int0, frac0 = digits_for(mag, c_opts, :decimal, negative, data)
      rounded = Rational(frac0.empty? ? int0 : "#{int0}.#{frac0}")
      return fluent_decimal_core(value, c_opts, data, negative_zero) if rounded.zero? || rounded < 1000

      keys = table.keys.map(&:to_i).select(&:positive?).sort
      return fluent_decimal_core(value, c_opts, data, negative_zero) if keys.empty?

      exp = exponent_of(rounded)
      key = keys.reverse.find { |k| (k.to_s.length - 1) <= exp } || keys.first
      max_key_exp = keys.last.to_s.length - 1

      loop do
        other = Rhoella::Cldr.compact_decimal_pattern(locale, key, count: "other", style: compact_style)
        return fluent_decimal_core(value, c_opts, data, negative_zero) if other.nil? || plain_compact?(other)

        parsed = parse_compact_pattern(other)
        d0 = parsed[:zeros].zero? ? 1 : parsed[:zeros]
        divisor = key / (10**(d0 - 1))
        scaled = mag / divisor
        int_s, frac_s = digits_for(scaled, c_opts, :decimal, negative, data)
        scaled_r = Rational(frac_s.empty? ? int_s : "#{int_s}.#{frac_s}")
        if scaled_r >= 10**d0
          key_exp = key.to_s.length - 1
          if key_exp < max_key_exp
            key = keys.find { |k| k.to_s.length - 1 > key_exp } || key * 10
          else
            key *= 10
          end
          next
        end

        scaled_str = frac_s.empty? ? int_s : "#{int_s}.#{frac_s}"
        entry = table[key.to_s]
        count = if !negative && scaled_r == 1 && entry && entry["1"]
                  "1"
                else
                  Rhoella::PluralRules.category(scaled_str, locale)
                end
        pattern = Rhoella::Cldr.compact_decimal_pattern(locale, key, count: count, style: compact_style)
        pattern ||= other
        parsed = parse_compact_pattern(pattern)
        if parsed[:zeros].zero?
          literal = parsed[:prefix] + parsed[:suffix]
          return { int: "", frac: "", negative: negative, zero: false, prefix: "", suffix: literal }
        end
        if parsed[:zeros] != d0
          divisor = key / (10**(parsed[:zeros] - 1))
          scaled = mag / divisor
          int_s, frac_s = digits_for(scaled, c_opts, :decimal, negative, data)
        end
        min_int = options[:minimum_integer_digits] || 1
        int_s = int_s.rjust(min_int, "0") if int_s.length < min_int
        zero = int_s.match?(/\A0+\z/) && frac_s.match?(/\A0*\z/)
        return { int: int_s, frac: frac_s, negative: negative, zero: zero,
                 prefix: parsed[:prefix], suffix: parsed[:suffix] }
      end
    end

    # The "0"-only compact pattern means the locale does not abbreviate
    # at this magnitude (de short 1000..100000): the number formats in
    # the plain decimal style instead.
    def plain_compact?(pattern)
      parsed = parse_compact_pattern(pattern)
      parsed[:zeros].positive? && parsed[:prefix].empty? && parsed[:suffix].empty?
    end

    # Parse a CLDR compact decimal pattern: strip apostrophe quoting
    # ("0 Mio'.'" → "0 Mio."), then the run of zeros is the digit
    # placeholder with literal prefix/suffix around it. A pattern with
    # no zeros (fr long "mille") is a pure literal.
    def parse_compact_pattern(pattern)
      text = +""
      s = pattern.to_s
      i = 0
      while i < s.length
        ch = s[i]
        if ch == "'"
          if s[i + 1] == "'"
            text << "'"
            i += 2
          else
            j = s.index("'", i + 1) || s.length
            text << s[(i + 1)...j].to_s
            i = j + 1
          end
        else
          text << ch
          i += 1
        end
      end
      m = /\A([^0]*)(0+)(.*)\z/m.match(text)
      return { prefix: text, suffix: "", zeros: 0 } unless m

      { prefix: m[1], suffix: m[3], zeros: m[2].length }
    end

    def assemble_core(core, options, data, style)
      negative = core[:negative]
      zero = core[:zero]
      sign = sign_for(negative, zero, options)
      if style == :currency && (options[:currency_display] || :symbol) == :name
        return assemble_currency_name(core, options, data, sign)
      end

      prefix = ""
      suffix = ""
      if style == :percent || style == :currency
        pos, neg = pattern_for(style, options, data)
        if negative && neg && sign == :minus
          prefix, suffix = neg
          sign = nil
        else
          prefix, suffix = pos
        end
      end

      pieces = []
      pieces << [sign == :minus ? :minusSign : :plusSign,
                 sign == :minus ? data[:minus] : data[:plus]] if sign
      pieces << [:literal, prefix] unless prefix.empty?
      pieces << [:literal, core[:prefix]] unless core[:prefix].to_s.empty?
      append_body(pieces, core[:int], core[:frac], data, options)
      pieces << [:literal, core[:suffix]] unless core[:suffix].to_s.empty?
      pieces << [:literal, suffix] unless suffix.empty?
      pieces.map { |piece| piece[1] }.join
    end

    def assemble_currency_name(core, options, data, sign)
      locale = data[:locale] || "en-US"
      code = options[:currency].to_s
      count = core[:frac].to_s.empty? ? core[:int].to_s : "#{core[:int]}.#{core[:frac]}"
      pattern = Rhoella::Cldr.currency_pattern(code, count: count, locale: locale)
      raise CldrError, "no currency pattern for #{code.inspect} in #{locale.inspect}" unless pattern

      pieces = []
      pieces << [sign == :minus ? :minusSign : :plusSign,
                 sign == :minus ? data[:minus] : data[:plus]] if sign
      append_body(pieces, core[:int], core[:frac], data, options)
      number = pieces.map { |piece| piece[1] }.join
      pattern.sub("{0}", number)
    end

    # The unit style: the number core (with its sign, grouping, digits
    # and any notation decoration) fills the unit pattern's {0}; the
    # plural category comes from the formatted number (the compact /
    # scientific mantissa for those notations).
    def fluent_unit_format(core, options, data)
      locale = data[:locale] || "en-US"
      number = assemble_core(core, options, data, :decimal)
      count = core[:frac].to_s.empty? ? core[:int].to_s : "#{core[:int]}.#{core[:frac]}"
      count = "0" if count.empty?
      form = (options[:unit_display] || :short).to_s
      unit_id = resolve_unit_id(options[:unit].to_s, locale, form)
      pattern = Rhoella::Cldr.unit_pattern(unit_id, count: count, locale: locale, form: form)
      raise CldrError, "no unit pattern for #{options[:unit].inspect} in #{locale.inspect}" unless pattern

      pattern.gsub("{0}", number)
    end

    # A Fluent NUMBER `unit:` names the CLDR core unit identifier
    # (Intl-style: "kilometer", "kilometer-per-hour", "megabyte"); the
    # baked ids carry the category prefix (length-kilometer,
    # speed-kilometer-per-hour, digital-megabyte). The exact id wins;
    # otherwise the unique id ending in "-<name>". Anything else passes
    # through to the loud unknown-unit error.
    def resolve_unit_id(unit, locale, form)
      ids = Rhoella::Cldr.unit_ids(locale, form: form)
      return unit if ids.include?(unit)

      # The baked id is "<category>-<core unit id>": match on the core
      # id after the first hyphen segment ("length-kilometer" ↔
      # "kilometer", "speed-kilometer-per-hour" ↔ "kilometer-per-hour";
      # a bare suffix match would confuse "kilometer" with
      # "area-square-kilometer").
      matches = ids.select { |id| id.split("-", 2)[1] == unit }
      matches.length == 1 ? matches.first : unit
    end

  end
end
