# frozen_string_literal: true

module Rhoella
  # MessageFormat 2 — the Unicode MessageFormat 2 specification
  # (unicode-org/message-format-wg at the conformance-suite commit
  # f7de92a0593b): the full syntax, the data-model validation, pattern
  # selection, the default functions and the default bidi isolation
  # strategy.
  #
  # MF2 sits BESIDE the Fluent engine: separate entry points, no change
  # to the Fluent path. `Rhoella.mf2_format(source, params = {},
  # locale: "en-US", functions: nil, errors: nil, bidi_isolation:
  # :default)` formats a message; `Rhoella.mf2_format_parts(...)` returns
  # the structured parts. A `functions:` registry extends the default
  # set (a host callable `call(value, **options)`, the `locale` option
  # always supplied, whose String result formats the placeholder — or an
  # object responding to `resolve(operand, options, ctx)` returning a
  # `Rhoella::MF2::Value`).
  #
  # Default functions: `:string`, `:number`, `:integer`, `:percent`,
  # `:offset`, `:currency`, `:date`, `:time`, `:datetime` (the
  # specification's registry — numbers format against the sealed CLDR
  # number symbols/patterns of the locale, dates against the sealed
  # calendar symbols and date patterns) and rhoella's `:spellout` /
  # `:ordinal` (RBNF over the sealed package).
  #
  # Errors: a message that is not well-formed raises `SyntaxError`; a
  # well-formed but invalid message raises `DataModelError` (its `type`
  # is the specification's hyphenated error name). Errors emitted while
  # formatting or selecting are recoverable: they are collected as
  # `Rhoella::MF2::Issue` values in the `errors:` array a caller passes,
  # and the formatting continues with the specification's fallback
  # values (`{source}`, e.g. `{$var}`, `{|literal|}`, `{:fn}`).
  #
  # `bidi_isolation:` selects the bidi isolation strategy: `:default`
  # (the Default Bidi Strategy: LRI/RLI/FSI … PDI around placeholder
  # values the message direction requires) or `:none`. The message
  # direction comes from the locale's CLDR layout data
  # (`character_order`); the value direction from the function (numbers
  # are LTR, strings unknown unless `u:dir` says otherwise).
  module MF2
    class SyntaxError < Rhoella::Error; end

    # A well-formed message that violates the data model. `type` is the
    # specification's hyphenated error name ("duplicate-declaration",
    # "missing-fallback-variant", ...).
    class DataModelError < Rhoella::Error
      attr_reader :type

      def initialize(type, message = nil)
        @type = type
        super(message || "invalid message: #{type}")
      end
    end

    # A Message Function Error raised while formatting a resolved value
    # (the placeholder falls back to `{source}`).
    class FormatError < Rhoella::Error
      attr_reader :type

      def initialize(type, message)
        @type = type
        super(message)
      end
    end

    # One recoverable error emitted while selecting or formatting.
    Issue = Struct.new(:type, :message)

    CATCHALL = :catchall

    # ---- the data model (an AST close to the interchange model) --------

    Literal = Struct.new(:value, :quoted, keyword_init: true)
    VariableRef = Struct.new(:name, :key, keyword_init: true)
    Option = Struct.new(:name, :value, keyword_init: true)
    FunctionRef = Struct.new(:name, :options, keyword_init: true)
    Attribute = Struct.new(:name, :value, keyword_init: true)
    Expr = Struct.new(:operand, :function, :attributes, :source, keyword_init: true)
    Markup = Struct.new(:kind, :name, :options, :attributes, keyword_init: true)
    Declaration = Struct.new(:kind, :name, :key, :expr, keyword_init: true)
    Variant = Struct.new(:keys, :pattern, keyword_init: true)

    Message = Struct.new(:kind, :declarations, :pattern, :selectors, :variants, keyword_init: true) do
      def format(params = {}, locale: "en-US", functions: nil, errors: nil, bidi_isolation: :default)
        Evaluator.new(self, locale: locale, functions: functions, errors: errors,
                            bidi_isolation: bidi_isolation).format(params)
      end

      def format_parts(params = {}, locale: "en-US", functions: nil, errors: nil, bidi_isolation: :default)
        Evaluator.new(self, locale: locale, functions: functions, errors: errors,
                            bidi_isolation: bidi_isolation).format_parts(params)
      end
    end

    # ---- the name character classes (message.abnf) ----------------------

    # name-start = ALPHA / "+" / "_" / the Unicode ranges that exclude
    # Cc, whitespace, bidi controls, noncharacters and surrogates.
    NAME_START_RANGES = [
      [0x41, 0x5A], [0x61, 0x7A], [0x2B, 0x2B], [0x5F, 0x5F],
      [0xA1, 0x61B], [0x61D, 0x167F], [0x1681, 0x1FFF], [0x200B, 0x200D],
      [0x2010, 0x2027], [0x2030, 0x205E], [0x2060, 0x2065], [0x206A, 0x2FFF],
      [0x3001, 0xD7FF], [0xE000, 0xFDCF], [0xFDF0, 0xFFFD],
      [0x10000, 0x1FFFD], [0x20000, 0x2FFFD], [0x30000, 0x3FFFD],
      [0x40000, 0x4FFFD], [0x50000, 0x5FFFD], [0x60000, 0x6FFFD],
      [0x70000, 0x7FFFD], [0x80000, 0x8FFFD], [0x90000, 0x9FFFD],
      [0xA0000, 0xAFFFD], [0xB0000, 0xBFFFD], [0xC0000, 0xCFFFD],
      [0xD0000, 0xDFFFD], [0xE0000, 0xEFFFD], [0xF0000, 0xFFFFD],
      [0x100000, 0x10FFFD]
    ].map(&:freeze).freeze

    def self.char_class(ranges)
      ranges.map do |lo, hi|
        a = [lo].pack("U")
        if lo == hi
          Regexp.escape(a)
        else
          "#{Regexp.escape(a)}-#{Regexp.escape([hi].pack('U'))}"
        end
      end.join
    end

    NAME_START_CLASS = char_class(NAME_START_RANGES)
    NAME_START_RE = /\A[#{NAME_START_CLASS}]/
    NAME_CHAR_RE = /\A[#{NAME_START_CLASS}0-9\-.]/

    ESCAPES = ["\\", "{", "|", "}"].freeze
    WS_CHARS = [" ", "\t", "\r", "\n", "\u3000"].freeze
    # ALM, LRM, RLM, LRI, RLI, FSI, PDI (ABNF: bidi)
    BIDI_RE = /[\u061C\u200E\u200F\u2066-\u2069]/
    BIDI_CHARS = ["\u061C", "\u200E", "\u200F", "\u2066", "\u2067", "\u2068", "\u2069"].freeze

    # number-literal = ["-"] (%x30 / (%x31-39 *DIGIT)) ["." 1*DIGIT] [%i"e" ["-" / "+"] 1*DIGIT]
    NUMBER_LITERAL_RE = /\A-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?\z/
    DECIMAL_RE = /\A(-?)([0-9]+)(?:\.([0-9]+))?(?:[eE]([+-]?[0-9]+))?\z/

    module_function

    def parse(source)
      Parser.new(source).parse
    end

    def format(source, params = {}, locale: "en-US", functions: nil, errors: nil, bidi_isolation: :default)
      message = source.is_a?(Message) ? source : parse(source)
      message.format(params, locale: locale, functions: functions, errors: errors,
                            bidi_isolation: bidi_isolation)
    end

    def format_parts(source, params = {}, locale: "en-US", functions: nil, errors: nil, bidi_isolation: :default)
      message = source.is_a?(Message) ? source : parse(source)
      message.format_parts(params, locale: locale, functions: functions, errors: errors,
                                 bidi_isolation: bidi_isolation)
    end

    # Canonical equivalence key (UAX #15): canonically equivalent text
    # yields the same key. ASCII text is its own key. The main Ractor
    # lets String#unicode_normalize do the work; a non-main Ractor
    # cannot read the normalizer's pure-Ruby cache (rhoella/rhoella#301,
    # see Rhoella::Collation::NFD_DECOMPOSITIONS), so there the key is
    # the NFD form composed from the baked tables — equal NFD forms ARE
    # canonical equivalence.
    def canonical_key(str)
      s = str.to_s
      return s if s.ascii_only?

      if Ractor.current == Ractor.main
        s.unicode_normalize(:nfc)
      else
        nfd_key(s)
      end
    end

    def nfd_key(str)
      cps = []
      str.each_codepoint { |cp| decompose_codepoint(cps, cp) }
      canonical_order!(cps)
      cps.pack("U*")
    end

    def decompose_codepoint(out, cp)
      if cp.between?(0xAC00, 0xD7A3)
        index = cp - 0xAC00
        t = index % 28
        out << (0x1100 + index / 588) << (0x1161 + (index % 588) / 28)
        out << (0x11A7 + t) if t.positive?
      elsif (decomp = Rhoella::Collation::NFD_DECOMPOSITIONS[cp])
        out.concat(decomp)
      else
        out << cp
      end
    end

    # UAX #15 D109: a stable sort of each run of non-starters by their
    # canonical combining class.
    def canonical_order!(cps)
      ccc = Rhoella::Collation::CANONICAL_COMBINING_CLASSES
      i = 1
      while i < cps.length
        cls = ccc[cps[i]]
        if cls && cls.positive?
          j = i - 1
          while j >= 0
            prev = ccc[cps[j]]
            break if prev.nil? || prev.zero? || prev <= cls

            cps[j], cps[j + 1] = cps[j + 1], cps[j]
            j -= 1
          end
        end
        i += 1
      end
      cps
    end

    def number_literal?(str)
      NUMBER_LITERAL_RE.match?(str)
    end

    # A numeric operand as an exact Rational — the text must match the
    # number-literal production ("00", "1.", "+1" are literals, not
    # numbers, and are a Bad Operand for the number functions); nil
    # when it does not.
    # The number functions' supported range (rhoella/rhoella#444): the
    # plain expansion is bounded — at most 1,000 integer digits and a
    # scale of 1,000. Beyond it the operand is not a numeric value (the
    # bad-operand fallback path) instead of an unbounded expansion: a
    # literal like |22200846463E11031248| would otherwise materialise
    # 11 million digits and hang the formatter.
    MAX_PLAIN_DIGITS = 1000
    MAX_SCALE = 1000

    def parse_decimal(str)
      text = str.to_s
      return nil unless NUMBER_LITERAL_RE.match?(text)

      m = DECIMAL_RE.match(text)
      return nil unless m

      sign = m[1] == "-" ? -1 : 1
      int = m[2]
      frac = m[3] || ""
      exp = m[4] ? m[4].to_i : 0
      raw_digits = (int + frac).sub(/\A0+/, "")
      return Rational(0) if raw_digits.empty?

      core = raw_digits.sub(/0+\z/, "")
      scale = exp - frac.length + (raw_digits.length - core.length)
      return nil if scale < -MAX_SCALE || core.length + scale > MAX_PLAIN_DIGITS

      digits = core.to_i
      value = scale >= 0 ? Rational(digits) * (10**scale) : Rational(digits, 10**-scale)
      sign.negative? ? -value : value
    end

    def rational_from(raw)
      case raw
      when Integer then Rational(raw)
      when Rational then raw
      when Float then parse_decimal(raw.to_s)
      when String then parse_decimal(raw)
      end
    end

    # The fallback value's string representation for an expression
    # (Fallback Resolution): `|literal|` (escaped), `$var`, `:fn`.
    def fallback_source(expr)
      op = expr.operand
      if expr.function
        if op.nil?
          ":#{expr.function.name}"
        elsif op.is_a?(VariableRef)
          "$#{op.name}"
        else
          "|#{escape_literal(op.value)}|"
        end
      elsif op.is_a?(VariableRef)
        "$#{op.name}"
      else
        "|#{escape_literal(op.value)}|"
      end
    end

    def escape_literal(value)
      value.gsub(/[\\|]/) { |c| "\\#{c}" }
    end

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
      # the package (or its CLDR build) lacks the locale.
      def locale_data(locale)
        fmt = begin
          Rhoella.number_format(locale)
        rescue Rhoella::CldrError
          nil
        end
        fmt ||= Rhoella.number_format("en-US")
        patterns = (fmt && fmt["patterns"]) || {}
        symbols = (fmt && fmt["symbols"]) || {}
        {
          decimal: symbols["decimal"] || ".",
          group: symbols["group"] || ",",
          plus: symbols["plusSign"] || "+",
          minus: symbols["minusSign"] || "-",
          percent: symbols["percentSign"] || "%",
          decimal_pattern: patterns["decimal"] || "#,##0.###",
          percent_pattern: patterns["percent"] || "#,##0%",
          currency_pattern: patterns["currency"] || "¤#,##0.00",
          group_size: (fmt && fmt.dig("grouping", "primary")) || 3,
          min_grouping: (fmt && fmt["minimum_grouping_digits"]).to_i.positive? ? fmt["minimum_grouping_digits"].to_i : 1,
          locale: locale
        }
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
          pieces << [:integer, chunk]
        end
        return if frac_str.empty?

        pieces << [:decimal, data[:decimal]]
        pieces << [:fraction, frac_str]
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

      def round_significant(mag, max_sig, min_sig, mode, negative)
        return ["0", ""] if mag.zero?

        e = exponent_of(mag)
        scale = max_sig - 1 - e
        scaled = scale >= 0 ? mag * (10**scale) : mag / (10**-scale)
        n = round_rational(scaled, mode, negative)
        if n >= 10**max_sig
          n /= 10
          e += 1
        end
        digits = n.to_s
        digits = digits.ljust(min_sig, "0") if digits.length < min_sig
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
    end

    module DateFormat
      module_function

      # The fields the date functions allow, per kind (spec
      # functions/datetime.md): fields / dateFields, length /
      # dateLength, precision / timePrecision.
      FIELDS = %w[weekday day-weekday month-day month-day-weekday year-month-day
                  year-month-day-weekday].freeze
      LENGTHS = %w[long medium short].freeze
      PRECISIONS = %w[hour minute second].freeze
      TIME_ZONE_STYLES = %w[long short].freeze

      DATE_SKELETONS = {
        "weekday" => { "short" => "E", "medium" => "E", "long" => "EEEE" },
        "day-weekday" => { "short" => "Ed", "medium" => "Ed", "long" => "EEEEd" },
        "month-day" => { "short" => "Md", "medium" => "MMMd", "long" => "MMMMd" },
        "month-day-weekday" => { "short" => "MEd", "medium" => "MMMEd", "long" => "MMMMd" },
        "year-month-day" => { "short" => "yMd", "medium" => "yMMMd", "long" => "yMMMMd" },
        "year-month-day-weekday" => { "short" => "yMEd", "medium" => "yMMMEd", "long" => "yMMMMEEEEd" }
      }.freeze

      def format(components, kind, options, locale)
        symbols = calendar_symbols(locale)
        date = case kind
               when :time then format_time(components, options, locale, symbols)
               when :datetime
                 separator = Rhoella.date_pattern(locale, kind: "datetime", format: date_length(options)) ||
                             "{1}, {0}"
                 d = render(date_pattern(locale, options, symbols), components, symbols)
                 t = format_time(components, options, locale, symbols)
                 separator.gsub("{1}", d).gsub("{0}", t)
               else
                 render(date_pattern(locale, options, symbols), components, symbols)
               end
        date
      end

      def date_length(options)
        len = options[:date_length] || "medium"
        LENGTHS.include?(len) ? len : "medium"
      end

      def date_pattern(locale, options, symbols)
        fields = options[:date_fields] || "year-month-day"
        length = date_length(options)
        skeleton = DATE_SKELETONS.dig(fields, length)
        pattern = skeleton && Rhoella.date_skeleton(locale, skeleton)
        pattern ||= Rhoella.date_pattern(locale, kind: "date", format: length)
        pattern ||= DATE_SKELETONS["year-month-day"][length] || "yMMMd"
        pattern
      end

      def format_time(components, options, locale, symbols)
        precision = options[:time_precision] || "minute"
        precision = "minute" unless PRECISIONS.include?(precision)
        hour12 = options[:hour12]
        skeleton =
          case precision
          when "hour" then hour12 == false ? "H" : "h"
          when "second" then hour12 == false ? "Hms" : "hms"
          else hour12 == false ? "Hm" : "hm"
          end
        pattern = Rhoella.date_skeleton(locale, skeleton)
        pattern ||= Rhoella.date_pattern(locale, kind: "time", format: "medium") || "h:mm a"
        render(pattern, components, symbols)
      end

      def calendar_symbols(locale)
        Rhoella.calendar_symbols(locale) || Rhoella.calendar_symbols("en-US") || {}
      end

      def render(pattern, c, symbols)
        out = +""
        i = 0
        while i < pattern.length
          ch = pattern[i]
          if ch == "'"
            if pattern[i + 1] == "'"
              out << "'"
              i += 2
            else
              j = pattern.index("'", i + 1) || pattern.length
              out << pattern[(i + 1)...j]
              i = j + 1
            end
          elsif ch =~ /[A-Za-z]/
            j = i
            j += 1 while j < pattern.length && pattern[j] == ch
            out << field(ch, j - i, c, symbols)
            i = j
          else
            out << ch
            i += 1
          end
        end
        out
      end

      def field(letter, count, c, symbols)
        case letter
        when "y"
          year = c[:y].to_i
          count == 2 ? pad("%02d", year % 100) : year.to_s
        when "M"
          month_name(symbols, c[:mo].to_i, count) || (count <= 2 ? pad("%0#{count}d", c[:mo]) : c[:mo].to_s)
        when "d"
          count >= 2 ? pad("%02d", c[:d]) : c[:d].to_s
        when "E", "e", "c"
          weekday_name(symbols, c, count >= 4 ? "wide" : "abbreviated")
        when "H"
          pad("%0#{count}d", c[:h])
        when "h"
          hour = c[:h] % 12
          hour = 12 if hour.zero?
          pad("%0#{count}d", hour)
        when "m"
          pad("%0#{count}d", c[:mi])
        when "s"
          pad("%0#{count}d", c[:s])
        when "a"
          day_period(symbols, c[:h])
        when "G"
          era = symbols["eras"] || {}
          (count >= 4 ? era["wide"] : era["abbreviated"] || {})[c[:y].to_i.negative? ? "0" : "1"].to_s
        when "Q", "q"
          quarter = ((c[:mo] - 1) / 3) + 1
          count <= 2 ? quarter.to_s : ((symbols["quarters"] || {})["abbreviated"] || {})[quarter.to_s].to_s
        else
          ""
        end
      end

      # Kernel#format under a name that does not shadow the module
      # function.
      def pad(template, value)
        ::Kernel.format(template, value)
      end

      def month_name(symbols, month, count)
        return nil if count <= 2

        table = (symbols["months"] || {})["format"] || {}
        key = count >= 4 ? "wide" : "abbreviated"
        (table[key] || {})[month.to_s] || (table["wide"] || {})[month.to_s]
      end

      def weekday_name(symbols, c, width)
        wday = Time.utc(c[:y].to_i, c[:mo].to_i, c[:d].to_i).wday
        name = %w[sun mon tue wed thu fri sat][wday]
        ((symbols["days"] || {})["format"] || {}).fetch(width, {})[name].to_s
      end

      def day_period(symbols, hour)
        periods = ((symbols["dayPeriods"] || {})["format"] || {})
        table = periods["wide"] || periods["abbreviated"] || {}
        table[hour < 12 ? "am" : "pm"].to_s
      end
    end

    # ---- resolved values -------------------------------------------------

    # The base of every resolved value: the formatted string, the
    # directionality the Default Bidi Strategy reads, and the selection
    # operations Match / BetterThan.
    class Value
      attr_accessor :id, :dir_option

      def initialize(id: nil, dir_option: nil)
        @id = id
        @dir_option = dir_option
      end

      def type
        :value
      end

      def unwrap
        nil
      end

      def to_s(_locale = nil)
        ""
      end

      # :ltr, :rtl or :unknown — the directionality of the formatted
      # string (never introspected from the text: by the function).
      def direction
        :unknown
      end

      def effective_direction
        case @dir_option
        when :ltr then :ltr
        when :rtl then :rtl
        when :auto then :unknown
        else direction
        end
      end

      def isolate?
        !@dir_option.nil? && @dir_option != :inherit
      end

      def selectable?
        false
      end

      def match?(_key, _ev)
        false
      end

      def better_than?(_k1, _k2, _ev)
        false
      end

      def parts(_locale = nil)
        [{ "type" => type.to_s }]
      end
    end

    # A failed resolution: formats as `{source}`.
    class FallbackValue < Value
      attr_reader :source

      def initialize(source)
        super()
        @source = source
      end

      def type
        :fallback
      end

      def to_s(_locale = nil)
        "{#{@source}}"
      end

      def parts(_locale = nil)
        [{ "type" => "fallback", "source" => @source }]
      end
    end

    # A string (a literal, a `:string` result, a plain string input).
    class StringValue < Value
      attr_reader :value, :locale

      def initialize(value, locale: nil, id: nil, dir_option: nil)
        super(id: id, dir_option: dir_option)
        @value = value
        @locale = locale
      end

      def type
        :string
      end

      def unwrap
        @value
      end

      def to_s(_locale = nil)
        @value
      end

      def selectable?
        true
      end

      def match?(key, _ev)
        key == Rhoella::MF2.canonical_key(@value)
      end

      def parts(locale = nil)
        part = { "type" => "string", "value" => @value, "locale" => @locale || locale }
        part["dir"] = @dir_option.to_s if @dir_option && @dir_option != :inherit
        part["id"] = @id if @id
        [part]
      end
    end

    # A number: `:number`, `:integer`, `:percent`, `:offset` and
    # `:currency` all resolve to one of these (the style lives in the
    # resolved options).
    class NumberValue < Value
      KEYWORDS = %w[zero one two few many other].freeze

      attr_reader :value, :options, :select_mode, :select_explicit, :locale

      def initialize(value, options:, select_mode: nil, select_explicit: false, locale: nil,
                     id: nil, dir_option: nil)
        super(id: id, dir_option: dir_option)
        @value = value
        @options = options
        @select_mode = select_mode
        @select_explicit = select_explicit
        @locale = locale
      end

      def type
        :number
      end

      def unwrap
        @value
      end

      def direction
        :ltr
      end

      def selectable?
        !@select_mode.nil?
      end

      # The numeric value as displayed and selected (:percent multiplies
      # by 100 at the start of formatting and selection).
      def display_value
        @options[:style] == :percent ? @value * 100 : @value
      end

      def to_s(locale = nil)
        NumberFormat.format(@value, @options, locale || @locale || "en-US")
      end

      def match?(key, ev)
        if Rhoella::MF2.number_literal?(key)
          key == exact_serialization
        elsif KEYWORDS.include?(key)
          key == keyword(ev.locale)
        else
          ev.emit("bad-variant-key", "key #{key.inspect} is not a valid key for a number selector")
          false
        end
      end

      def better_than?(k1, k2, _ev)
        Rhoella::MF2.number_literal?(k1) && !Rhoella::MF2.number_literal?(k2)
      end

      def parts(locale = nil)
        loc = locale || @locale || "en-US"
        [{ "type" => "number", "locale" => loc, "parts" => NumberFormat.parts(@value, @options, loc) }]
      end

      private

      def exact_serialization
        v = display_value
        if v.denominator == 1 && @options[:minimum_fraction_digits].nil? &&
           @options[:minimum_integer_digits].nil? && @options[:minimum_significant_digits].nil? &&
           @options[:maximum_significant_digits].nil?
          return v.to_i.to_s
        end
        int_str, frac_str = NumberFormat.plain_digits(v, @options, @locale || "en-US")
        text = frac_str.empty? ? int_str : "#{int_str}.#{frac_str}"
        v.negative? ? "-#{text}" : text
      end

      def keyword(locale)
        return nil if @select_mode.nil? || @select_mode == :exact

        type = @select_mode == :ordinal ? :ordinal : :cardinal
        int_str, frac_str = NumberFormat.plain_digits(display_value, @options, locale)
        operand = frac_str.empty? ? int_str : "#{int_str}.#{frac_str}"
        Rhoella.plural_category(operand, locale, type)
      end
    end

    # A date/time value from `:date`, `:time` or `:datetime`.
    class DateValue < Value
      attr_reader :components, :kind, :options

      def initialize(components, kind:, options:, locale: nil)
        super()
        @components = components
        @kind = kind
        @options = options
        @locale = locale
      end

      def type
        :datetime
      end

      def unwrap
        @components
      end

      def to_s(locale = nil)
        DateFormat.format(@components, @kind, @options, locale || @locale || "en-US")
      end

      def parts(locale = nil)
        [{ "type" => "datetime", "value" => to_s(locale), "locale" => locale || @locale }]
      end
    end

    # Any other input (a boolean, an arbitrary Ruby object).
    class UnknownValue < Value
      attr_reader :value, :source

      def initialize(value, source: nil)
        super()
        @value = value
        @source = source
      end

      def type
        :unknown
      end

      def unwrap
        @value
      end

      def to_s(_locale = nil)
        @value.to_s
      end
    end

    # A resolved option value: the unwrapped value plus whether it was
    # set by a literal (several functions require literal option values).
    ResolvedOption = Struct.new(:value, :literal) do
      def literal?
        literal
      end
    end

    # The per-expression context handed to a function handler.
    class FunctionContext
      attr_reader :evaluator, :source, :expr

      def initialize(evaluator, source, expr)
        @evaluator = evaluator
        @source = source
        @expr = expr
      end

      def locale
        @evaluator.locale
      end

      def emit(type, message)
        @evaluator.emit(type, message)
      end

      def fallback
        FallbackValue.new(@source)
      end
    end

    # The default registry functions (spec functions/number.md,
    # string.md, datetime.md) plus rhoella's `:spellout` / `:ordinal`.
    module Builtins
      NAMES = %w[string number integer percent offset currency date time datetime
                 spellout ordinal].freeze

      DIGIT_OPTIONS = {
        "minimumIntegerDigits" => :minimum_integer_digits,
        "minimumFractionDigits" => :minimum_fraction_digits,
        "maximumFractionDigits" => :maximum_fraction_digits,
        "minimumSignificantDigits" => :minimum_significant_digits,
        "maximumSignificantDigits" => :maximum_significant_digits
      }.freeze

      ENUM_OPTIONS = {
        "signDisplay" => [:sign_display, {
          "auto" => :auto, "always" => :always, "exceptZero" => :except_zero,
          "negative" => :negative, "never" => :never
        }.freeze],
        "useGrouping" => [:use_grouping, {
          "auto" => :auto, "always" => :always, "never" => :never, "min2" => :min2,
          "true" => :always, "false" => :never
        }.freeze],
        "trailingZeroDisplay" => [:trailing_zero_display, {
          "auto" => :auto, "stripIfInteger" => :strip_if_integer
        }.freeze],
        "roundingPriority" => [:rounding_priority, {
          "auto" => :auto, "morePrecision" => :more_precision, "lessPrecision" => :less_precision
        }.freeze],
        "roundingMode" => [:rounding_mode, NumberFormat::ROUNDING_MODES],
        "currencySign" => [:currency_sign, { "standard" => :standard, "accounting" => :accounting }.freeze],
        "currencyDisplay" => [:currency_display, {
          "symbol" => :symbol, "narrowSymbol" => :narrow_symbol, "name" => :name,
          "code" => :code, "never" => :never
        }.freeze]
      }.freeze

      module_function

      def resolve(name, operand, options, ctx)
        case name
        when "string" then resolve_string(operand, options, ctx)
        when "number" then resolve_number(operand, options, ctx, :number)
        when "integer" then resolve_number(operand, options, ctx, :integer)
        when "percent" then resolve_number(operand, options, ctx, :percent)
        when "offset" then resolve_offset(operand, options, ctx)
        when "currency" then resolve_currency(operand, options, ctx)
        when "date" then resolve_date(operand, options, ctx, :date)
        when "time" then resolve_date(operand, options, ctx, :time)
        when "datetime" then resolve_date(operand, options, ctx, :datetime)
        when "spellout" then resolve_spellout(operand, ctx, :spellout)
        when "ordinal" then resolve_spellout(operand, ctx, :ordinal)
        end
      end

      # -- helpers -----------------------------------------------------

      def digit_size(value)
        case value
        when Integer
          value.negative? ? nil : value
        when Rational
          value.denominator == 1 && !value.negative? ? value.to_i : nil
        when String
          value.match?(/\A(?:0|[1-9][0-9]?)\z/) ? value.to_i : nil
        end
      end

      def integer_value(value)
        case value
        when Integer then value
        when Rational then value.denominator == 1 ? value.to_i : nil
        when String then value.match?(/\A[0-9]+\z/) ? value.to_i : nil
        end
      end

      def numeric_operand(operand, ctx)
        case operand
        when nil
          ctx.emit("bad-operand", "a numeric operand is required")
          nil
        when NumberValue
          operand.unwrap
        when StringValue
          v = Rhoella::MF2.parse_decimal(operand.value)
          ctx.emit("bad-operand", "#{operand.value.inspect} is not a numeric value") unless v
          v
        when UnknownValue
          raw = operand.unwrap
          v = raw.is_a?(Numeric) ? Rhoella::MF2.rational_from(raw) : nil
          ctx.emit("bad-operand", "a numeric operand is required") unless v
          v
        else
          ctx.emit("bad-operand", "a numeric operand is required")
          nil
        end
      end

      def normalize_number_options(options, ctx)
        out = {}
        options.each do |name, ropt|
          if (entry = ENUM_OPTIONS[name])
            key, map = entry
            sym = map[ropt.value.to_s]
            if sym
              out[key] = sym
            else
              ctx.emit("bad-option", "invalid value #{ropt.value.inspect} for the #{name} option")
            end
          elsif (key = DIGIT_OPTIONS[name])
            n = digit_size(ropt.value)
            if n
              out[key] = n
            else
              ctx.emit("bad-option", "invalid value #{ropt.value.inspect} for the #{name} option")
            end
          elsif name == "roundingIncrement"
            n = integer_value(ropt.value)
            if n && NumberFormat::ROUNDING_INCREMENTS.include?(n)
              out[:rounding_increment] = n
            else
              ctx.emit("bad-option", "invalid value #{ropt.value.inspect} for the roundingIncrement option")
            end
          end
        end
        out
      end

      # The operand's resolved formatting options, minus the names the
      # called function discards (spec: :integer discards the fraction
      # and minimum-significant options, :percent the integer-digit and
      # increment options).
      def operand_number_options(operand, kind)
        return {} unless operand.is_a?(NumberValue)

        opts = operand.options.dup
        opts.delete(:style)
        case kind
        when :integer
          opts.delete(:minimum_fraction_digits)
          opts.delete(:maximum_fraction_digits)
          opts.delete(:minimum_significant_digits)
        when :percent
          opts.delete(:minimum_integer_digits)
          opts.delete(:rounding_increment)
        end
        opts
      end

      # -- :string -----------------------------------------------------

      def resolve_string(operand, _options, ctx)
        case operand
        when nil
          ctx.emit("bad-operand", ":string requires an operand")
          ctx.fallback
        when FallbackValue
          StringValue.new("", locale: ctx.locale)
        when StringValue
          StringValue.new(operand.value, locale: ctx.locale)
        when NumberValue
          r = operand.unwrap
          text = r.denominator == 1 ? r.to_i.to_s : r.to_f.to_s
          StringValue.new(text, locale: ctx.locale)
        when DateValue
          StringValue.new(operand.to_s(ctx.locale), locale: ctx.locale)
        else
          StringValue.new(operand.unwrap.to_s, locale: ctx.locale)
        end
      end

      # -- :number / :integer / :percent -------------------------------

      def resolve_number(operand, options, ctx, kind)
        num = numeric_operand(operand, ctx)
        return ctx.fallback if num.nil?

        operand_value = operand.is_a?(NumberValue) ? operand : nil
        selectable = true
        select_mode = :plural
        select_explicit = false

        if kind != :percent && (select_opt = options["select"])
          if !select_opt.literal
            ctx.emit("bad-option", "the select option must be set by a literal")
            selectable = false
          else
            case select_opt.value.to_s
            when "plural" then select_mode = :plural
            when "ordinal" then select_mode = :ordinal
            when "exact" then select_mode = :exact
            else
              ctx.emit("bad-option", "invalid select option #{select_opt.value.inspect}")
              selectable = false
            end
            select_explicit = true
          end
        end

        if operand_value && operand_value.select_explicit
          ctx.emit("bad-option", "the select option cannot come from the operand")
          selectable = false
        end

        merged = operand_number_options(operand_value, kind)
        merged.merge!(normalize_number_options(options, ctx))
        merged[:style] = :percent if kind == :percent

        value = num
        if kind == :integer
          merged[:style] = :decimal
          merged[:maximum_fraction_digits] = 0
          merged[:minimum_fraction_digits] = 0
          value = NumberFormat.round_value(num, merged, ctx.locale)
        end

        NumberValue.new(value, options: merged,
                               select_mode: selectable ? select_mode : nil,
                               select_explicit: select_explicit && selectable,
                               locale: ctx.locale)
      end

      # -- :offset -----------------------------------------------------

      def resolve_offset(operand, options, ctx)
        num = numeric_operand(operand, ctx)
        return ctx.fallback if num.nil?

        add = options["add"]
        sub = options["subtract"]
        if add.nil? && sub.nil?
          ctx.emit("bad-option", ":offset requires exactly one of add or subtract")
          return ctx.fallback
        end
        if add && sub
          ctx.emit("bad-option", ":offset accepts only one of add or subtract")
          return ctx.fallback
        end
        choice = add || sub
        n = digit_size(choice.value)
        if n.nil?
          ctx.emit("bad-option", "invalid offset #{choice.value.inspect}")
          return ctx.fallback
        end

        value = add ? num + n : num - n
        merged = operand_number_options(operand, :offset)
        NumberValue.new(value, options: merged, select_mode: :plural, select_explicit: false,
                               locale: ctx.locale)
      end

      # -- :currency ---------------------------------------------------

      def resolve_currency(operand, options, ctx)
        currency = nil
        if (cur_opt = options["currency"])
          raw = cur_opt.value
          if raw.is_a?(String) && raw.match?(/\A[A-Za-z]{3}\z/)
            currency = raw.upcase
          else
            ctx.emit("bad-option", "invalid currency #{raw.inspect}")
            return ctx.fallback
          end
        end

        if operand.is_a?(NumberValue) && operand.options[:style] == :currency && operand.options[:currency]
          if currency
            ctx.emit("bad-option", "the currency option cannot override the operand's currency")
            return ctx.fallback
          end
          currency = operand.options[:currency]
          num = operand.unwrap
        else
          num = numeric_operand(operand, ctx)
          return ctx.fallback if num.nil?

          if currency.nil?
            ctx.emit("bad-operand", "a numeric operand needs the currency option")
            return ctx.fallback
          end
        end

        merged = operand_number_options(operand, :currency)
        merged.delete(:currency)
        merged.merge!(normalize_number_options(options, ctx))

        digits = nil
        if (fd = options["fractionDigits"])
          if fd.value.to_s == "auto"
            digits = NumberFormat.currency_digits(currency)
          else
            n = digit_size(fd.value)
            if n
              digits = n
            else
              ctx.emit("bad-option", "invalid fractionDigits #{fd.value.inspect}")
              digits = NumberFormat.currency_digits(currency)
            end
          end
        else
          digits = NumberFormat.currency_digits(currency)
        end
        merged[:minimum_fraction_digits] = digits
        merged[:maximum_fraction_digits] = digits
        merged[:style] = :currency
        merged[:currency] = currency

        NumberValue.new(num, options: merged, select_mode: nil, select_explicit: false,
                             locale: ctx.locale)
      end

      # -- :date / :time / :datetime -----------------------------------

      DATE_LITERAL_OPTIONS = {
        "fields" => [:date_fields, DateFormat::FIELDS],
        "dateFields" => [:date_fields, DateFormat::FIELDS],
        "length" => [:date_length, DateFormat::LENGTHS],
        "dateLength" => [:date_length, DateFormat::LENGTHS],
        "precision" => [:time_precision, DateFormat::PRECISIONS],
        "timePrecision" => [:time_precision, DateFormat::PRECISIONS],
        "timeZoneStyle" => [:time_zone_style, DateFormat::TIME_ZONE_STYLES]
      }.freeze

      ISO_DATE_RE = /\A(?!0000)[0-9]{4}-(?:0[1-9]|1[0-2])-(?:0[1-9]|[12][0-9]|3[01])(?:T(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9](?:\.[0-9]{1,3})?(?:Z|[+-](?:(?:0[0-9]|1[0-3]):[0-5][0-9]|14:00))?)?\z/

      def resolve_date(operand, options, ctx, kind)
        components, inherited = date_operand(operand, ctx)
        return ctx.fallback if components.nil?

        opts = inherited ? inherited.dup : {}
        date_options_into(kind, options, ctx, opts)
        DateValue.new(components, kind: kind, options: opts, locale: ctx.locale)
      end

      def date_operand(operand, ctx)
        case operand
        when DateValue
          [operand.components, operand.options]
        when StringValue
          c = parse_iso_date(operand.value)
          unless c
            ctx.emit("bad-operand", "#{operand.value.inspect} is not a date/time literal")
            return [nil, nil]
          end
          [c, nil]
        when UnknownValue
          c = date_components_from(operand.unwrap)
          unless c
            ctx.emit("bad-operand", "an operand that is not a date/time value")
            return [nil, nil]
          end
          [c, nil]
        else
          ctx.emit("bad-operand", "a date/time operand is required")
          [nil, nil]
        end
      end

      def parse_iso_date(str)
        m = ISO_DATE_RE.match(str)
        return nil unless m

        s = str
        {
          y: s[0, 4].to_i, mo: s[5, 2].to_i, d: s[8, 2].to_i,
          h: s[11, 2] ? s[11, 2].to_i : 0,
          mi: s[14, 2] ? s[14, 2].to_i : 0,
          s: s[17, 2] ? s[17, 2].to_i : 0
        }
      end

      def date_components_from(raw)
        return nil unless defined?(::Date) && (raw.is_a?(::Date) || raw.is_a?(::Time))

        t = raw
        { y: t.year, mo: t.month || t.mon, d: t.day || t.mday,
          h: t.respond_to?(:hour) ? t.hour : 0, mi: t.respond_to?(:min) ? t.min : 0,
          s: t.respond_to?(:sec) ? t.sec : 0 }
      end

      def date_options_into(kind, options, ctx, opts)
        allowed =
          case kind
          when :date then %w[fields length timeZone calendar]
          when :time then %w[precision timeZoneStyle hour12 timeZone calendar]
          else %w[dateFields dateLength timePrecision timeZoneStyle hour12 timeZone calendar]
          end
        options.each do |name, ropt|
          next unless allowed.include?(name)

          case name
          when "timeZone"
            opts[:time_zone] = ropt.value.to_s if ropt.value.is_a?(String)
          when "calendar"
            opts[:calendar] = ropt.value.to_s if ropt.value.is_a?(String)
          when "hour12"
            v = ropt.value
            b = v == true || v.to_s == "true" ? true : (v == false || v.to_s == "false" ? false : nil)
            if b.nil?
              ctx.emit("bad-option", "invalid hour12 #{v.inspect}")
            else
              opts[:hour12] = b
            end
          else
            key, valid = DATE_LITERAL_OPTIONS[name]
            if !ropt.literal
              ctx.emit("bad-option", "the #{name} option must be set by a literal")
            elsif !valid.include?(ropt.value.to_s)
              ctx.emit("bad-option", "invalid #{name} option #{ropt.value.inspect}")
            else
              opts[key] = ropt.value.to_s
            end
          end
        end
      end

      # -- :spellout / :ordinal (rhoella's RBNF functions) --------------

      def resolve_spellout(operand, ctx, kind)
        num = numeric_operand(operand, ctx)
        return ctx.fallback if num.nil?

        unless num.denominator == 1
          ctx.emit("bad-operand", ":#{kind} expects an integer operand")
          return ctx.fallback
        end
        begin
          text = kind == :spellout ? Rhoella.spellout(num.to_i, locale: ctx.locale) : Rhoella.ordinal(num.to_i, locale: ctx.locale)
        rescue Rhoella::FunctionError, Rhoella::CldrError => e
          ctx.emit("bad-operand", e.message)
          return ctx.fallback
        end
        StringValue.new(text, locale: ctx.locale)
      end
    end

    # The evaluator: pattern selection, expression resolution over the
    # declarations and the input mapping, and formatting (string or
    # parts) with the Default Bidi Strategy.
    class Evaluator
      attr_reader :locale, :errors, :bidi_isolation

      def initialize(message, locale:, functions:, errors:, bidi_isolation:)
        @message = message
        loc = locale.to_s
        @locale = loc.empty? ? "en-US" : loc
        @host_functions = functions
        @errors = errors
        @bidi_isolation = bidi_isolation == :none ? :none : :default
        @params = {}
        @declarations = {}
        @memo = {}
        @msgdir = nil
        message.declarations.each { |d| @declarations[d.key] = d }
      end

      def emit(type, message)
        @errors << Issue.new(type, message) if @errors
        nil
      end

      def format(params = {})
        setup_params(params)
        out = +""
        @msgdir = message_direction if @bidi_isolation != :none
        select_pattern.each do |element|
          if element[0] == :text
            out << element[1]
          else
            placeholder = element[1]
            if placeholder.is_a?(Markup)
              markup_part(placeholder)
            else
              out << format_placeholder(placeholder)
            end
          end
        end
        out
      end

      def format_parts(params = {})
        setup_params(params)
        out = []
        @msgdir = message_direction if @bidi_isolation != :none
        select_pattern.each do |element|
          if element[0] == :text
            out << { "type" => "text", "value" => element[1] }
            next
          end
          placeholder = element[1]
          if placeholder.is_a?(Markup)
            out << markup_part(placeholder)
            next
          end
          value = resolve_expression(placeholder)
          begin
            value_parts = value.parts(@locale)
          rescue FormatError => e
            emit(e.type, e.message)
            value = FallbackValue.new(Rhoella::MF2.fallback_source(placeholder))
            value_parts = value.parts(@locale)
          end
          if (iso = isolation_for(value))
            out << { "type" => "bidiIsolation", "value" => iso[0] }
            out.concat(value_parts)
            out << { "type" => "bidiIsolation", "value" => iso[1] }
          else
            out.concat(value_parts)
          end
        end
        out
      end

      # ----------------------------------------------------------------

      private

      def setup_params(params)
        params.each { |k, v| @params[Rhoella::MF2.canonical_key(k.to_s)] = v }
      end

      # ---- selection --------------------------------------------------

      def select_pattern
        return @message.pattern if @message.kind == :message

        selectors = @message.selectors.map do |sel|
          value = resolve_variable(sel)
          if value.selectable?
            value
          else
            emit("bad-selector", "selector $#{sel.name} cannot be used for selection")
            nil
          end
        end

        best = nil
        @message.variants.each do |variant|
          next unless selectors_match?(selectors, variant.keys)

          best = variant if best.nil? || selectors_compare?(selectors, variant.keys, best.keys)
        end
        best.pattern
      end

      def normalize_key(key)
        Rhoella::MF2.canonical_key(key)
      end

      def selectors_match?(selectors, keys)
        keys.each_with_index do |key, i|
          next if key == CATCHALL

          sel = selectors[i]
          return false if sel.nil?
          return false unless sel.match?(normalize_key(key), self)
        end
        true
      end

      def selectors_compare?(selectors, keys1, keys2)
        keys1.each_with_index do |key1, i|
          key2 = keys2[i]
          star1 = key1 == CATCHALL
          star2 = key2 == CATCHALL
          if star1 && !star2
            return false
          elsif !star1 && star2
            return true
          elsif star1
            next
          end

          k1 = normalize_key(key1)
          k2 = normalize_key(key2)
          next if k1 == k2

          sel = selectors[i]
          return sel ? sel.better_than?(k1, k2, self) : false
        end
        false
      end

      # ---- resolution -------------------------------------------------

      def resolve_expression(expr)
        if expr.function
          operand = expr.operand.nil? ? nil : resolve_operand(expr.operand)
          return resolve_function(expr, operand)
        end
        if expr.operand.is_a?(VariableRef)
          resolve_variable(expr.operand)
        else
          StringValue.new(expr.operand.value)
        end
      end

      def resolve_operand(operand)
        if operand.is_a?(VariableRef)
          resolve_variable(operand)
        else
          StringValue.new(operand.value)
        end
      end

      def resolve_variable(ref)
        key = ref.key
        value = @memo[key] ||= if @declarations.key?(key)
                                 resolve_declaration(@declarations[key])
                               else
                                 raw = @params.fetch(key, :__missing__)
                                 if raw.equal?(:__missing__)
                                   emit("unresolved-variable", "variable $#{ref.name} is not available")
                                   FallbackValue.new("$#{ref.name}")
                                 else
                                   external_value(ref.name, raw)
                                 end
                               end
        # A variable whose resolved value is a fallback renders as the
        # variable's own fallback source ($name), not the declaration's.
        value.is_a?(FallbackValue) ? FallbackValue.new("$#{ref.name}") : value
      end

      def resolve_declaration(decl)
        if decl.kind == :input
          raw = @params.fetch(decl.key, :__missing__)
          operand = if raw.equal?(:__missing__)
                      emit("unresolved-variable", "variable $#{decl.name} is not available")
                      FallbackValue.new("$#{decl.name}")
                    else
                      external_value(decl.name, raw)
                    end
          decl.expr.function ? resolve_function(decl.expr, operand) : operand
        else
          resolve_expression(decl.expr)
        end
      end

      def external_value(_name, raw)
        case raw
        when String then StringValue.new(raw)
        when Integer, Float, Rational
          value = raw.is_a?(Float) ? Rhoella::MF2.parse_decimal(raw.to_s) : Rational(raw)
          NumberValue.new(value, options: { style: :decimal }, select_mode: :plural,
                                 select_explicit: false, locale: @locale)
        when true, false then UnknownValue.new(raw)
        else
          if defined?(::Date) && (raw.is_a?(::Date) || raw.is_a?(::Time)) &&
             !raw.is_a?(String)
            comps = date_components(raw)
            if comps
              return DateValue.new(comps, kind: :datetime, options: {}, locale: @locale)
            end
          end
          UnknownValue.new(raw)
        end
      end

      def date_components(raw)
        return nil unless defined?(::Date) && (raw.is_a?(::Date) || raw.is_a?(::Time))

        { y: raw.year, mo: raw.month || raw.mon, d: raw.day || raw.mday,
          h: raw.respond_to?(:hour) ? raw.hour : 0, mi: raw.respond_to?(:min) ? raw.min : 0,
          s: raw.respond_to?(:sec) ? raw.sec : 0 }
      end

      def find_function(name)
        if @host_functions
          return @host_functions[name] if @host_functions.key?(name)

          return @host_functions[name.to_sym] if @host_functions.key?(name.to_sym)
        end
        :builtin if Builtins::NAMES.include?(name)
      end

      def resolve_function(expr, operand)
        fn = expr.function
        source = Rhoella::MF2.fallback_source(expr)
        handler = find_function(fn.name)

        # :string accepts any input: an unresolved operand is the empty
        # string there, with no Bad Operand (the suite's :string contract).
        if operand.is_a?(FallbackValue) && !(handler == :builtin && fn.name == "string")
          if handler.nil?
            emit("unknown-function", "unknown function :#{fn.name}")
          else
            emit("bad-operand", "the operand of :#{fn.name} is unresolved")
          end
          return FallbackValue.new(source)
        end

        if handler.nil?
          emit("unknown-function", "unknown function :#{fn.name}")
          return FallbackValue.new(source)
        end

        ctx = FunctionContext.new(self, source, expr)
        options = resolve_options(fn.options)
        dir_option, id = extract_u_options(options, ctx, markup: false)

        result = invoke(fn.name, handler, operand, options, ctx)
        apply_u_options(result, dir_option, id)
        result
      end

      def resolve_options(option_list)
        result = {}
        option_list.each do |opt|
          if opt.value.is_a?(Literal)
            result[opt.name] = ResolvedOption.new(opt.value.value, true)
          else
            v = resolve_variable(opt.value)
            if v.is_a?(FallbackValue)
              emit("bad-option", "the #{(opt.name)} option is unresolved")
              next
            end
            result[opt.name] = ResolvedOption.new(v.unwrap, false)
          end
        end
        result
      end

      # u:dir and u:id: process (and remove) them from the resolved
      # options before a function handler sees the mapping.
      def extract_u_options(options, ctx, markup:)
        dir_option = nil
        id = nil
        options.keys.each do |name|
          next unless name.start_with?("u:")

          ropt = options.delete(name)
          case name
          when "u:dir"
            if markup
              emit("bad-option", "u:dir is not allowed on markup")
              next
            end
            v = ropt.value
            sym = case v
                  when "ltr" then :ltr
                  when "rtl" then :rtl
                  when "auto" then :auto
                  when "inherit" then :inherit
                  end
            if sym
              dir_option = sym
            else
              emit("bad-option", "invalid u:dir value #{v.inspect}")
            end
          when "u:id"
            if ropt.value.is_a?(String)
              id = ropt.value
            else
              emit("bad-option", "invalid u:id value #{ropt.value.inspect}")
            end
          end
        end
        [dir_option, id]
      end

      def apply_u_options(value, dir_option, id)
        value.dir_option = dir_option if dir_option
        value.id = id if id
        value
      end

      def invoke(name, handler, operand, options, ctx)
        if handler == :builtin
          Builtins.resolve(name, operand, options, ctx)
        elsif handler.respond_to?(:resolve)
          handler.resolve(operand, options, ctx)
        else
          call_host_function(handler, operand, options, ctx)
        end
      rescue Rhoella::FunctionError, Rhoella::CldrError => e
        emit("bad-operand", e.message)
        ctx.fallback
      end

      # The host registry contract: callable.call(value, **options) with
      # the locale option always supplied; a String result formats the
      # placeholder.
      def call_host_function(callable, operand, options, ctx)
        value = operand ? operand.unwrap.to_s : nil
        opts = {}
        options.each { |name, ropt| opts[name] = ropt.value }
        opts["locale"] = @locale
        result = callable.call(value, **opts)
        return ctx.fallback if result.nil?

        StringValue.new(result.to_s, locale: @locale)
      rescue Rhoella::FunctionError, Rhoella::CldrError => e
        emit("bad-operand", e.message)
        ctx.fallback
      end

      # ---- formatting -------------------------------------------------

      def format_placeholder(placeholder)
        value = resolve_expression(placeholder)
        begin
          fmt = value.to_s(@locale)
        rescue FormatError => e
          emit(e.type, e.message)
          value = FallbackValue.new(Rhoella::MF2.fallback_source(placeholder))
          fmt = value.to_s(@locale)
        end
        iso = isolation_for(value)
        iso ? "#{iso[0]}#{fmt}#{iso[1]}" : fmt
      end

      # The Default Bidi Strategy's isolation decision: nil (no marks)
      # or [open, close]. A value LTR in an LTR message without u:dir
      # is left alone; everything else is isolated.
      def isolation_for(value)
        return nil if @bidi_isolation == :none

        dir = value.effective_direction
        return nil if dir == :ltr && @msgdir == :ltr && !value.isolate?

        open = case dir
               when :ltr then "\u2066"   # LRI
               when :rtl then "\u2067"   # RLI
               else "\u2068"              # FSI
               end
        [open, "\u2069"]                   # PDI
      end

      def message_direction
        layout = Rhoella.locale_layout(@locale)
        if layout.nil?
          max = Rhoella.maximize_locale(@locale)
          layout = Rhoella.locale_layout(max) if max
        end
        layout && layout["character_order"] == "right-to-left" ? :rtl : :ltr
      rescue Rhoella::CldrError
        :ltr
      end

      def markup_part(markup)
        options = {}
        id = nil
        markup.options.each do |opt|
          ropt = if opt.value.is_a?(Literal)
                   ResolvedOption.new(opt.value.value, true)
                 else
                   v = resolve_variable(opt.value)
                   if v.is_a?(FallbackValue)
                     emit("bad-option", "the #{opt.name} option is unresolved")
                     next
                   end
                   ResolvedOption.new(v.unwrap, false)
                 end
          if opt.name == "u:id"
            if ropt.value.is_a?(String)
              id = ropt.value
            else
              emit("bad-option", "invalid u:id value #{ropt.value.inspect}")
            end
          elsif opt.name == "u:dir"
            emit("bad-option", "u:dir is not allowed on markup")
          elsif !opt.name.start_with?("u:")
            options[opt.name] = ropt.value
          end
        end
        part = { "type" => "markup", "kind" => markup.kind.to_s, "name" => markup.name }
        part["id"] = id if id
        part["options"] = options unless options.empty?
        part
      end
    end

    # The recursive-descent parser of the MessageFormat 2 grammar
    # (message.abnf) and the data-model validation (errors.md).
    class Parser
      def initialize(source)
        @src = source.to_s
        @pos = 0
      end

      def parse
        message = parse_message
        validate(message)
        message
      end

      private

      def syntax_error(message)
        raise SyntaxError, "#{message} at #{@pos}"
      end

      def length
        @src.length
      end

      # ---- character classes -----------------------------------------

      def ws_char?(c)
        WS_CHARS.include?(c)
      end

      def bidi_char?(c)
        !c.nil? && BIDI_RE.match?(c)
      end

      def o_char?(c)
        ws_char?(c) || bidi_char?(c)
      end

      def name_start_char?(c)
        !c.nil? && NAME_START_RE.match?(c)
      end

      def name_char_at?(i)
        i < length && NAME_CHAR_RE.match?(@src[i])
      end

      def name_char_at(i)
        name_char_at?(i) ? @src[i] : nil
      end

      def simple_start_char?(c)
        return false if c.nil?

        cp = c.ord
        return false if cp.zero?
        return false if [0x09, 0x0A, 0x0D, 0x20, 0x2E, 0x3000].include?(cp)
        return false if [0x5C, 0x7B, 0x7D].include?(cp)

        true
      end

      def skip_o
        @pos += 1 while @pos < length && o_char?(@src[@pos])
      end

      def skip_bidi_chars
        @pos += 1 while @pos < length && bidi_char?(@src[@pos])
      end

      # s = *bidi ws o — requires at least one whitespace character.
      def skip_s
        save = @pos
        skip_bidi_chars
        if @pos < length && ws_char?(@src[@pos])
          @pos += 1
          skip_o
          true
        else
          @pos = save
          false
        end
      end

      # Lookahead: a name starts here (leading bidi allowed).
      def identifier_ahead?
        i = @pos
        i += 1 while i < length && bidi_char?(@src[i])
        name_start_char?(i < length ? @src[i] : nil)
      end

      # ---- message ----------------------------------------------------

      def parse_message
        save = @pos
        skip_o
        if complex_ahead?
          parse_complex
        else
          @pos = save
          parse_simple
        end
      end

      def complex_ahead?
        @src[@pos, 2] == "{{" ||
          @src[@pos, 6] == ".input" || @src[@pos, 6] == ".local" || @src[@pos, 6] == ".match"
      end

      def parse_simple
        i = @pos
        i += 1 while i < length && o_char?(@src[i])
        if i >= length
          text = @src[@pos..]
          return Message.new(kind: :message, declarations: [],
                             pattern: text.empty? ? [] : [[:text, text]])
        end
        c = @src[i]
        valid = if c == "{"
                  true
                elsif c == "\\"
                  ESCAPES.include?(@src[i + 1])
                else
                  simple_start_char?(c)
                end
        syntax_error("invalid start of message") unless valid
        pattern = parse_pattern(quoted: false)
        Message.new(kind: :message, declarations: [], pattern: pattern)
      end

      def parse_complex
        declarations = []
        loop do
          if @src[@pos, 6] == ".input"
            declarations << parse_input_declaration
          elsif @src[@pos, 6] == ".local"
            declarations << parse_local_declaration
          else
            break
          end
          skip_o
        end
        if @src[@pos, 2] == "{{"
          pattern = parse_quoted_pattern
          skip_o
          syntax_error("unexpected trailing content") if @pos < length
          return Message.new(kind: :message, declarations: declarations, pattern: pattern)
        elsif @src[@pos, 6] == ".match"
          selectors, variants = parse_matcher
          skip_o
          syntax_error("unexpected trailing content") if @pos < length
          return Message.new(kind: :select, declarations: declarations,
                             selectors: selectors, variants: variants)
        end
        syntax_error("expected {{...}} or .match")
      end

      def parse_input_declaration
        @pos += 6
        skip_o
        syntax_error("expected { after .input") unless @src[@pos] == "{"
        expr = parse_expression
        syntax_error(".input requires a variable expression") unless expr.operand.is_a?(VariableRef)
        Declaration.new(kind: :input, name: expr.operand.name, key: expr.operand.key, expr: expr)
      end

      def parse_local_declaration
        @pos += 6
        syntax_error("expected whitespace after .local") unless skip_s
        var = parse_variable
        skip_o
        syntax_error("expected = after the local variable") unless @src[@pos] == "="
        @pos += 1
        skip_o
        syntax_error("expected { after =") unless @src[@pos] == "{"
        expr = parse_expression
        Declaration.new(kind: :local, name: var.name, key: var.key, expr: expr)
      end

      def parse_matcher
        @pos += 6
        selectors = []
        loop do
          save = @pos
          unless skip_s
            @pos = save
            break
          end
          if @src[@pos] == "$"
            selectors << parse_variable
          else
            @pos = save
            break
          end
        end
        syntax_error(".match requires a selector") if selectors.empty?
        syntax_error("expected a variant") unless skip_s

        variants = [parse_variant]
        loop do
          skip_o
          break if @pos >= length

          variants << parse_variant
        end
        [selectors, variants]
      end

      def parse_variant
        keys = []
        loop do
          if @src[@pos] == "*"
            @pos += 1
            keys << CATCHALL
          elsif @src[@pos] == "|"
            keys << parse_quoted_literal
          elsif name_char_at?(@pos)
            keys << parse_unquoted_literal
          else
            syntax_error("expected a variant key")
          end
          save = @pos
          unless skip_s
            @pos = save
            break
          end
          nxt = @src[@pos]
          next if nxt == "*" || nxt == "|" || name_char_at?(@pos)

          @pos = save
          break
        end
        skip_o
        syntax_error("expected {{...}}") unless @src[@pos, 2] == "{{"
        pattern = parse_quoted_pattern
        Variant.new(keys: keys, pattern: pattern)
      end

      # ---- patterns & expressions -------------------------------------

      def parse_quoted_pattern
        syntax_error("expected {{") unless @src[@pos, 2] == "{{"
        @pos += 2
        parse_pattern(quoted: true)
      end

      def parse_pattern(quoted:)
        elements = []
        buf = +""
        while @pos < length
          c = @src[@pos]
          if c == "\\"
            nxt = @src[@pos + 1]
            syntax_error("invalid escape") unless ESCAPES.include?(nxt)
            buf << nxt
            @pos += 2
          elsif quoted && @src[@pos, 2] == "}}"
            @pos += 2
            elements << [:text, buf.dup] unless buf.empty?
            return elements
          elsif c == "{"
            elements << [:text, buf.dup] unless buf.empty?
            buf = +""
            elements << [:placeholder, parse_expression]
          elsif c == "}"
            syntax_error("unexpected }")
          elsif c == "\0"
            syntax_error("NULL in text")
          else
            buf << c
            @pos += 1
          end
        end
        syntax_error("unclosed {{...}} pattern") if quoted
        elements << [:text, buf.dup] unless buf.empty?
        elements
      end

      def parse_expression
        start = @pos
        syntax_error("expected {") unless @src[@pos] == "{"
        @pos += 1
        skip_o
        ch = @src[@pos]
        return parse_markup if ch == "#" || ch == "/"

        if ch == ":"
          fn = parse_function
          attrs = parse_attributes
          skip_o
          syntax_error("expected }") unless @src[@pos] == "}"
          @pos += 1
          return Expr.new(operand: nil, function: fn, attributes: attrs, source: @src[start...@pos])
        end

        operand = parse_operand
        fn = nil
        attrs = []
        loop do
          save = @pos
          break unless skip_s

          nxt = @src[@pos]
          if nxt == ":" && fn.nil?
            fn = parse_function
          elsif nxt == "@"
            attrs << parse_attribute
          else
            @pos = save
            break
          end
        end
        skip_o
        syntax_error("expected }") unless @src[@pos] == "}"
        @pos += 1
        Expr.new(operand: operand, function: fn, attributes: attrs, source: @src[start...@pos])
      end

      def parse_operand
        case @src[@pos]
        when "$" then parse_variable
        when "|" then Literal.new(value: parse_quoted_literal, quoted: true)
        else
          syntax_error("expected a literal or a variable") unless name_char_at?(@pos)
          Literal.new(value: parse_unquoted_literal, quoted: false)
        end
      end

      def parse_variable
        syntax_error("expected $") unless @src[@pos] == "$"
        @pos += 1
        name = parse_name
        VariableRef.new(name: name, key: Rhoella::MF2.canonical_key(name))
      end

      def parse_name
        skip_bidi_chars
        start = @pos
        syntax_error("expected an identifier") unless name_start_char?(@src[@pos])
        @pos += 1
        @pos += 1 while name_char_at?(@pos)
        name = @src[start...@pos]
        skip_bidi_chars
        name
      end

      def parse_identifier
        first = parse_name
        if @src[@pos] == ":"
          @pos += 1
          "#{first}:#{parse_name}"
        else
          first
        end
      end

      def parse_function
        syntax_error("expected :") unless @src[@pos] == ":"
        @pos += 1
        name = parse_identifier
        options = []
        loop do
          save = @pos
          if skip_s && identifier_ahead?
            options << parse_option
          else
            @pos = save
            break
          end
        end
        FunctionRef.new(name: name, options: options)
      end

      def parse_option
        name = parse_identifier
        skip_o
        syntax_error("expected =") unless @src[@pos] == "="
        @pos += 1
        skip_o
        value = parse_option_value
        Option.new(name: name, value: value)
      end

      def parse_option_value
        case @src[@pos]
        when "$" then parse_variable
        when "|" then Literal.new(value: parse_quoted_literal, quoted: true)
        else
          syntax_error("expected an option value") unless name_char_at?(@pos)
          Literal.new(value: parse_unquoted_literal, quoted: false)
        end
      end

      def parse_attributes
        attrs = []
        loop do
          save = @pos
          break unless skip_s

          if @src[@pos] == "@"
            attrs << parse_attribute
          else
            @pos = save
            break
          end
        end
        attrs
      end

      def parse_attribute
        syntax_error("expected @") unless @src[@pos] == "@"
        @pos += 1
        name = parse_identifier
        save = @pos
        skip_o
        if @src[@pos] == "="
          @pos += 1
          skip_o
          value = parse_literal_value
          Attribute.new(name: name, value: value)
        else
          @pos = save
          Attribute.new(name: name, value: nil)
        end
      end

      def parse_literal_value
        if @src[@pos] == "|"
          Literal.new(value: parse_quoted_literal, quoted: true)
        elsif name_char_at?(@pos)
          Literal.new(value: parse_unquoted_literal, quoted: false)
        else
          syntax_error("expected a literal")
        end
      end

      def parse_markup
        sigil = @src[@pos]
        @pos += 1
        name = parse_identifier
        options = []
        attrs = []
        loop do
          save = @pos
          break unless skip_s

          nxt = @src[@pos]
          if nxt == "@"
            attrs << parse_attribute
          elsif identifier_ahead?
            options << parse_option
          else
            @pos = save
            break
          end
        end
        skip_o
        kind = sigil == "/" ? :close : :open
        if sigil == "#" && @src[@pos] == "/"
          @pos += 1
          kind = :standalone
        end
        syntax_error("expected }") unless @src[@pos] == "}"
        @pos += 1
        Markup.new(kind: kind, name: name, options: options, attributes: attrs)
      end

      def parse_quoted_literal
        @pos += 1
        out = +""
        while @pos < length
          c = @src[@pos]
          if c == "|"
            @pos += 1
            return out
          elsif c == "\\"
            nxt = @src[@pos + 1]
            syntax_error("invalid escape") unless ESCAPES.include?(nxt)
            out << nxt
            @pos += 2
          elsif c == "\0"
            syntax_error("NULL in a literal")
          else
            out << c
            @pos += 1
          end
        end
        syntax_error("unterminated quoted literal")
      end

      def parse_unquoted_literal
        start = @pos
        @pos += 1 while name_char_at?(@pos)
        syntax_error("expected a literal") if @pos == start
        @src[start...@pos]
      end

      # ---- the data model (errors.md) --------------------------------

      def validate(message)
        declared = {}
        annotated = {}
        seen_refs = {}

        message.declarations.each do |decl|
          k = decl.key
          if declared[k] || seen_refs[k]
            raise DataModelError.new("duplicate-declaration",
                                     "variable $#{decl.name} is declared more than once")
          end
          declared[k] = true

          expr = decl.expr
          if expr.function ||
             (decl.kind == :local && expr.operand.is_a?(VariableRef) && annotated[expr.operand.key])
            annotated[k] = true
          end

          check_option_names(expr)

          own = {}
          each_variable_ref(expr) do |ref|
            # An input declaration binds its own operand variable: the
            # rule for it covers the FUNCTION of its variable-expression.
            next if decl.kind == :input && ref.equal?(expr.operand)

            own[ref.key] = true
          end
          if own[k]
            raise DataModelError.new("duplicate-declaration",
                                     "variable $#{decl.name} refers to itself in its declaration")
          end
          own.each_key { |key| seen_refs[key] = true }
        end

        if message.kind == :select
          message.selectors.each do |sel|
            next if annotated[sel.key]

            raise DataModelError.new("missing-selector-annotation",
                                     "selector $#{sel.name} has no function annotation")
          end

          seen_variants = {}
          fallback = false
          message.variants.each do |variant|
            if variant.keys.length != message.selectors.length
              raise DataModelError.new("variant-key-mismatch",
                                       "a variant has #{variant.keys.length} key(s) for " \
                                       "#{message.selectors.length} selector(s)")
            end
            key_list = variant.keys.map do |key|
              key == CATCHALL ? CATCHALL : Rhoella::MF2.canonical_key(key)
            end
            if seen_variants[key_list]
              raise DataModelError.new("duplicate-variant", "two variants share the same keys")
            end
            seen_variants[key_list] = true
            fallback = true if variant.keys.all? { |key| key == CATCHALL }
            variant.pattern.each { |part| check_option_names(part[1]) if part[0] == :placeholder }
          end
          unless fallback
            raise DataModelError.new("missing-fallback-variant",
                                     "no variant has only catch-all keys")
          end
        else
          message.pattern.each { |part| check_option_names(part[1]) if part[0] == :placeholder }
        end
      end

      def check_option_names(node)
        options =
          case node
          when Expr then node.function ? node.function.options : nil
          when Markup then node.options
          end
        return unless options
        return if options.map(&:name).uniq.length == options.length

        raise DataModelError.new("duplicate-option-name", "an option name is used more than once")
      end

      def each_variable_ref(expr)
        op = expr.operand
        yield op if op.is_a?(VariableRef)
        return unless expr.function

        expr.function.options.each do |opt|
          yield opt.value if opt.value.is_a?(VariableRef)
        end
      end
    end
  end
end
