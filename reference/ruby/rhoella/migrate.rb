# frozen_string_literal: true

module Rhoella
  # rhoella/rhoella#465 — ICU MessageFormat 1 → MessageFormat 2 /
  # Fluent migration.
  #
  # `Rhoella::Migrate.icu_mf1(source, format: :mf2)` parses an ICU
  # MessageFormat 1 pattern (argument placeholders `{name}` / `{0}`,
  # `number` / `date` / `time` styles and `::skeletons`,
  # `plural` / `selectordinal` / `select` with arms, `#` and
  # `offset:N`), and converts it to a MessageFormat 2 message
  # (`format: :mf2`, the primary target) or an FTL message
  # (`format: :ftl`, with an `id:`). Every construct that cannot be
  # carried over exactly is recorded in the result's loss list — a
  # `Rhoella::Migrate::Loss` with a severity (`:loss` semantic
  # difference, `:fuzzy` approximate, `:note` informational), a
  # category and a message — never silently dropped.
  #
  # The converted MF2 message parses, validates and formats through
  # `Rhoella.mf2_format` (the official-suite-tested evaluator); the
  # converted FTL message parses and formats through `Rhoella::Bundle`.
  # `docs/icu-mf1-migration.md` is the contract (the mapping tables,
  # the loss categories, the CLI), and
  # `testsuite/fuzz/icu-mf1-corpus.json` is the pinned corpus.
  module Migrate
    class Error < Rhoella::Error; end
    class SyntaxError < Error; end
    class ConversionError < Error; end

    # One conversion note. severity: :loss (a semantic difference),
    # :fuzzy (an approximation), :note (informational).
    Loss = Struct.new(:severity, :category, :message, keyword_init: true)

    # The conversion result: `text` (the MF2 or FTL message source),
    # `format` (:mf2 or :ftl), `id` (the FTL message id), `arguments`
    # (the ICU argument name → converted variable name map) and
    # `losses`.
    class Result
      attr_reader :text, :format, :id, :arguments, :losses

      def initialize(text:, format:, id: nil, arguments: {}, losses: [])
        @text = text
        @format = format
        @id = id
        @arguments = arguments
        @losses = losses
      end

      def losses?
        !@losses.empty?
      end

      def to_h
        {
          "format" => @format.to_s,
          "id" => @id,
          "text" => @text,
          "arguments" => @arguments,
          "losses" => @losses.map do |loss|
            { "severity" => loss.severity.to_s, "category" => loss.category, "message" => loss.message }
          end
        }
      end
    end

    MAX_VARIANTS = 256
    SELECT_TYPES = %w[plural select selectordinal].freeze
    PLURAL_KEYWORDS = %w[zero one two few many].freeze
    NUMBER_LITERAL = /\A-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?\z/.freeze
    FTL_ID = /\A[A-Za-z][A-Za-z0-9_-]*\z/.freeze
    MF2_NAME = /\A[A-Za-z_][A-Za-z0-9_]*\z/.freeze
    WS = [" ", "\t", "\r", "\n", "\f", "\v"].freeze

    # AST nodes of a parsed ICU MF1 message.
    Text = Struct.new(:value)
    Arm = Struct.new(:key, :pattern, keyword_init: true)
    # type: nil (a plain argument), "number", "date", "time", "plural",
    # "selectordinal", "select", "spellout", "ordinal" or an unsupported
    # ICU type kept verbatim for the loss report.
    Argument = Struct.new(:name, :type, :style, :arms, :offset, keyword_init: true)
    # `#` inside a plural/selectordinal arm: the enclosing plural's
    # argument name and offset.
    Pound = Struct.new(:argument, :offset, keyword_init: true)

    module_function

    # Convert an ICU MF1 message. format: :mf2 (default) or :ftl; id:
    # the FTL message id (default "m"). Returns a Rhoella::Migrate::Result.
    def icu_mf1(source, format: :mf2, id: "m", locale: nil)
      fmt = normalize_format(format)
      parser = Parser.new(source)
      ast = parser.parse
      if fmt == :mf2
        ToMF2.new(ast, parser_losses: parser.losses).convert
      else
        ToFTL.new(ast, parser_losses: parser.losses, id: id, locale: locale).convert
      end
    end

    def normalize_format(format)
      f = format.to_s.downcase
      return :mf2 if f == "mf2"
      return :ftl if f == "ftl"

      raise ArgumentError, "format must be mf2 or ftl (got #{format.inspect})"
    end

    # The ICU MessageFormat 1 parser: source → AST nodes. Also the
    # `Rhoella::Migrate::SyntaxError` for a malformed message.
    class Parser
      attr_reader :losses

      def initialize(source)
        @src = source.to_s
        @pos = 0
        @losses = []
      end

      def parse
        nodes = parse_pattern(plural: nil, arm: false)
        raise SyntaxError, "unexpected trailing text at offset #{@pos}" if @pos < @src.length

        nodes
      end

      private

      def note(category, message, severity: :fuzzy)
        @losses << Loss.new(severity: severity, category: category, message: message)
      end

      def skip_ws
        @pos += 1 while @pos < @src.length && WS.include?(@src[@pos])
      end

      def read_until(stops)
        start = @pos
        @pos += 1 while @pos < @src.length && !stops.include?(@src[@pos])
        @src[start...@pos]
      end

      # context `plural` is the enclosing plural's { name:, offset: } —
      # `#` is the plural number only inside a plural/selectordinal arm
      # (inherited through nested select arms; a nested plural rebinds it).
      def parse_pattern(plural:, arm:)
        nodes = []
        buf = +""
        push_text = lambda do
          unless buf.empty?
            nodes << Text.new(buf.dup)
            buf = +""
          end
        end
        while @pos < @src.length
          c = @src[@pos]
          case c
          when "'"
            parse_quote(buf, plural)
          when "{"
            push_text.call
            nodes << parse_argument(plural: plural)
          when "}"
            if arm
              @pos += 1
              push_text.call
              return nodes
            end

            note("stray-brace", "an unmatched '}' was kept as literal text")
            buf << "}"
            @pos += 1
          when "#"
            if plural
              push_text.call
              nodes << Pound.new(argument: plural[:name], offset: plural[:offset])
            else
              buf << "#"
            end
            @pos += 1
          else
            buf << c
            @pos += 1
          end
        end
        raise SyntaxError, "unterminated message arm (missing '}')" if arm

        push_text.call
        nodes
      end

      # ICU apostrophe quoting: `''` is a literal apostrophe; a single
      # quote before `{` or `}` (or `#` inside a plural) opens a quoted
      # literal that ends at the next single quote; any other quote is a
      # literal apostrophe.
      def parse_quote(buf, plural)
        nxt = @src[@pos + 1]
        if nxt == "'"
          buf << "'"
          @pos += 2
        elsif nxt == "{" || nxt == "}" || (plural && nxt == "#")
          @pos += 1
          close = @src.index("'", @pos)
          if close
            buf << @src[@pos...close]
            @pos = close + 1
          else
            buf << @src[@pos..]
            @pos = @src.length
            note("unterminated-quote", "an unterminated quote runs to the end of the pattern")
          end
        else
          buf << "'"
          @pos += 1
        end
      end

      def parse_argument(plural:)
        @pos += 1
        name = read_until([",", "}", "{"]).strip
        raise SyntaxError, "empty argument name" if name.empty?
        raise SyntaxError, "unterminated argument {#{name}" if @pos >= @src.length

        c = @src[@pos]
        if c == "}"
          @pos += 1
          return Argument.new(name: name)
        end
        raise SyntaxError, "expected ',' or '}' after {#{name}" if c == "{"

        @pos += 1
        type = read_until([",", "{", "}"]).strip.downcase
        raise SyntaxError, "empty argument type in {#{name}}" if type.empty?
        raise SyntaxError, "unterminated argument {#{name}" if @pos >= @src.length

        if @src[@pos] == "}"
          @pos += 1
          return Argument.new(name: name, type: type)
        end
        raise SyntaxError, "expected ',' before the style of {#{name}}" if @src[@pos] == "{"

        @pos += 1
        if SELECT_TYPES.include?(type)
          parse_select_style(name, type, plural)
        else
          style = read_until(["}"]).strip
          raise SyntaxError, "unterminated argument {#{name}" if @pos >= @src.length
          raise SyntaxError, "unexpected '{' in the style of {#{name}" if style.include?("{")

          @pos += 1
          Argument.new(name: name, type: type, style: style)
        end
      end

      def parse_select_style(name, type, outer_plural)
        offset = nil
        skip_ws
        if (m = /\Aoffset\s*:\s*(\d+)/.match(@src[@pos..]))
          offset = m[1].to_i
          @pos += m[0].length
        end
        arms = []
        plural_ctx =
          if type == "select"
            outer_plural
          else
            { name: name, offset: offset || 0 }
          end
        loop do
          skip_ws
          raise SyntaxError, "unterminated #{type} argument {#{name}" if @pos >= @src.length

          if @src[@pos] == "}"
            @pos += 1
            break
          end
          key = read_until(WS + ["{", "}"]).strip
          raise SyntaxError, "expected an arm selector in {#{name}, #{type}}" if key.empty?

          skip_ws
          unless @src[@pos] == "{"
            raise SyntaxError, "expected '{' after the selector #{key.inspect} in {#{name}}"
          end

          @pos += 1
          pattern = parse_pattern(plural: plural_ctx, arm: true)
          arms << Arm.new(key: key, pattern: pattern)
        end
        raise SyntaxError, "#{type} argument {#{name}} has no arms" if arms.empty?

        Argument.new(name: name, type: type, arms: arms, offset: offset)
      end
    end

    # Shared converter state: the argument-name → variable map (valid
    # MF2/FTL names kept, numeric arguments become `arg<N>`, other names
    # are sanitized; collisions get a numeric suffix), and the loss list.
    class Converter
      attr_reader :losses, :vars

      def initialize(ast, parser_losses: [], id: nil)
        @ast = ast
        @id = id
        @losses = parser_losses.dup
        @vars = {}
        @taken = {}
        assign_variables(ast, [])
      end

      def loss(category, message, severity: :loss)
        @losses << Loss.new(severity: severity, category: category, message: message)
      end

      private

      def assign_variables(node, seen)
        case node
        when Array
          order = []
          node.each do |n|
            if n.is_a?(Argument) && !order.include?(n.name)
              order << n.name
              assign_one(n.name)
            end
          end
          node.each do |n|
            walk_arms(n) { |arm| assign_variables(arm.pattern, seen) }
          end
        end
        seen
      end

      def walk_arms(node, &blk)
        return unless node.is_a?(Argument) && node.arms

        node.arms.each(&blk)
      end

      def assign_one(name)
        return if @vars.key?(name)

        base =
          if MF2_NAME.match?(name)
            name
          elsif name.match?(/\A\d+\z/)
            "arg#{name}"
          else
            sanitized = name.gsub(/[^A-Za-z0-9_]+/, "_").gsub(/\A_+|_+\z/, "")
            sanitized = "arg_#{sanitized}" unless MF2_NAME.match?(sanitized)
            sanitized
          end
        candidate = base
        n = 2
        while @taken[candidate]
          candidate = "#{base}_#{n}"
          n += 1
        end
        @taken[candidate] = true
        @vars[name] = candidate
      end
    end

    # The MessageFormat 2 converter: the primary target.
    #
    # Simple patterns convert directly; a message with any
    # plural/select/selectordinal compiles to a complex message with
    # `.input` declarations, `.local` offset values and one `.match`
    # over all selectors (nested selects expand to multi-selector
    # variant tuples — MF2 permits one `.match` per message).
    class ToMF2 < Converter
      def initialize(ast, parser_losses: [])
        super(ast, parser_losses: parser_losses)
        @inputs = {}
        @input_order = []
        @local_order = []
        @locals = {}
        @offset_locals = {}
        @selectors = []
        @selector_ids = {}
        @variant_count = 0
      end

      def convert
        if selects?(@ast)
          variants = expand(@ast, {})
          raise ConversionError,
                "select expansion produces #{variants.length} variants (limit #{MAX_VARIANTS})" if variants.length > MAX_VARIANTS

          text = render_match(variants)
        else
          body = compile_plain(@ast)
          text = simple_safe?(body) ? body : "{{#{body}}}"
        end
        Result.new(text: text, format: :mf2, id: nil, arguments: @vars.dup, losses: @losses)
      end

      private

      # ---- selection expansion ------------------------------------------

      def selects?(nodes)
        nodes.any? do |n|
          n.is_a?(Argument) && (SELECT_TYPES.include?(n.type) ||
            (n.arms && n.arms.any? { |a| selects?(a.pattern) }))
        end
      end

      def selectable?(node)
        node.is_a?(Argument) && SELECT_TYPES.include?(node.type)
      end

      def expand(nodes, keymap)
        idx = nodes.index { |n| selectable?(n) }
        return [{ keymap: keymap, nodes: nodes }] if idx.nil?

        node = nodes[idx]
        entries = selector_entries(node)
        entries.each do |entry|
          unless @selector_ids[entry[:id]]
            @selector_ids[entry[:id]] = true
            @selectors << entry
          end
          register_selector(entry)
        end
        out = []
        expand_arms(node, entries).each do |keys, arm|
          spliced = nodes[0...idx] + arm.pattern + nodes[(idx + 1)..]
          km = keymap.dup
          entries.each_with_index { |entry, i| km[entry[:id]] = keys[i] }
          out.concat(expand(spliced, km))
          break if out.length > MAX_VARIANTS
        end
        out
      end

      def selector_entries(node)
        var = @vars[node.name]
        case node.type
        when "select"
          [{ id: "#{node.object_id}:0", var: var, kind: :string }]
        when "selectordinal"
          off = node.offset.to_i
          if off.positive?
            loss("selectordinal-offset",
                 "ICU selectordinal with offset:#{off}: MF2 :offset selects plural categories, so the ordinal categories are " \
                 "selected on the unadjusted value (and # renders the offset-adjusted number)")
            offset_local(var, off) if off <= 99
          end
          [{ id: "#{node.object_id}:0", var: var, kind: :ordinal }]
        else
          off = node.offset.to_i
          if off.zero?
            [{ id: "#{node.object_id}:0", var: var, kind: :plural }]
          elsif off > 99
            loss("offset-too-large",
                 "ICU plural offset:#{off} exceeds the :offset option's 0-99 range (the offset is dropped)")
            [{ id: "#{node.object_id}:0", var: var, kind: :plural }]
          else
            local = offset_local(var, off)
            [{ id: "#{node.object_id}:0", var: var, kind: :plural },
             { id: "#{node.object_id}:1", var: local, kind: :plural, local: true }]
          end
        end
      end

      def offset_local(var, off)
        key = [var, off]
        @offset_locals[key] ||= begin
          name = "#{var}_off"
          n = 2
          while @taken[name]
            name = "#{var}_off#{n}"
            n += 1
          end
          @taken[name] = true
          @local_order << name
          @locals[name] = "{$#{var} :offset subtract=#{off}}"
          name
        end
      end

      def register_selector(entry)
        return if entry[:local]

        var = entry[:var]
        decl =
          case entry[:kind]
          when :string then "string"
          when :ordinal then "number select=ordinal"
          else "number"
          end
        if (existing = @inputs[var])
          return if existing == decl

          loss("conflicting-selector-annotation",
               "variable $#{var} is used as both a #{existing.split(' ').first} and a #{decl.split(' ').first} " \
               "selector; the first annotation is kept")
        else
          @inputs[var] = decl
          @input_order << var
        end
      end

      # One plural/select argument's arms → [[keys, arm], ...] with MF2
      # variant keys; unknown plural categories and duplicate arms are
      # dropped with a loss, a missing `other` arm gets an empty
      # catch-all.
      def expand_arms(node, entries)
        out = []
        seen = {}
        have_catchall = false
        (node.arms || []).each do |arm|
          pair = arm_keys(node, arm.key, entries)
          next if pair.nil?

          keys, dedupe = pair
          if seen[dedupe]
            loss("duplicate-arm-key", "duplicate #{node.type} arm #{arm.key.inspect} is ignored")
            next
          end
          seen[dedupe] = true
          have_catchall = true if dedupe == [:other]
          out << [keys, arm]
        end
        unless have_catchall
          loss("missing-other-arm", "#{node.type} argument {#{node.name}} has no 'other' arm; an empty catch-all arm was added")
          out << [entries.length == 2 ? ["*", "*"] : ["*"], Arm.new(key: "other", pattern: [])]
        end
        out
      end

      def arm_keys(node, key, entries)
        two = entries.length == 2
        if node.type == "select"
          return [["*"], [:other]] if key == "other"

          return [[mf2_key(key)], [:cat, key]]
        end

        if key.start_with?("=")
          num = key[1..]
          unless NUMBER_LITERAL.match?(num)
            loss("bad-exact-key", "#{node.type} arm key #{key.inspect} is not a numeric literal (arm dropped)")
            return nil
          end
          return [two ? [num, "*"] : [num], [:exact, num]]
        end
        return [two ? ["*", "*"] : ["*"], [:other]] if key == "other"
        return [two ? ["*", key] : [key], [:cat, key]] if PLURAL_KEYWORDS.include?(key)

        loss("unknown-plural-category",
             "#{node.type} arm key #{key.inspect} is not an MF2 number keyword (arm dropped)")
        nil
      end

      def mf2_key(key)
        return key if key.match?(/\A[A-Za-z0-9_.+-]+\z/)

        "|#{key.gsub(/[\\|{}]/) { |c| "\\#{c}" }}|"
      end

      def render_match(variants)
        lines = []
        @input_order.each { |var| lines << ".input {$#{var} :#{@inputs[var]}}" }
        @local_order.each { |name| lines << ".local $#{name} = #{@locals[name]}" }
        lines << ".match #{@selectors.map { |e| "$#{e[:var]}" }.join(' ')}"
        variants.each do |variant|
          keys = @selectors.map { |e| variant[:keymap][e[:id]] || "*" }
          lines << "#{keys.join(' ')} {{#{compile_plain(variant[:nodes])}}}"
        end
        lines.join("\n")
      end

      # ---- plain pattern compilation ------------------------------------

      def simple_safe?(body)
        !body.lstrip.start_with?(".input", ".local", ".match", "{{")
      end

      MF2_TEXT_ESCAPES = { "\\" => "\\\\", "{" => "\\{", "}" => "\\}" }.freeze

      def escape_text(value)
        value.gsub(/[\\{}]/) { |c| MF2_TEXT_ESCAPES[c] }
      end

      def compile_plain(nodes)
        nodes.map do |n|
          case n
          when Text then escape_text(n.value)
          when Pound then pound_text(n)
          when Argument then compile_argument(n)
          else ""
          end
        end.join
      end

      def pound_text(node)
        var = @vars[node.argument]
        off = node.offset.to_i
        if off.positive? && off <= 99
          "{$#{offset_local(var, off)}}"
        else
          "{$#{var}}"
        end
      end

      def compile_argument(node)
        var = @vars[node.name]
        case node.type
        when nil then "{$#{var}}"
        when "number" then compile_number(var, node.style)
        when "date" then compile_date(var, node.style)
        when "time" then compile_time(var, node.style)
        when "spellout" then "{$#{var} :spellout}"
        when "ordinal" then "{$#{var} :ordinal}"
        else
          loss("unsupported-type",
               "ICU argument type #{node.type.inspect} has no MessageFormat 2 equivalent (converted to a plain placeholder {$#{var}})")
          "{$#{var}}"
        end
      end

      def compile_number(var, style)
        s = style.to_s.strip
        return "{$#{var} :number}" if s.empty? || s == "decimal"
        return "{$#{var} :integer}" if s == "integer"
        return "{$#{var} :percent}" if s == "percent"

        if s == "currency"
          loss("currency-without-code",
               "ICU {n, number, currency} carries no currency code; MF2 :currency requires currency=XXX (converted to :number)")
          return "{$#{var} :number}"
        end
        return compile_number_skeleton(var, s[2..].strip) if s.start_with?("::")

        loss("custom-number-pattern",
             "ICU numeric pattern #{s.inspect} cannot be expressed as :number options (converted to :number)")
        "{$#{var} :number}"
      end

      def compile_number_skeleton(var, skeleton)
        func = "number"
        opts = []
        skeleton.split(/\s+/).reject(&:empty?).each do |tok|
          case tok
          when /\Acurrency\/([A-Za-z]{3})\z/
            func = "currency"
            opts << ["currency", Regexp.last_match(1).upcase]
          when "percent"
            func = "percent"
          when /\A\.([0#]+)\z/
            pat = Regexp.last_match(1)
            zeros = pat.count("0")
            opts << ["minimumFractionDigits", zeros] if zeros.positive?
            opts << ["maximumFractionDigits", pat.length]
          when /\A0+\z/
            opts << ["minimumIntegerDigits", tok.length]
          when "sign-always" then opts << ["signDisplay", "always"]
          when "sign-never" then opts << ["signDisplay", "never"]
          when "sign-except-zero" then opts << ["signDisplay", "exceptZero"]
          when "group-off" then opts << ["useGrouping", "false"]
          when "group-on", "group-on-always"
            nil
          when /\Acompact-(?:short|long)\z/
            loss("notation-unsupported",
                 "ICU number skeleton token #{tok.inspect}: MF2 :number has no notation option (converted without compact notation)")
          when "scientific", "engineering"
            loss("notation-unsupported",
                 "ICU number skeleton token #{tok.inspect}: MF2 :number has no notation option (converted without #{tok} notation)")
          else
            loss("skeleton-token-unsupported", "ICU number skeleton token #{tok.inspect} is not supported (ignored)", severity: :fuzzy)
          end
        end
        suffix = opts.empty? ? "" : " " + opts.map { |k, v| "#{k}=#{v}" }.join(" ")
        "{$#{var} :#{func}#{suffix}}"
      end

      def compile_date(var, style)
        s = style.to_s.strip
        case s
        when ""
          loss("date-default",
               "ICU {d, date} with no style maps to the CLDR numeric short date (length=short, the FormatJS default); ICU4J's DEFAULT date style is medium",
               severity: :note)
          "{$#{var} :date length=short}"
        when "short"
          loss("date-short-year",
               "ICU date 'short' uses a two-digit year; MF2 :date length=short renders the CLDR short skeleton (four-digit year in en)",
               severity: :fuzzy)
          "{$#{var} :date length=short}"
        when "medium" then "{$#{var} :date length=medium}"
        when "long" then "{$#{var} :date length=long}"
        when "full"
          loss("date-full-weekday",
               "ICU date 'full' has a long weekday; the MF2 :date long weekday field is not in the CLDR availableFormats table here — the long date renders without the weekday (use format: :ftl for the exact 'full' date)",
               severity: :fuzzy)
          "{$#{var} :date fields=year-month-day-weekday length=long}"
        else
          return compile_date_skeleton(var, s[2..].strip) if s.start_with?("::")

          loss("unknown-date-style", "ICU date style #{s.inspect} is not supported (converted to :date)", severity: :fuzzy)
          "{$#{var} :date}"
        end
      end

      def compile_time(var, style)
        s = style.to_s.strip
        case s
        when "short" then "{$#{var} :time precision=minute}"
        when "", "medium" then "{$#{var} :time precision=second}"
        when "long"
          loss("time-zone-name",
               "ICU time 'long' includes a short time-zone name; MF2 :time does not render zone names (converted without the zone; format: :ftl renders it)",
               severity: :fuzzy)
          "{$#{var} :time precision=second timeZoneStyle=short}"
        when "full"
          loss("time-zone-name",
               "ICU time 'full' includes a long time-zone name; MF2 :time does not render zone names (converted without the zone; format: :ftl renders it)",
               severity: :fuzzy)
          "{$#{var} :time precision=second timeZoneStyle=long}"
        else
          return compile_date_skeleton(var, s[2..].strip) if s.start_with?("::")

          loss("unknown-time-style", "ICU time style #{s.inspect} is not supported (converted to :time)", severity: :fuzzy)
          "{$#{var} :time}"
        end
      end

      # An ICU skeleton (`::yyyyMMMd`, `::Hm`) mapped to the MF2
      # :date/:time fields + length / precision + hour12 options.
      def compile_date_skeleton(var, skeleton)
        fields = skeleton_fields(skeleton)
        if fields.nil? || fields.empty?
          loss("skeleton-token-unsupported", "ICU date/time skeleton #{skeleton.inspect} could not be parsed (converted to :date)", severity: :fuzzy)
          return "{$#{var} :date}"
        end
        time_letters = fields.keys & %w[H h j m s]
        if time_letters.any?
          return compile_time_skeleton(var, skeleton, fields)
        end

        letters = fields.keys.sort
        mw = fields["M"].to_i
        ew = fields["E"].to_i
        length =
          if mw >= 4 || ew >= 4 then "long"
          elsif mw == 3 || ew == 3 then "medium"
          else "short"
          end
        out =
          if letters.include?("y") && letters.include?("M") && letters.include?("d") && letters.include?("E")
            "{$#{var} :date fields=year-month-day-weekday length=#{length}}"
          elsif letters.include?("y") && letters.include?("M") && letters.include?("d")
            "{$#{var} :date length=#{length}}"
          elsif letters.include?("M") && letters.include?("d") && letters.include?("E")
            "{$#{var} :date fields=month-day-weekday length=#{length}}"
          elsif letters.include?("M") && letters.include?("d")
            "{$#{var} :date fields=month-day length=#{length}}"
          elsif letters.include?("E") && letters.include?("d")
            "{$#{var} :date fields=day-weekday length=#{length}}"
          elsif letters == ["E"]
            "{$#{var} :date fields=weekday length=#{length}}"
          else
            loss("skeleton-token-unsupported",
                 "ICU date skeleton #{skeleton.inspect} has no MF2 :date fields equivalent (converted to the :date default)",
                 severity: :fuzzy)
            return "{$#{var} :date}"
          end
        loss("date-skeleton-weekday-long",
             "ICU date skeleton #{skeleton.inspect}: the long weekday renders without the weekday in MF2 :date",
             severity: :fuzzy) if length == "long" && ew.positive?
        out
      end

      def compile_time_skeleton(var, skeleton, fields)
        letters = fields.keys
        precision =
          if letters.include?("s") then "second"
          elsif letters.include?("m") then "minute"
          elsif letters.include?("H") || letters.include?("h") || letters.include?("j") then "hour"
          else "minute"
          end
        unless letters.include?("H") || letters.include?("h") || letters.include?("j") || letters.include?("m")
          loss("skeleton-token-unsupported",
               "ICU time skeleton #{skeleton.inspect} has no MF2 :time equivalent (converted to precision=#{precision})",
               severity: :fuzzy)
        end
        hour12 =
          if fields.key?("H") then " hour12=false"
          elsif fields.key?("h") then " hour12=true"
          else ""
          end
        "{$#{var} :time precision=#{precision}#{hour12}}"
      end

      # Skeleton string → { letter => count } (nil when empty).
      def skeleton_fields(skeleton)
        out = {}
        skeleton.scan(/([A-Za-z])(\1*)/).each do |letter, repeats|
          out[letter] = 1 + repeats.length
        end
        out
      end
    end

    # The Fluent (FTL) converter: one `id = pattern` message. FTL
    # selects nest directly (no variant expansion); `#` becomes
    # `{ NUMBER($n) }`; ICU offsets and ordinal selection have no
    # Fluent equivalent and are recorded as losses.
    class ToFTL < Converter
      def initialize(ast, parser_losses: [], id: "m", locale: nil)
        super(ast, parser_losses: parser_losses, id: id)
        @id = id.to_s
        unless FTL_ID.match?(@id) && !@id.start_with?("-")
          raise ArgumentError, "invalid FTL message id #{id.inspect} (want [A-Za-z][A-Za-z0-9_-]*)"
        end
        @locale = locale
      end

      def convert
        body = protect_leading_ws(emit_nodes(@ast, base: 0))
        text = "#{@id} = #{body}\n"
        Result.new(text: text, format: :ftl, id: @id, arguments: @vars.dup, losses: @losses)
      end

      private

      FTL_TEXT_ESCAPES = {
        "{" => '{"{"}', "}" => '{"}"}', "\n" => '{"\u000A"}', "\r" => '{"\u000D"}'
      }.freeze

      def escape_ftl_text(value)
        value.gsub(/[{}]|\n|\r/) { |c| FTL_TEXT_ESCAPES[c] }
      end

      # Fluent strips the whitespace after `=` and after a variant key,
      # so leading whitespace becomes string-literal placeables.
      def protect_leading_ws(content)
        return content if content.empty?

        if (m = /\A[ \t]+/.match(content))
          ws = m[0]
          literal = ws.each_char.map { |c| c == " " ? '{" "}' : '{"\\u0009"}' }.join
          literal + content[ws.length..]
        else
          content
        end
      end

      def ftl_string(value)
        escaped = value.to_s.gsub(/[\\"]/) { |c| "\\#{c}" }
                         .gsub(/[\u0000-\u001f]/) { |c| format("\\u%04X", c.ord) }
        "\"#{escaped}\""
      end

      def emit_nodes(nodes, base:)
        out = +""
        nodes.each do |n|
          case n
          when Text then out << escape_ftl_text(n.value)
          when Pound
            var = @vars[n.argument]
            out << "{ NUMBER($#{var}) }"
          when Argument
            if SELECT_TYPES.include?(n.type)
              out << emit_select(n, base: base)
            else
              out << emit_argument(n)
            end
          end
        end
        out
      end

      def emit_select(node, base:)
        var = @vars[node.name]
        if node.type == "selectordinal"
          loss("selectordinal-ftl",
               "Fluent select matches cardinal plural categories only; ICU selectordinal {#{node.name}} is emitted as a select " \
               "whose ordinal-only arms will not match")
        end
        if node.offset.to_i.positive?
          loss("plural-offset",
               "ICU plural offset:#{node.offset} has no Fluent equivalent; arm selection and # use the unadjusted number")
        end
        arms, have_catchall = ftl_arms(node)
        unless have_catchall
          loss("missing-other-arm", "#{node.type} argument {#{node.name}} has no 'other' arm; an empty catch-all arm was added")
          arms << ["other", Arm.new(key: "other", pattern: []), true]
        end
        lines = ["{ $#{var} ->"]
        arms.each do |key, arm, default|
          content = protect_leading_ws(emit_nodes(arm.pattern, base: base + 4))
          prefix =
            if default
              (" " * (base + 3)) + "*[other]"
            else
              (" " * (base + 4)) + "[#{ftl_variant_key(key)}]"
            end
          lines << (content.empty? ? prefix : "#{prefix} #{content}")
        end
        lines << ((" " * base) + "}")
        lines.join("\n")
      end

      def ftl_arms(node)
        out = []
        seen = {}
        catchall = false
        (node.arms || []).each do |arm|
          key = arm.key
          if node.type == "select"
            if key == "other"
              if catchall
                loss("duplicate-arm-key", "duplicate select arm \"other\" is ignored")
                next
              end
              catchall = true
              out << ["other", arm, true]
            else
              if seen[[:cat, key]]
                loss("duplicate-arm-key", "duplicate select arm #{key.inspect} is ignored")
                next
              end
              seen[[:cat, key]] = true
              out << [key, arm, false]
            end
          elsif key.start_with?("=")
            num = key[1..]
            unless NUMBER_LITERAL.match?(num)
              loss("bad-exact-key", "#{node.type} arm key #{key.inspect} is not a numeric literal (arm dropped)")
              next
            end
            if seen[[:exact, num]]
              loss("duplicate-arm-key", "duplicate #{node.type} arm #{key.inspect} is ignored")
              next
            end
            seen[[:exact, num]] = true
            out << [num, arm, false]
          elsif key == "other"
            if catchall
              loss("duplicate-arm-key", "duplicate #{node.type} arm \"other\" is ignored")
              next
            end
            catchall = true
            out << ["other", arm, true]
          elsif PLURAL_KEYWORDS.include?(key)
            if seen[[:cat, key]]
              loss("duplicate-arm-key", "duplicate #{node.type} arm #{key.inspect} is ignored")
              next
            end
            seen[[:cat, key]] = true
            out << [key, arm, false]
          else
            loss("unknown-plural-category",
                 "#{node.type} arm key #{key.inspect} is not a CLDR plural keyword (arm dropped)")
          end
        end
        [out, catchall]
      end

      def ftl_variant_key(key)
        return key if key.match?(/\A[A-Za-z][A-Za-z0-9_-]*\z/) || key.match?(/\A-?\d+(?:\.\d+)?\z/)

        loss("variant-key-quoting",
             "select key #{key.inspect} is not an FTL identifier; it is emitted as a quoted string literal key " \
             "(the rhoella Fluent engine matches identifier and number variant keys only)")
        ftl_string(key)
      end

      def emit_argument(node)
        var = @vars[node.name]
        case node.type
        when nil then "{$#{var}}"
        when "number" then ftl_number(var, node.style)
        when "date" then ftl_date(var, node.style)
        when "time" then ftl_time(var, node.style)
        when "spellout" then "{ SPELLOUT($#{var}) }"
        when "ordinal" then "{ ORDINAL($#{var}) }"
        else
          loss("unsupported-type",
               "ICU argument type #{node.type.inspect} has no Fluent function equivalent (converted to a plain placeholder {$#{var}})")
          "{$#{var}}"
        end
      end

      def ftl_call(name, var, args)
        args = args + ["locale: #{ftl_string(@locale)}"] if @locale
        args.empty? ? "{ #{name}($#{var}) }" : "{ #{name}($#{var}, #{args.join(', ')}) }"
      end

      def ftl_number(var, style)
        s = style.to_s.strip
        return ftl_call("NUMBER", var, []) if s.empty? || s == "decimal"
        case s
        when "integer" then ftl_call("NUMBER", var, ["maximumFractionDigits: 0"])
        when "percent" then ftl_call("NUMBER", var, ['style: "percent"'])
        when "currency"
          loss("currency-without-code",
               "ICU {n, number, currency} carries no currency code (converted to plain NUMBER)")
          ftl_call("NUMBER", var, [])
        else
          return ftl_number_skeleton(var, s[2..].strip) if s.start_with?("::")

          loss("custom-number-pattern",
               "ICU numeric pattern #{s.inspect} cannot be expressed as NUMBER options (converted to plain NUMBER)")
          ftl_call("NUMBER", var, [])
        end
      end

      def ftl_number_skeleton(var, skeleton)
        args = []
        skeleton.split(/\s+/).reject(&:empty?).each do |tok|
          case tok
          when /\Acurrency\/([A-Za-z]{3})\z/
            args.concat(['style: "currency"', "currency: #{ftl_string(Regexp.last_match(1).upcase)}"])
          when "percent"
            args << 'style: "percent"'
          when /\A\.([0#]+)\z/
            pat = Regexp.last_match(1)
            zeros = pat.count("0")
            args << "minimumFractionDigits: #{zeros}" if zeros.positive?
            args << "maximumFractionDigits: #{pat.length}"
          when /\A0+\z/
            args << "minimumIntegerDigits: #{tok.length}"
          when "sign-always" then args << 'signDisplay: "always"'
          when "sign-never" then args << 'signDisplay: "never"'
          when "sign-except-zero" then args << 'signDisplay: "exceptZero"'
          when "group-off" then args << 'useGrouping: "false"'
          when "group-on", "group-on-always"
            args << 'useGrouping: "always"'
          when "compact-short"
            args.concat(['notation: "compact"', 'compactDisplay: "short"'])
          when "compact-long"
            args.concat(['notation: "compact"', 'compactDisplay: "long"'])
          when "scientific" then args << 'notation: "scientific"'
          when "engineering" then args << 'notation: "engineering"'
          else
            loss("skeleton-token-unsupported", "ICU number skeleton token #{tok.inspect} is not supported (ignored)", severity: :fuzzy)
          end
        end
        ftl_call("NUMBER", var, args)
      end

      def ftl_date(var, style)
        s = style.to_s.strip
        case s
        when "" then ftl_call("DATETIME", var, [])
        when "short", "medium", "long", "full"
          ftl_call("DATETIME", var, ["dateStyle: #{ftl_string(s)}"])
        else
          return ftl_date_skeleton(var, s[2..].strip) if s.start_with?("::")

          loss("unknown-date-style", "ICU date style #{s.inspect} is not supported (converted to DATETIME($#{var}))", severity: :fuzzy)
          ftl_call("DATETIME", var, [])
        end
      end

      def ftl_time(var, style)
        s = style.to_s.strip
        case s
        when "short" then ftl_call("DATETIME", var, ['timeStyle: "short"'])
        when "", "medium", "long", "full"
          style = s.empty? ? "medium" : s
          ftl_call("DATETIME", var, ["timeStyle: #{ftl_string(style)}"])
        else
          if s.start_with?("::")
            fields = skeleton_fields(s[2..].strip)
            return ftl_time_skeleton(var, s[2..].strip, fields) if fields
          end
          loss("unknown-time-style", "ICU time style #{s.inspect} is not supported (converted to timeStyle short)", severity: :fuzzy)
          ftl_call("DATETIME", var, ['timeStyle: "short"'])
        end
      end

      MONTH_NAMES = { 1 => "numeric", 2 => "2-digit", 3 => "short", 4 => "long", 5 => "long" }.freeze

      def ftl_date_skeleton(var, skeleton)
        fields = skeleton_fields(skeleton)
        if fields.nil? || fields.empty?
          loss("skeleton-token-unsupported", "ICU date skeleton #{skeleton.inspect} could not be parsed (converted to DATETIME($#{var}))", severity: :fuzzy)
          return ftl_call("DATETIME", var, [])
        end
        if (fields.keys & %w[H h j m s]).any?
          return ftl_time_skeleton(var, skeleton, fields)
        end

        args = []
        args << "era: \"long\"" if fields.key?("G")
        args << "year: #{ftl_string(fields["y"] == 2 ? "2-digit" : "numeric")}" if fields.key?("y")
        args << "month: #{ftl_string(MONTH_NAMES[fields["M"].clamp(1, 4)])}" if fields.key?("M")
        args << "day: #{ftl_string(fields["d"] == 2 ? "2-digit" : "numeric")}" if fields.key?("d")
        if fields.key?("E")
          args << "weekday: #{ftl_string(fields["E"] >= 4 ? "long" : "short")}"
        end
        if args.empty?
          loss("skeleton-token-unsupported", "ICU date skeleton #{skeleton.inspect} has no DATETIME component mapping (converted to DATETIME($#{var}))", severity: :fuzzy)
          return ftl_call("DATETIME", var, [])
        end
        ftl_call("DATETIME", var, args)
      end

      def ftl_time_skeleton(var, skeleton, fields)
        args = []
        hour = fields.key?("H") || fields.key?("h") || fields.key?("j")
        if hour
          args << 'hour: "numeric"'
          args << 'hour12: "false"' if fields.key?("H")
          args << 'hour12: "true"' if fields.key?("h")
        end
        args << 'minute: "numeric"' if fields.key?("m")
        args << 'second: "numeric"' if fields.key?("s")
        if args.empty?
          loss("skeleton-token-unsupported", "ICU time skeleton #{skeleton.inspect} has no DATETIME component mapping (converted to timeStyle short)", severity: :fuzzy)
          return ftl_call("DATETIME", var, ['timeStyle: "short"'])
        end
        ftl_call("DATETIME", var, args)
      end

      def skeleton_fields(skeleton)
        out = {}
        skeleton.scan(/([A-Za-z])(\1*)/).each do |letter, repeats|
          out[letter] = 1 + repeats.length
        end
        out
      end
    end
  end
end
