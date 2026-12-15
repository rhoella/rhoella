# frozen_string_literal: true

module Rhoella
  # CLDR RBNF rule evaluator — the spellout subset the baked rule sets
  # use (CLDR 49 via unicode-org/cldr-json), implementing the LDML
  # algorithm (TR35, Rule-Based Number Formatting) over integers:
  #
  # * regular rules keyed by a non-negative base value (the baked key
  #   string; "11000/1000" expresses base 11000 with radix 1000)
  # * the special rules "-x" (negative), "x.x"/"0.x"/"x.0" (fraction
  #   forms; a non-integer input raises — spellout is integer-only
  #   here, loudly), "Inf"/"NaN" (never selected for integers)
  # * `<<` (the quotient number / divisor) and `>>` (the remainder) with
  #   the ICU divisor = highest power of the radix ≤ base; ruleset
  #   references in all four shapes: `<%%set<`, `>>%%set>`, `=%%set=`,
  #   and `=#,##0=` — a decimal FORMAT, rendered with that pattern
  #   (grouping, half-up; integer magnitudes only)
  # * `[optional]` brackets — included unless the number is an even
  #   multiple of the divisor; `[left|right]` — the TR35 alternative:
  #   the pipe's right side renders when the left bracket is omitted
  # * `$(cardinal,one{…}few{…}other{…})$` plural substitutions — the
  #   category of (number / divisor) through Rhoella::PluralRules
  # * multi-variant rule bodies ("a; b; c; fem;gen") render the citation
  #   variant only — the bake cuts them at the first ';'
  #
  # Anything outside this subset (fractions, `<<`/brackets in a negative
  # rule, bracket nesting, an unknown ruleset reference) raises
  # UnsupportedRuleError — never silently wrong (the normative-output
  # law).
  module Rbnf
    class UnsupportedRuleError < ::Rhoella::Error; end

    # A fractional value for the fraction subset: the sign, the integer
    # part and the fraction digits (a string, trailing zeros stripped).
    # Integer inputs stay Integers; a Decimal exists only when the value
    # has a nonzero fractional part.
    class Decimal
      attr_reader :int_part, :frac_digits

      def initialize(negative, int_part, frac_digits)
        @negative = negative
        @int_part = int_part
        @frac_digits = frac_digits
      end

      def negative?
        @negative
      end

      def abs
        @negative ? Decimal.new(false, @int_part, @frac_digits) : self
      end

      def greater_than_one?
        @int_part >= 1
      end

      def between_zero_and_one?
        @int_part.zero?
      end

      # The decimal literal the plural rules evaluate ("1.5").
      def to_s
        "#{@negative ? '-' : ''}#{@int_part}.#{@frac_digits}"
      end
    end

    class Rule
      attr_reader :key, :text, :radix, :number

      # `text` arrives pre-cut at the first ';' (the citation variant).
      # The key is the CLDR base value verbatim: a number ("0", "1000"),
      # a number/radix pair ("11000/1000"), or a special ("-x", "x.x",
      # "Inf", …).
      def initialize(key, text)
        @key = key
        @text = text
        base, _, radix = key.partition("/")
        @radix = radix.empty? ? 10 : Integer(radix, 10)
        @number = /\A\d+\z/.match?(base) ? base.to_i : nil
      end

      def numeric?
        !@number.nil?
      end

      def negative?
        key == "-x"
      end

      def improper_fraction?
        key == "x.x"
      end

      def proper_fraction?
        key == "0.x"
      end

      def master?
        key == "x.0"
      end

      def fraction?
        !@number
      end

      # The ICU divisor: the highest power of the radix not exceeding the
      # base value (twitter_cldr's float math verbatim, so selection
      # parity holds).
      def divisor
        return 1 unless numeric?

        @divisor ||= begin
          exp = number.positive? ? (Math.log(number) / Math.log(radix)).ceil : 1
          div = radix**exp
          div > number ? radix**(exp - 1) : div
        end
      end

      def even_multiple_of?(value)
        return false if value.is_a?(Decimal)

        value % divisor == 0
      end

      def tokens
        @tokens ||= Tokenizer.new(@text).tree
      end

      def substitution_count
        @substitution_count ||= count_substitutions(tokens)
      end

      private

      def count_substitutions(tree)
        tree.sum do |node|
          case node[0]
          when :sub then 1
          when :optional
            count_substitutions(node[1]) + (node[2] ? count_substitutions(node[2]) : 0)
          else 0
          end
        end
      end
    end

    # Tokenizes one rule body into a tree: a list of [:text, s] /
    # [:sub, kind, ref] nodes, with brackets parsed to
    # [:optional, left, right] (right is nil without a pipe).
    class Tokenizer
      TOKEN = /
        \$\((?<ptype>cardinal|ordinal),(?<pcases>[^)]*)\)\$           |
        =(?<eref>%%?[A-Za-z0-9_-]+)=                            |
        =(?<dec>[0#][0#,.]*)=                                   |
        <(?<lref>%%?[A-Za-z0-9_-]+)<                            |
        >(?<rref>%%?[A-Za-z0-9_-]+)>                            |
        (?<larrow><<)                                           |
        (?<rarrow>>{1,3})                                       |
        (?<open>\[) | (?<close>\]) | (?<pipe>\|)                |
        (?<pattern>[0#][0#,.]*)
      /x.freeze

      attr_reader :tree

      def initialize(text)
        @tree = parse(text)
      end

      private

      def parse(text)
        stack = [[]]
        branches = []
        pos = 0
        while (match = TOKEN.match(text, pos))
          literal(text, pos, match.begin(0), stack.last)
          pos = match.end(0)
          emit(match, stack, branches)
        end
        literal(text, pos, text.length, stack.last)
        return stack.first if branches.empty?

        raise UnsupportedRuleError, "unclosed bracket in rbnf rule #{text.inspect}"
      end

      def literal(text, from, to, out)
        out << [:text, text[from...to]] if from < to
      end

      def emit(match, stack, branches)
        if match[:open]
          node = [:optional, [], nil]
          branches << node
          stack.last << node
          stack << node[1]
        elsif match[:close]
          raise UnsupportedRuleError, "unmatched ] in rbnf rule" if branches.empty?

          branches.pop
          stack.pop
        elsif match[:pipe]
          raise UnsupportedRuleError, "| outside brackets in rbnf rule" if branches.empty?

          node = branches.last
          raise UnsupportedRuleError, "nested | in rbnf rule" if node[2]

          node[2] = []
          stack.pop
          stack << node[2]
        elsif match[:larrow]
          stack.last << [:sub, :left, nil]
        elsif match[:rarrow]
          stack.last << [:sub, :right, nil]
        elsif match[:lref]
          stack.last << [:sub, :left, match[:lref]]
        elsif match[:rref]
          stack.last << [:sub, :right, match[:rref]]
        elsif match[:eref]
          stack.last << [:sub, :equals, match[:eref]]
        elsif match[:dec]
          stack.last << [:sub, :decimal, match[:dec]]
        elsif match[:ptype]
          stack.last << [:sub, :plural, [match[:ptype], plural_cases(match[:pcases])]]
        elsif match[:pattern]
          # A bare decimal pattern outside '=' is plaintext (the ICU
          # spellout rules never rely on it; twitter_cldr does the same).
          stack.last << [:text, match[:pattern]]
        end
      end

      def plural_cases(cases)
        cases.scan(/([A-Za-z]+)\{([^}]*)\}/).to_h
      end
    end

    # The rules in CLDR file order: the special rules first, then the
    # numeric rules ascending by base (the selection search relies on
    # the ascending order; a stable sort keeps duplicate-base pairs).
    class RuleSet
      attr_reader :name, :rules

      def initialize(name, rules_hash)
        @name = name
        specials, numerics = rules_hash.map { |key, text| Rule.new(key, text) }
                                       .partition { |rule| !rule.numeric? }
        numerics.sort_by!(&:number)
        @rules = specials + numerics
      end

      # The selection algorithm (LDML: the rule with the highest base
      # value not exceeding the number): negative numbers use the -x
      # rule; a rule with two substitutions whose base is NOT a multiple
      # of its divisor hands an even-multiple number to the PREVIOUS
      # rule (the ICU booster-pair rule). Below the lowest base, the
      # lowest numeric rule applies.
      def rule_for(value)
        if value.is_a?(Decimal)
          return negative_rule if value.negative? && negative_rule

          return proper_fraction_rule if value.between_zero_and_one? && proper_fraction_rule
          return improper_fraction_rule if improper_fraction_rule
          return master_rule if master_rule

          raise UnsupportedRuleError,
                "no fraction rule for #{value} in #{name} (x.x, 0.x or x.0)"
        end

        return negative_rule if value.negative? && negative_rule

        rule = numeric_rule_for(value.abs)
        return first_numeric_rule unless rule

        if rule.substitution_count == 2 &&
           !rule.even_multiple_of?(rule.number) &&
           rule.even_multiple_of?(value.abs)
          previous_rule_for(rule) || rule
        else
          rule
        end
      end

      def negative_rule
        rules.find(&:negative?)
      end

      def improper_fraction_rule
        rules.find(&:improper_fraction?)
      end

      def proper_fraction_rule
        rules.find(&:proper_fraction?)
      end

      def master_rule
        rules.find(&:master?)
      end

      def previous_rule_for(rule)
        index = rules.index(rule)
        index.positive? ? rules[index - 1] : nil
      end

      private

      def numeric_rule_for(value)
        rules.select(&:numeric?).reverse_each.find { |rule| rule.number <= value }
      end

      def first_numeric_rule
        rules.find(&:numeric?)
      end
    end

    # A baked ruleset GROUP ("SpelloutRules"): ruleset names keyed by
    # their CLDR name with % prefixes stripped (%% marks private — not
    # user-addressable, reachable through references only).
    class Group
      attr_reader :locale

      def initialize(sets, locale)
        @locale = locale
        @sets = sets.to_h do |key, rules|
          [key.delete_prefix("%").delete_prefix("%"), RuleSet.new(key, rules)]
        end
      end

      def rule_set_for(name)
        @sets[name]
      end

      def format_number(number, set_name)
        set = @sets[set_name.delete_prefix("%").delete_prefix("%")]
        raise UnsupportedRuleError, "ruleset #{set_name.inspect} is not in this group" unless set
        number = coerce_number(number)

        rule = set.rule_for(number)
        raise UnsupportedRuleError, "no rule for #{number} in #{set_name}" unless rule

        if rule.negative?
          tokens = rule.tokens
          unless tokens.all? { |node| node[0] == :text || node[1] == :right }
            raise UnsupportedRuleError,
                  "the -x rule of #{set_name} uses <<, brackets or =X= — unsupported"
          end
        end
        render(rule.tokens, number, rule, set, rule.negative?)
      end

      private

      def render(nodes, number, rule, set, negative)
        nodes.map do |node|
          case node[0]
          when :text then node[1]
          when :optional
            left, right = node[1], node[2]
            if rule.even_multiple_of?(number.abs)
              right ? render(right, number, rule, set, negative) : ""
            else
              render(left, number, rule, set, negative)
            end
          else substitution(node, number, rule, set, negative)
          end
        end.join
      end

      def substitution(node, number, rule, set, negative)
        kind, ref = node[1], node[2]
        return fraction_substitution(kind, ref, number, rule, set, negative) if number.is_a?(Decimal)

        case kind
        when :left
          raise UnsupportedRuleError, "<< is not allowed in a negative rule" if negative

          format_value(number.abs / rule.divisor, ref, set)
        when :right
          # The negative rule substitutes the magnitude; remainders keep
          # the sign otherwise (twitter_cldr semantics).
          magnitude = negative ? number.abs : number.abs % rule.divisor
          format_value(magnitude, ref, set)
        when :equals
          raise UnsupportedRuleError, "=X= is not allowed in a negative rule" if negative

          ref.start_with?("%") ? format_value(number.abs, ref, set) : format_decimal(number.abs, ref)
        when :decimal
          format_decimal(number.abs, ref)
        when :plural
          type, cases = ref
          category = PluralRules.category((number.abs / rule.divisor).to_s, @locale, type)
          cases[category] || cases["other"] || ""
        end
      end

      # A substitution target: a referenced ruleset ("%name" → strip the
      # prefixes) or the current ruleset.
      def format_value(value, ref, set)
        target = ref && (@sets[ref.delete_prefix("%").delete_prefix("%")] ||
          raise(UnsupportedRuleError, "unknown ruleset reference #{ref.inspect}"))
        rule = (target || set).rule_for(value)
        raise UnsupportedRuleError, "no rule for #{value}" unless rule

        render(rule.tokens, value, rule, target || set, rule.negative?)
      end

      # Coerce the public number argument: an Integer stays itself; a
      # decimal string (or a finite Float, via its shortest decimal
      # text) becomes a Decimal when the fraction part is nonzero —
      # trailing zeros stripped ("3.50" == "3.5"; "1.0" is the integer 1).
      def coerce_number(number)
        return number if number.is_a?(Integer)

        text = case number
               when Float then number.finite? ? number.to_s : nil
               when String then number
               end
        match = text && /\A(-?)(\d+)(?:\.(\d+))?\z/.match(text)
        raise UnsupportedRuleError, "not a number: #{number.inspect}" unless match

        int_part = Integer(match[2], 10)
        frac = match[3].to_s.sub(/0+\z/, "")
        if frac.empty?
          match[1] == "-" ? -int_part : int_part
        else
          Decimal.new(match[1] == "-", int_part, frac)
        end
      end

      # The fraction-rule substitutions (the rule is x.x, 0.x or x.0):
      # << is the integral part; >> the fractional part (digit-by-digit
      # by default, or a referenced fraction rule set); =pattern= a
      # decimal format; $(...)$ a plural over the value.
      def fraction_substitution(kind, ref, number, rule, set, negative)
        case kind
        when :left
          raise UnsupportedRuleError, "<< is not allowed in a negative rule" if negative

          format_value(number.int_part, ref, set)
        when :right
          return format_value(number.abs, ref, set) if negative

          fraction_right(number, ref, set)
        when :equals
          ref.start_with?("%") ? format_value(number, ref, set) : format_decimal(number, ref)
        when :decimal
          format_decimal(number, ref)
        when :plural
          type, cases = ref
          category = PluralRules.category(number.to_s, @locale, type)
          cases[category] || cases["other"] || ""
        end
      end

      # The >> of a fraction rule: without a reference, the fraction
      # digits one at a time through this ruleset, space-joined (the
      # TR35 "four five six"); with >%set>, that set becomes a fraction
      # rule set — its rules' base values are candidate denominators.
      def fraction_right(number, ref, set)
        if ref.nil?
          number.frac_digits.each_char.map do |digit|
            format_value(Integer(digit, 10), nil, set)
          end.join(" ")
        else
          target = @sets[ref.delete_prefix("%").delete_prefix("%")] ||
            raise(UnsupportedRuleError, "unknown ruleset reference #{ref.inspect}")
          frac = Rational(number.frac_digits.to_i, 10**number.frac_digits.length)
          rule = fraction_rule_for(target, frac)
          raise UnsupportedRuleError, "no fraction rule in #{ref.inspect}" unless rule

          numerator = (frac * rule.number).round
          render_fraction_rule(rule.tokens, numerator, rule, target)
        end
      end

      # The ICU fraction-rule-set selection: the rule whose base value
      # is the closest denominator for the fraction (the LCM distance
      # search); when two consecutive rules share a base value, the
      # second serves the numerator != 1 cases ("one third" / "two
      # thirds").
      def fraction_rule_for(target, frac)
        rules = target.rules.select(&:numeric?)
        return nil if rules.empty?

        lcm = rules.reduce(1) { |acc, rule| acc.lcm(rule.number) }
        numerator = (frac * lcm).round
        best = nil
        best_diff = nil
        rules.each do |rule|
          diff = (numerator * rule.number) % lcm
          diff = lcm - diff if lcm - diff < diff
          if best_diff.nil? || diff < best_diff
            best = rule
            best_diff = diff
            break if diff.zero?
          end
        end
        index = rules.index(best)
        if index && (following = rules[index + 1]) && following.number == best.number
          best = following if (frac * best.number).round != 1
        end
        best
      end

      # Render a rule of a fraction rule set: << is the numerator (the
      # fraction times the rule's base value), $(...)$ the plural over
      # the numerator.
      def render_fraction_rule(nodes, numerator, rule, target)
        nodes.map do |node|
          case node[0]
          when :text then node[1]
          when :optional
            left, right = node[1], node[2]
            if rule.even_multiple_of?(numerator)
              right ? render_fraction_rule(right, numerator, rule, target) : ""
            else
              render_fraction_rule(left, numerator, rule, target)
            end
          else
            kind, ref = node[1], node[2]
            case kind
            when :left
              format_value(numerator, ref, target)
            when :right
              format_value(numerator, ref, target)
            when :equals
              ref.start_with?("%") ? format_value(numerator, ref, target) : format_decimal(numerator, ref)
            when :decimal
              format_decimal(numerator, ref)
            when :plural
              type, cases = ref
              category = PluralRules.category(numerator.to_s, @locale, type)
              cases[category] || cases["other"] || ""
            end
          end
        end.join
      end

      # The decimal pattern for a Decimal: the integer part as before;
      # the fraction digits taken left to right up to the pattern's
      # fraction width (the 0s are the minimum, 0/# the maximum).
      def format_decimal_decimal(number, pattern)
        int_digits = number.int_part.to_s.gsub(/(\d)(?=(\d{3})+$)/, '\1,')
        int_digits = int_digits.delete(",") unless pattern.include?(",")
        sign = number.negative? ? "-" : ""
        spec = pattern.split(".", 2)[1]
        return "#{sign}#{int_digits}" unless spec

        minimum = spec.count("0")
        maximum = spec.count("0") + spec.count("#")
        frac = number.frac_digits[0, maximum].to_s.ljust(minimum, "0")
        return "#{sign}#{int_digits}" if frac.empty? || (minimum.zero? && frac.match?(/\A0+\z/))

        "#{sign}#{int_digits}.#{frac}"
      end

      # A minimal ICU DecimalFormat pattern ("#,##0", "0", "0.0",
      # "#,##0.#"): three-digit grouping, half-up — the same
      # decimal-string math NUMBER uses; spellout feeds it integers.
      def format_decimal(number, pattern)
        return format_decimal_decimal(number, pattern) if number.is_a?(Decimal)

        digits = number.abs.to_s.gsub(/(\d)(?=(\d{3})+$)/, '\1,')
        digits = digits.delete(",") unless pattern.include?(",")
        "#{number.negative? ? '-' : ''}#{digits}"
      end
    end
  end
end
