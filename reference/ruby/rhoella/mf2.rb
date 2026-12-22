# frozen_string_literal: true

module Rhoella
  # MessageFormat 2 — the v1 core subset (rhoella/rhoella#269).
  #
  # MF2 sits BESIDE the Fluent engine: separate entry points, no change
  # to the Fluent path. The v1 subset covers the issue's scope — a
  # pattern grammar with `.input` / `.local` declarations, placeholders
  # and a function registry:
  #
  #   * simple messages: a pattern of text, escapes (`\\ \{ \| \}`) and
  #     placeholders;
  #   * expressions: `{ $var }`, `{ |quoted literal| }`, `{ 42 }`,
  #     `{ $var :function opt=value }` and the `ns:name` function form;
  #   * complex messages: `.input {$var}` / `.input {$var :fn}` /
  #     `.local $x = {expr}` declarations and the `{{ pattern }}` body;
  #   * a function registry mapped to the engine's functions:
  #     `:number` -> NUMBER (locale-aware), `:string` -> identity,
  #     `:spellout` -> SPELLOUT, `:ordinal` -> ORDINAL; hosts may pass
  #     their own registry (callable.call(value, **options) — the
  #     `locale` option is always supplied);
  #   * fallbacks: an unresolved variable renders the placeholder's
  #     canonical form `{$name}`; an unknown function or a function's
  #     argument error renders the placeholder source unchanged.
  #
  # Out of scope for v1 (see docs/messageformat2.md): `.match` selection
  # and plural arms, the `:currency` / `:date` / `:time` functions, and
  # bidi isolation.
  module MF2
    class SyntaxError < Rhoella::Error; end

    IDENT = /[A-Za-z_][A-Za-z0-9_-]*/.freeze
    NAME = /[A-Za-z_][A-Za-z0-9_-]*(?::[A-Za-z_][A-Za-z0-9_-]*)?/.freeze
    NUMBER_LITERAL = /-?\d+(?:\.\d+)?/.freeze

    # An expression: `kind` is :variable or :literal; `value` is the
    # variable name or the literal text; `function` the `:name`
    # (namespace:name included) or nil; `options` name => literal or
    # [:variable, name]; `source` the placeholder's original span.
    Expr = Struct.new(:kind, :value, :function, :options, :source, keyword_init: true)

    # A parsed message: declarations in order, then the body pattern
    # (an array of [:text, string] and [:expr, Expr] elements).
    Message = Struct.new(:declarations, :pattern, keyword_init: true) do
      def format(params = {}, locale: "en-US", functions: nil)
        Evaluator.new(locale, functions || MF2::DEFAULT_FUNCTIONS).format(self, params)
      end
    end

    # The table must stay shareable: a non-main Ractor cannot read a
    # non-shareable constant. The "string" function is a module method
    # wrapped as a shareable Method object — a shareable Proc called
    # concurrently from several Ractors aborts CRuby 4.0
    # (rhoella/rhoella#306); the Functions builtins are the same.
    def self.string_function(value, **_options)
      value.to_s
    end

    DEFAULT_FUNCTIONS = {
      "string" => Rhoella.shareable_callable(:string_function, self),
      "number" => Functions::NUMBER,
      "spellout" => Functions::SPELLOUT,
      "ordinal" => Functions::ORDINAL
    }.freeze

    module_function

    def parse(source)
      Parser.new(source).parse
    end

    def format(source, params = {}, locale: "en-US", functions: nil)
      message = source.is_a?(Message) ? source : parse(source)
      message.format(params, locale: locale, functions: functions)
    end

    # The recursive-descent parser for the v1 grammar.
    class Parser
      WS = [" ", "\t", "\n", "\r"].freeze
      ESCAPES = ["\\", "{", "|", "}"].freeze

      def initialize(source)
        @source = source.to_s
        @pos = 0
      end

      def parse
        declarations = []
        save = @pos
        skip_ws
        while declaration_ahead?
          declarations << parse_declaration
          skip_ws
        end
        if !declarations.empty?
          raise SyntaxError, "expected {{...}} after declarations at #{@pos}" unless @source[@pos, 2] == "{{"

          @pos += 2
          pattern = parse_pattern(quoted: true)
        elsif @source[@pos, 2] == "{{"
          @pos += 2
          pattern = parse_pattern(quoted: true)
        else
          # A simple message: its leading whitespace is pattern content.
          @pos = save
          pattern = parse_pattern(quoted: false)
        end
        skip_ws
        raise SyntaxError, "unexpected trailing input at #{@pos}" unless @pos >= @source.length

        Message.new(declarations: declarations, pattern: pattern)
      end

      private

      def declaration_ahead?
        @source[@pos, 6] == ".input" || @source[@pos, 6] == ".local"
      end

      def skip_ws
        @pos += 1 while @pos < @source.length && WS.include?(@source[@pos])
      end

      def parse_declaration
        if @source[@pos, 6] == ".input"
          @pos += 6
          skip_ws
          raise SyntaxError, "expected { after .input at #{@pos}" unless @source[@pos] == "{"

          expr = parse_expression
          raise SyntaxError, ".input requires a variable expression" unless expr.kind == :variable

          [:input, expr]
        else
          @pos += 6
          skip_ws
          raise SyntaxError, "expected a $variable after .local at #{@pos}" unless @source[@pos] == "$"

          @pos += 1
          name = parse_ident
          skip_ws
          raise SyntaxError, "expected = after the local variable at #{@pos}" unless @source[@pos] == "="

          @pos += 1
          skip_ws
          raise SyntaxError, "expected { after = at #{@pos}" unless @source[@pos] == "{"

          [:local, name, parse_expression]
        end
      end

      def parse_expression
        start = @pos
        @pos += 1 # {
        skip_ws
        expr = parse_expression_body
        skip_ws
        raise SyntaxError, "unclosed expression at #{start}" unless @source[@pos] == "}"

        @pos += 1
        expr.source = @source[start...@pos]
        expr
      end

      def parse_expression_body
        kind, value = parse_operand
        options = {}
        function = nil
        skip_ws
        if @source[@pos] == ":"
          @pos += 1
          function = parse_name
          loop do
            skip_ws
            break if @pos >= @source.length || @source[@pos] == "}"

            option = parse_ident
            skip_ws
            raise SyntaxError, "expected = after option #{option} at #{@pos}" unless @source[@pos] == "="

            @pos += 1
            skip_ws
            options[option] = parse_option_value
          end
        end
        Expr.new(kind: kind, value: value, function: function, options: options)
      end

      def match_at(regex)
        match = regex.match(@source, @pos)
        match && match.begin(0) == @pos ? match : nil
      end

      def parse_operand
        case @source[@pos]
        when "$"
          @pos += 1
          [:variable, parse_ident]
        when "|"
          [:literal, parse_quoted_literal]
        else
          match = match_at(NUMBER_LITERAL)
          raise SyntaxError, "expected an operand at #{@pos}" unless match

          @pos = match.end(0)
          [:literal, match[0]]
        end
      end

      def parse_option_value
        if @source[@pos] == "|"
          parse_quoted_literal
        elsif @source[@pos] == "$"
          @pos += 1
          [:variable, parse_ident]
        else
          match = match_at(NUMBER_LITERAL)
          if match
            @pos = match.end(0)
            return match[0]
          end
          ident = match_at(IDENT)
          raise SyntaxError, "expected an option value at #{@pos}" unless ident

          @pos = ident.end(0)
          ident[0]
        end
      end

      def parse_quoted_literal
        @pos += 1 # |
        out = +""
        while @pos < @source.length
          c = @source[@pos]
          if c == "|"
            @pos += 1
            return out
          elsif c == "\\"
            nxt = @source[@pos + 1]
            raise SyntaxError, "invalid escape at #{@pos}" unless ESCAPES.include?(nxt)

            out << nxt
            @pos += 2
          else
            out << c
            @pos += 1
          end
        end
        raise SyntaxError, "unterminated quoted literal"
      end

      def parse_ident
        match = match_at(IDENT)
        raise SyntaxError, "expected an identifier at #{@pos}" unless match

        @pos = match.end(0)
        match[0]
      end

      def parse_name
        match = match_at(NAME)
        raise SyntaxError, "expected a function name at #{@pos}" unless match

        @pos = match.end(0)
        match[0]
      end

      def parse_pattern(quoted:)
        elements = []
        buffer = +""
        until @pos >= @source.length
          c = @source[@pos]
          if c == "\\"
            nxt = @source[@pos + 1]
            raise SyntaxError, "invalid escape at #{@pos}" unless ESCAPES.include?(nxt)

            buffer << nxt
            @pos += 2
          elsif quoted && @source[@pos, 2] == "}}"
            @pos += 2
            elements << [:text, buffer.dup] unless buffer.empty?
            return elements
          elsif c == "{"
            elements << [:text, buffer.dup] unless buffer.empty?
            buffer = +""
            elements << [:expr, parse_expression]
          elsif c == "}"
            raise SyntaxError, "unexpected } at #{@pos}"
          else
            buffer << c
            @pos += 1
          end
        end
        raise SyntaxError, "unclosed {{...}} pattern" if quoted

        elements << [:text, buffer.dup] unless buffer.empty?
        elements
      end
    end

    # The evaluator: declarations into a variable environment, then the
    # body pattern.
    class Evaluator
      def initialize(locale, functions)
        @locale = locale.to_s
        @functions = functions
      end

      def format(message, params)
        # Input variables are the format params (implicit inputs);
        # declarations then annotate them (.input) or bind new values
        # (.local).
        env = params.to_h { |key, value| [key.to_s, value.to_s] }
        message.declarations.each do |declaration|
          case declaration[0]
          when :input
            expr = declaration[1]
            raw = env[expr.value]
            env[expr.value] = apply_function(expr, raw, env) unless raw.nil?
          when :local
            env[declaration[1]] = evaluate(declaration[2], env)
          end
        end
        format_pattern(message.pattern, env)
      end

      private

      def format_pattern(elements, env)
        out = +""
        elements.each do |element|
          if element[0] == :text
            out << element[1]
          else
            out << format_placeholder(element[1], env)
          end
        end
        out
      end

      def format_placeholder(expr, env)
        value = evaluate(expr, env)
        return "{$#{expr.value}}" if value.nil? && expr.kind == :variable
        return expr.source if value.nil?

        value
      end

      # A declaration's value: nil when its variable is unresolved.
      def evaluate(expr, env)
        raw =
          if expr.kind == :variable
            env[expr.value]
          else
            expr.value
          end
        return nil if raw.nil?

        apply_function(expr, raw.to_s, env)
      end

      def apply_function(expr, value, env)
        return value if expr.function.nil?

        callable = @functions[expr.function]
        return expr.source if callable.nil?

        options = {}
        expr.options.each do |name, option_value|
          options[name] =
            if option_value.is_a?(Array) && option_value[0] == :variable
              env[option_value[1]]
            else
              option_value
            end
        end
        options["locale"] = @locale
        callable.call(value, **options)
      rescue Rhoella::FunctionError, Rhoella::CldrError
        expr.source
      end
    end
  end
end
