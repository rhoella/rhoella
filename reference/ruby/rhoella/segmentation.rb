# frozen_string_literal: true

module Rhoella
  # Unicode text segmentation (rhoella/rhoella#442): the UAX #29
  # extended grapheme-cluster, word and sentence boundaries and the
  # UAX #14 line-break opportunities, evaluated directly from the
  # sealed CLDR rule chains (rhoella-cldr data/segmentation-rules.json
  # — the CLDR 49 common/segments/*.xml rulesets) over the sealed
  # Unicode property tables (data/unicode-properties.json, UCD 18.0.0).
  # No ICU: the rules and the properties are data.
  #
  # Public surfaces (rhoella.rb): Rhoella.grapheme_boundaries,
  # word_boundaries, sentence_boundaries, line_break_opportunities and
  # segment. Boundaries are Unicode scalar-value (code point) offsets
  # into the text — the Ruby/Python character index — so an astral
  # character (an emoji, a CJK extension-B ideograph) counts as one and
  # text[0...offset] slices at a boundary.
  #
  # == The rule notation (TR35 Part 5, Segmentations)
  #
  # A ruleset is an ordered list of `$name = pattern` variable
  # definitions (evaluated in order: a later definition of the same id
  # redefines the name and may reference the previous value) and an
  # ordered rule list. A boundary rule carries exactly one marker: `÷`
  # (break allowed) or `×` (no break); the pattern left of the marker
  # must match a suffix of the text before the boundary and the pattern
  # right of it a prefix starting at the boundary. The rules are
  # evaluated in numeric id order — as a decimal number, so 8 < 8.1 < 9
  # < 15.3 < 15.11 — and the first match decides. Start-of-text ÷ and
  # ÷ end-of-text are implicit; when no rule matches the implicit
  # Any ÷ Any breaks.
  #
  # A locale section appends its variable definitions to the root
  # variables and merges its rules by id (a later definition wins),
  # then the merged chain is evaluated in numeric id order. The locale
  # is resolved through the subtag ladder; a locale with no override
  # section uses the root chain unchanged.
  #
  # Patterns: `|` alternation, `( )` grouping, `*` `+` `?` quantifiers,
  # `[ ... ]` UnicodeSet (union by juxtaposition; `&` intersection and
  # `-` difference left to right; leading `^` complement; nested sets;
  # `$name` variable references; `\p{...}` / `\P{...}` property escapes;
  # `\uXXXX` escapes; literal characters), bare `\p{...}`, `.` (any
  # character), `^` (the start-of-text anchor — `$sot` is defined as it
  # in the line ruleset) and the `(?!.)` end-of-text lookahead (`$eot`
  # in the line ruleset). An undefined variable reference is the empty
  # set — CLDR 49.1's ja word rules reference an undefined `$FE`, so
  # `$FE*` matches empty and the ja rules reduce to their base classes.
  #
  # == The two transform rules (UAX #29 §6.2, UAX #14 LB9/LB10)
  #
  #   (?<X>[^SEP]) (IGN)* → ${X}    the ignore rule: X (IGN)* is treated
  #                                 as X. At the rule's position the
  #                                 pair rule (¬SEP) × IGN marks every
  #                                 boundary before an ignore character
  #                                 attached to a base as no-break; every
  #                                 rule after it sees each attached
  #                                 ignore character as its base character.
  #                                 (Rules before the ignore rule — UAX
  #                                 #29's WB3c ZWJ × ExtPict and WB3d
  #                                 WSegSpace × WSegSpace, UAX #14's LB8a
  #                                 ZWJ × — read the raw classes.)
  #   ( $CM | $ZWJ ) → A            the remap rule: an ignore character
  #                                 no base absorbed (at the start of the
  #                                 text or after a SEP character) is
  #                                 treated as class A (= AL) by the later
  #                                 rules.
  #
  # Compiled rulesets live in the per-thread Rhoella::Context (the
  # segmentation surface's memo under :cldr, so reset!/data_path= drops
  # them); the sealed artifacts are read through Rhoella::Cldr's Data
  # layer.
  module Segmentation
    KINDS = %w[grapheme word sentence line].freeze

    # The kind argument aliases (symbols or strings accepted).
    KIND_ALIASES = {
      "grapheme" => "grapheme", "graphemes" => "grapheme",
      "grapheme_cluster" => "grapheme", "grapheme_clusters" => "grapheme",
      "word" => "word", "words" => "word",
      "sentence" => "sentence", "sentences" => "sentence",
      "line" => "line", "lines" => "line"
    }.freeze

    # The last Unicode scalar value.
    MAX_CP = 0x10FFFF

    # The remap target aliases: CLDR writes the LB10 target as the
    # letter A — UAX #14's "treat as AL" (the $AL variable).
    REMAP_TARGETS = { "A" => "AL" }.freeze

    # The code point a remapped position is classified as: a plain
    # Latin letter (Line_Break=AL, gc=Ll, East_Asian_Width=Na — none of
    # the other properties the line rules test), so every rule atom
    # sees the remapped character as an ordinary AL character.
    REMAP_REPRESENTATIVE = 0x61 # 'a'

    # A set of Unicode scalar values as sorted, disjoint, inclusive
    # [lo, hi] ranges — the UnicodeSet subset the baked rules use.
    class ClassSet
      attr_reader :ranges

      def initialize(ranges)
        @ranges = normalize(ranges)
        freeze
      end

      def self.universe
        new([[0, MAX_CP]])
      end

      def self.empty
        new([])
      end

      def empty?
        @ranges.empty?
      end

      def union(other)
        ClassSet.new(@ranges + other.ranges)
      end

      def intersect(other)
        out = []
        a = @ranges
        b = other.ranges
        i = 0
        j = 0
        while i < a.length && j < b.length
          lo = a[i][0] > b[j][0] ? a[i][0] : b[j][0]
          hi = a[i][1] < b[j][1] ? a[i][1] : b[j][1]
          out << [lo, hi] if lo <= hi
          if a[i][1] < b[j][1]
            i += 1
          else
            j += 1
          end
        end
        ClassSet.new(out)
      end

      def difference(other)
        out = []
        b = other.ranges
        @ranges.each do |lo, hi|
          cur = lo
          b.each do |blo, bhi|
            break if blo > hi

            next if bhi < cur

            out << [cur, blo - 1] if cur < blo
            cur = bhi + 1
            break if cur > hi
          end
          out << [cur, hi] if cur <= hi
        end
        ClassSet.new(out)
      end

      def complement
        out = []
        cur = 0
        @ranges.each do |lo, hi|
          out << [cur, lo - 1] if cur < lo
          cur = hi + 1
        end
        out << [cur, MAX_CP] if cur <= MAX_CP
        ClassSet.new(out)
      end

      def member?(cp)
        r = @ranges
        lo = 0
        hi = r.length - 1
        while lo <= hi
          mid = (lo + hi) >> 1
          a, b = r[mid]
          if cp < a
            hi = mid - 1
          elsif cp > b
            lo = mid + 1
          else
            return true
          end
        end
        false
      end

      private

      def normalize(ranges)
        return [].freeze if ranges.empty?

        sorted = ranges.sort_by { |r| r[0] }
        out = [[sorted[0][0], sorted[0][1]]]
        sorted.each_with_index do |(lo, hi), i|
          next if i.zero?

          last = out[-1]
          if lo <= last[1] + 1
            last[1] = hi if hi > last[1]
          else
            out << [lo, hi]
          end
        end
        out.each(&:freeze).freeze
      end
    end

    # The rule AST node types.

    # A single-character class; mask is its bit in the per-ruleset class
    # registry (assigned by Ruleset after compilation).
    class CharClass
      attr_reader :set
      attr_accessor :mask

      def initialize(set)
        @set = set
        @mask = 0
      end
    end

    # Zero-width anchors: ^ (start of text) and the (?!.) lookahead
    # (end of text). Frozen with a shareable kind symbol, so the two
    # constants are Ractor-shareable (a worker Ractor reads them).
    class Anchor
      def initialize(kind)
        @kind = kind
        freeze
      end

      def at?(pos, n)
        @kind == :sot ? pos.zero? : pos == n
      end
    end
    SOT = Anchor.new(:sot)
    EOT = Anchor.new(:eot)

    # A concatenation; `rev` is the children in reverse (left-context
    # matching scans the pattern right to left).
    class Seq
      attr_reader :children, :rev

      def initialize(children)
        @children = children
        @rev = children.reverse
      end
    end

    class Alt
      attr_reader :children

      def initialize(children)
        @children = children
      end
    end

    class Rep
      attr_reader :child, :min, :max

      def initialize(child, min, max)
        @child = child
        @min = min
        @max = max
      end
    end

    # Resolves \p{...} / \P{...} property escapes against the sealed
    # unicode-properties.json artifact (UCD 18.0.0): properties keyed by
    # canonical name, values by canonical value name, with the UCD
    # alias tables; a lone name is a binary property (\p{Extended_Pictographic}
    # → True) or a Script value (\p{Hiragana} → Script=Hiragana).
    class Properties
      def initialize(artifact)
        @props = artifact["properties"]
        @prop_aliases = artifact["property_aliases"] || {}
        @value_aliases = artifact["value_aliases"] || {}
        @cache = {}
      end

      def property(text, negated)
        set = lookup(text)
        negated ? set.complement : set
      end

      private

      def lookup(text)
        cached = @cache[text]
        return cached if cached

        @cache[text] = build(text)
      end

      def build(text)
        name, value = text.split("=", 2).map(&:strip)
        prop = @prop_aliases[name] || name
        unless @props.key?(prop)
          script = script_value(name)
          raise CldrError, "segmentation: unknown Unicode property #{name.inspect}" unless script

          return from_table("Script", script)
        end
        if value.nil?
          return from_table(prop, "True") if @props[prop].key?("True")

          raise CldrError, "segmentation: property #{name.inspect} needs a value"
        end

        aliases = @value_aliases[prop]
        canon = (aliases && aliases[value]) || value
        unless @props[prop].key?(canon)
          raise CldrError, "segmentation: unknown value #{value.inspect} for property #{prop}"
        end

        from_table(prop, canon)
      end

      def script_value(name)
        aliases = @value_aliases["Script"] || {}
        canon = aliases[name] || name
        @props["Script"].key?(canon) ? canon : nil
      end

      def from_table(prop, value)
        ClassSet.new(@props[prop][value])
      end
    end

    # The rule-syntax parser: pattern text → AST, resolving variables
    # through the supplied resolver (a callable name → AST; an undefined
    # variable is the empty set). Every CharClass node it creates is
    # collected in `classes` for the ruleset's class registry.
    class Parser
      WHITESPACE = [" ", "\t", "\n", "\r", "\f", "\v"].freeze

      def initialize(properties, classes, resolver)
        @properties = properties
        @classes = classes
        @resolver = resolver
      end

      def parse(text)
        @text = text
        @pos = 0
        node = parse_alt
        skip_ws
        syntax("trailing #{@text[@pos..].inspect}") if @pos < @text.length
        node
      end

      private

      def syntax(message)
        raise CldrError, "segmentation: rule syntax error: #{message} in #{@text.inspect}"
      end

      def peek
        @text[@pos]
      end

      def skip_ws
        while (c = @text[@pos])
          break unless WHITESPACE.include?(c)

          @pos += 1
        end
      end

      def expect(char)
        skip_ws
        syntax("expected #{char.inspect}") unless peek == char
        @pos += 1
      end

      def parse_alt
        alts = [parse_seq]
        loop do
          skip_ws
          break unless peek == "|"

          @pos += 1
          alts << parse_seq
        end
        alts.length == 1 ? alts[0] : Alt.new(alts)
      end

      def parse_seq
        items = []
        loop do
          skip_ws
          c = peek
          break if c.nil? || c == "|" || c == ")"

          node = parse_atom
          skip_ws
          case peek
          when "*"
            @pos += 1
            node = Rep.new(node, 0, nil)
          when "+"
            @pos += 1
            node = Rep.new(node, 1, nil)
          when "?"
            @pos += 1
            node = Rep.new(node, 0, 1)
          end
          items << node
        end
        Seq.new(items)
      end

      def parse_atom
        c = peek
        case c
        when "("
          @pos += 1
          node = parse_alt
          expect(")")
          node
        when "["
          class_node(parse_set)
        when "\\"
          class_node(parse_escape_set)
        when "$"
          @pos += 1
          lookup_var(parse_name)
        when "."
          @pos += 1
          class_node(ClassSet.universe)
        when "^"
          @pos += 1
          SOT
        else
          syntax("unexpected #{c.inspect}")
        end
      end

      def class_node(set)
        node = CharClass.new(set)
        @classes << node
        node
      end

      def parse_name
        m = /\A[A-Za-z0-9_]+/.match(@text[@pos..])
        syntax("variable name expected") unless m
        @pos += m[0].length
        m[0]
      end

      # A variable reference in pattern position: the resolver's AST
      # node; an undefined variable is the empty set.
      def lookup_var(name)
        @resolver.call(name) || class_node(ClassSet.empty)
      end

      # A \p{...} / \P{...} escape or \uXXXX / escaped literal, as a set.
      def parse_escape_set
        if @text[@pos, 2] =~ /\A\\[pP]\z/
          negated = @text[@pos + 1] == "P"
          @pos += 2
          expect("{")
          close = @text.index("}", @pos)
          syntax("unterminated property escape") unless close
          name = @text[@pos...close]
          @pos = close + 1
          return @properties.property(name, negated)
        end

        @pos += 1
        cp = escaped_char
        ClassSet.new([[cp, cp]])
      end

      # The character after a backslash: \uXXXX, \u{...}, \x{...} or a
      # literal (quoted) character.
      def escaped_char
        c = peek
        syntax("unterminated escape") if c.nil?
        case c
        when "u"
          return four_hex if @text[@pos + 1, 1] =~ /\A[0-9A-Fa-f]\z/

          bracketed_hex(4)
        when "x"
          bracketed_hex(2)
        else
          @pos += 1
          c.ord
        end
      end

      def four_hex
        @pos += 1
        hex = @text[@pos, 4]
        syntax("\\u escape needs four hex digits") unless hex =~ /\A[0-9A-Fa-f]{4}\z/
        @pos += 4
        hex.to_i(16)
      end

      def bracketed_hex(min)
        @pos += 1
        syntax("expected {") unless peek == "{"
        close = @text.index("}", @pos)
        syntax("unterminated hex escape") unless close
        hex = @text[(@pos + 1)...close]
        syntax("bad hex escape") unless hex =~ /\A[0-9A-Fa-f]{1,6}\z/
        cp = hex.to_i(16)
        syntax("code point out of range") if cp > MAX_CP || hex.length < min
        @pos = close + 1
        cp
      end

      # [ ... ] — UnicodeSet: union by juxtaposition, `&` intersection
      # and `-` difference left to right, `^` complement.
      def parse_set
        expect("[")
        skip_ws
        negate = false
        if peek == "^"
          negate = true
          @pos += 1
          skip_ws
        end
        acc = nil
        loop do
          skip_ws
          c = peek
          syntax("unterminated set") if c.nil?
          if c == "]"
            @pos += 1
            break
          end
          if (c == "&" || c == "-") && acc
            @pos += 1
            rhs = parse_set_item
            acc = c == "&" ? acc.intersect(rhs) : acc.difference(rhs)
          else
            item = parse_set_item
            acc = acc ? acc.union(item) : item
          end
        end
        acc ||= ClassSet.empty
        negate ? acc.complement : acc
      end

      def parse_set_item
        skip_ws
        c = peek
        case c
        when "["
          parse_set
        when "\\"
          parse_escape_set
        when "$"
          @pos += 1
          node = @resolver.call(parse_name)
          node.nil? ? ClassSet.empty : to_set(node)
        when nil
          syntax("unterminated set")
        else
          @pos += 1
          cp = c.ord
          ClassSet.new([[cp, cp]])
        end
      end

      def to_set(node)
        case node
        when CharClass
          node.set
        when Alt
          node.children.reduce(ClassSet.empty) { |a, ch| a.union(to_set(ch)) }
        when Seq
          syntax("sequence in set context") unless node.children.length == 1

          to_set(node.children[0])
        else
          syntax("non-class in set context (#{node.class})")
        end
      end
    end

    # Compiled rule pattern nodes — the matcher over a class-flag array.
    # A rule side compiles its AST into these: single-class atoms become
    # bit-mask tests (`Class`), single-class quantifiers become run
    # walks (`Star`, `Plus`, `Maybe`), anchors stay zero-width checks,
    # and everything else is a sequence / alternation / repetition of
    # them. Matching is anchored at a position and scans in a direction
    # (+1 right, -1 left); success is reported through a continuation.
    module CPat
      Class = Struct.new(:mask)
      Star = Struct.new(:mask)
      Plus = Struct.new(:mask)
      Maybe = Struct.new(:mask)
      Anchor = Struct.new(:kind)
      Seq = Struct.new(:elements)
      Alt = Struct.new(:elements)
      Rep = Struct.new(:child, :min, :max)
    end

    # A compiled ruleset for one break kind and (resolved) locale: the
    # merged rule chain, the class registry and the per-code-point flag
    # cache. One instance lives per Context.
    class Ruleset
      attr_reader :kind, :locale

      def initialize(kind, locale, artifact, props_artifact)
        @kind = kind
        @locale = locale
        @properties = Properties.new(props_artifact)
        @var_defs = Hash.new { |h, k| h[k] = [] }
        @var_values = {}
        @var_resolving = []
        @classes = []
        @steps = []
        @ignore = nil
        @remap = nil
        compile(artifact)
        assign_masks
      end

      # The boundary offsets (Unicode code point indices) of text. For
      # the UAX #29 kinds (grapheme, word, sentence) the list always
      # starts with 0 and ends with the text length — [0] for the empty
      # text. The UAX #14 line opportunities have no start offset (LB2:
      # never break at the start of text; LB3: always break at the end)
      # — the list is every break position in (0, n], ending with n;
      # [] for the empty text.
      def boundaries(text)
        cps = text.codepoints
        n = cps.length
        return [@kind == "line" ? nil : 0].compact if n.zero?

        raw = Array.new(n) { |i| flags_for(cps[i]) }
        if @ignore
          attached = attachment_map(raw)
          unit_flags, pos_to_unit = build_units(raw, attached)
          un = unit_flags.length
        else
          attached = nil
          pos_to_unit = nil
          unit_flags = raw
          un = n
        end

        out = [] if @kind == "line"
        out ||= [0]
        p = 1
        while p < n
          out << p if break?(p, attached, pos_to_unit, raw, n, unit_flags, un)
          p += 1
        end
        out << n
        out
      end

      # The substrings between consecutive boundary offsets.
      def segments(text)
        cps = text.codepoints
        return [] if cps.empty?

        bounds = boundaries(text)
        bounds.unshift(0) if bounds.first != 0
        bounds.each_cons(2).map { |a, b| cps[a...b].pack("U*") }
      end

      private

      def compile(artifact)
        root = artifact["rulesets"][@kind]
        raise CldrError, "segmentation: no #{@kind} ruleset in segmentation-rules.json" unless root

        loc = @locale ? artifact.dig("locales", @locale, @kind) : nil

        root["variables"].each { |v| @var_defs[v["id"]] << v["definition"] }
        (loc && loc["variables"] || []).each { |v| @var_defs[v["id"]] << v["definition"] }

        merged = {}
        root["rules"].each { |r| merged[r["id"]] = r["rule"] }
        (loc && loc["rules"] || []).each { |r| merged[r["id"]] = r["rule"] }

        merged.keys.sort_by { |id| numeric_id(id) }.each do |id|
          text = merged[id].to_s
          next if text.strip.empty? # an empty rule deletes the rule

          if text.include?("→")
            compile_transform(id, numeric_id(id), text)
          else
            compile_boundary(numeric_id(id), text)
          end
        end

        ignore_num = @ignore && @ignore[:num]
        @steps.each do |step|
          next unless step[:type] == :rule

          step[:raw] = ignore_num.nil? || step[:num] < ignore_num
        end

        if @remap
          raise CldrError, "segmentation: remap rule without an ignore rule" unless @ignore
        end
      end

      # Numeric id order: the ids are decimal numbers (8 < 8.1 < 9 <
      # 15.3 < 15.11).
      def numeric_id(id)
        Rational(id)
      rescue ArgumentError, TypeError
        raise CldrError, "segmentation: rule id #{id.inspect} is not numeric"
      end

      def parser(cur_name = nil, cur_idx = nil)
        Parser.new(@properties, @classes,
                   ->(name) { lookup_variable(name, cur_name, cur_idx) })
      end

      # Variable resolution (the TR35 inheritance as textual
      # substitution, the semantics the CLDR locale overrides rely on):
      # a reference to $X anywhere resolves to the FINAL definition of
      # $X — the locale's redefinition — so root variables that mention
      # $X (the el sentence $SATerm = [$STerm $ATerm], the en-US-POSIX
      # word $MidNumLetQ = [$MidNumLet $Single_Quote]) see the locale's
      # class. A self-reference inside a definition resolves to the
      # PREVIOUS definition of the same variable (el's $STerm = [[$STerm]
      # [; ;]], the ja $Hiragana = ($Hiragana $FE*)); with none, or a
      # variable defined nowhere ($FE), the empty set.
      def lookup_variable(name, cur_name, cur_idx)
        id = "$#{name}"
        if cur_name && id == cur_name
          var_value(id, cur_idx - 1)
        else
          var_value(id, nil)
        end
      end

      def var_value(name, index)
        defs = @var_defs[name]
        return nil if defs.empty?

        idx = index.nil? ? defs.length - 1 : index
        return nil if idx.negative?

        key = [name, idx]
        cached = @var_values[key]
        return cached if cached

        if @var_resolving.include?(key)
          raise CldrError, "segmentation: circular variable definition $#{name}"
        end

        @var_resolving.push(key)
        begin
          text = defs[idx].strip
          node = text == "(?!.)" ? EOT : parser(name, idx).parse(text)
          @var_values[key] = node
        ensure
          @var_resolving.pop
        end
      end

      def compile_boundary(num, text)
        idx = text.index(/[×÷]/)
        raise CldrError, "segmentation: rule without a break marker: #{text.inspect}" unless idx

        symbol = text[idx]
        left = parser.parse(text[0...idx])
        right = parser.parse(text[(idx + 1)..])
        @steps << { type: :rule, num: num, no_break: symbol == "×",
                    left_ast: left, right_ast: right }
      end

      def compile_transform(id, num, text)
        arrow = text.index("→")
        lhs = text[0...arrow].strip
        rhs = text[(arrow + 1)..].to_s.strip
        if lhs.start_with?("(?<X>")
          compile_ignore(id, num, lhs, rhs)
        else
          compile_remap(id, num, lhs, rhs)
        end
      end

      # (?<X>[^SEP]) (IGN)* → ${X}
      def compile_ignore(id, num, lhs, rhs)
        inner, rest = split_named_capture(lhs)
        s = rest.strip
        unless s.start_with?("(") && s.end_with?(")*") && rhs == "${X}"
          raise CldrError, "segmentation: unsupported transform rule #{id.inspect}: #{lhs}"
        end

        capture = parser.parse(inner)
        ignore = parser.parse(s[1...-2])
        raise CldrError, "segmentation: ignore rule #{id.inspect} has two ignore rules" if @ignore

        @ignore = { num: num, capture: to_set(capture), ignore: to_set(ignore) }
        @cap_node = register_class(@ignore[:capture])
        @ign_node = register_class(@ignore[:ignore])
        @steps << { type: :pair, num: num }
      end

      # ( $CM | $ZWJ ) → A
      def compile_remap(id, num, lhs, rhs)
        target_name = rhs.start_with?("$") ? rhs.delete_prefix("$") : REMAP_TARGETS[rhs]
        target_node = target_name && var_value("$#{target_name}", nil)
        unless target_node
          raise CldrError, "segmentation: unsupported remap rule #{id.inspect} (target #{rhs.inspect})"
        end

        lhs_set = to_set(parser.parse(lhs))
        target = to_set(target_node)
        unless target.member?(REMAP_REPRESENTATIVE)
          raise CldrError, "segmentation: remap target #{rhs.inspect} lacks the representative code point"
        end

        @remap = { num: num, target: target }
        @remap_node = register_class(lhs_set)
        @steps << { type: :remap, num: num }
      end

      def register_class(set)
        node = CharClass.new(set)
        @classes << node
        node
      end

      def split_named_capture(lhs)
        open = lhs.index("(?<X>")
        start = open + 5
        depth = 0
        i = open
        while i < lhs.length
          ch = lhs[i]
          if ch == "["
            close = lhs.index("]", i)
            raise CldrError, "segmentation: unterminated set in #{lhs.inspect}" unless close

            i = close + 1
            next
          elsif ch == "("
            depth += 1
          elsif ch == ")"
            depth -= 1
            return [lhs[start...i], lhs[(i + 1)..]] if depth.zero?
          end
          i += 1
        end
        raise CldrError, "segmentation: unterminated capture in #{lhs.inspect}"
      end

      def to_set(node)
        case node
        when CharClass
          node.set
        when Alt
          node.children.reduce(ClassSet.empty) { |a, ch| a.union(to_set(ch)) }
        when Seq
          raise CldrError, "segmentation: sequence in set context" unless node.children.length == 1

          to_set(node.children[0])
        else
          raise CldrError, "segmentation: non-class in set context (#{node.class})"
        end
      end

      def assign_masks
        @classes.each_with_index { |c, i| c.mask = 1 << i }
        @cap_mask = @cap_node && @cap_node.mask
        @ign_mask = @ign_node && @ign_node.mask
        @remap_mask = @remap_node && @remap_node.mask
        @cp_cache = {}
        @remap_flags = flags_for(REMAP_REPRESENTATIVE) if @remap
        @steps.each do |step|
          next unless step[:type] == :rule

          step[:left] = compile_pattern(step[:left_ast], -1)
          step[:right] = compile_pattern(step[:right_ast], 1)
          step.delete(:left_ast)
          step.delete(:right_ast)
        end
      end

      def flags_for(cp)
        cached = @cp_cache[cp]
        return cached if cached

        mask = 0
        @classes.each { |c| mask |= c.mask if c.set.member?(cp) }
        @cp_cache[cp] = mask if @cp_cache.size < 65_536
        mask
      end

      # The attachment map of the ignore rule: position i is attached
      # when it is an ignore character whose previous raw character
      # matches the capture class ([^SEP]) — the pair rule
      # (¬SEP) × IGN holds at the boundary i-1 | i.
      def attachment_map(raw)
        n = raw.length
        attached = Array.new(n, false)
        i = 1
        while i < n
          if (raw[i] & @ign_mask) != 0 && (raw[i - 1] & @cap_mask) != 0
            attached[i] = true
          end
          i += 1
        end
        attached
      end

      # The resolved unit sequence the post-ignore rules match on: one
      # unit per base character with its attached ignore characters
      # collapsed into it (UAX #29 §6.2's "treat X (IGN)* as X"); an
      # unattached ignore character matching the remap rule's left side
      # is a unit of its own classified as the remap target (UAX #14
      # LB10: "treat any remaining CM or ZWJ as AL"); every other
      # character is a unit of its raw flags. pos_to_unit maps an
      # original boundary position to the unit boundary index.
      def build_units(raw, attached)
        n = raw.length
        flags = []
        pos_to_unit = Array.new(n + 1)
        i = 0
        while i < n
          if attached[i]
            pos_to_unit[i] = flags.length
          else
            pos_to_unit[i] = flags.length
            unit = raw[i]
            if @remap_mask && (unit & @ign_mask) != 0 && (unit & @remap_mask) != 0
              unit = @remap_flags
            end
            flags << unit
          end
          i += 1
        end
        pos_to_unit[n] = flags.length
        [flags, pos_to_unit]
      end

      # The boundary decision at position p (between p - 1 and p): the
      # first matching step wins (× → no break, ÷ → break). Rules
      # before the ignore rule match the raw character sequence at p;
      # the pair rule (at the ignore rule's position) is the no-break
      # of a boundary inside a unit (attached[p]); rules after it match
      # the collapsed unit sequence at the boundary's unit index; the
      # remap rule decides no boundary; when no step matches, the
      # implicit Any ÷ Any breaks.
      def break?(p, attached, pos_to_unit, raw, n, unit_flags, un)
        @steps.each do |step|
          case step[:type]
          when :remap
            next
          when :pair
            return false if attached[p]
          else
            matched =
              if step[:raw]
                match_rule?(step, p, raw, n)
              else
                match_rule?(step, pos_to_unit[p], unit_flags, un)
              end
            return !step[:no_break] if matched
          end
        end
        true
      end

      def match_rule?(step, pos, flags, n)
        left = step[:left]
        if left.is_a?(CPat::Class)
          idx = pos - 1
          return false unless idx >= 0 && idx < n && (flags[idx] & left.mask) != 0
        else
          return false unless match_cpat(left, pos, -1, flags, n) { true }
        end
        right = step[:right]
        if right.is_a?(CPat::Class)
          idx = pos
          return false unless idx >= 0 && idx < n && (flags[idx] & right.mask) != 0

          true
        else
          match_cpat(right, pos, 1, flags, n) { true }
        end
      end

      # --- compiled pattern matching ------------------------------------

      # Compile a rule-side AST into a CPat for the scan direction `dir`
      # (+1 right: sequence order; -1 left: reversed).
      def compile_pattern(node, dir)
        case node
        when CharClass
          CPat::Class.new(node.mask)
        when Anchor
          CPat::Anchor.new(node)
        when Alt
          kids = node.children.map { |c| compile_pattern(c, dir) }
          if kids.all? { |k| k.is_a?(CPat::Class) }
            CPat::Class.new(kids.reduce(0) { |m, k| m | k.mask })
          else
            CPat::Alt.new(kids)
          end
        when Seq
          kids = (dir == 1 ? node.children : node.rev).map { |c| compile_pattern(c, dir) }
          if kids.empty?
            CPat::Seq.new(kids)
          elsif kids.length == 1
            kids[0]
          else
            CPat::Seq.new(kids)
          end
        when Rep
          child = compile_pattern(node.child, dir)
          if child.is_a?(CPat::Class)
            if node.min == 0 && node.max.nil?
              CPat::Star.new(child.mask)
            elsif node.min == 1 && node.max.nil?
              CPat::Plus.new(child.mask)
            elsif node.min == 0 && node.max == 1
              CPat::Maybe.new(child.mask)
            else
              CPat::Rep.new(child, node.min, node.max)
            end
          else
            CPat::Rep.new(child, node.min, node.max)
          end
        else
          raise CldrError, "segmentation: unknown rule node #{node.class}"
        end
      end

      # Match a compiled pattern anchored at pos, scanning in dir; the
      # block is called with each position after a complete match and
      # its truthiness decides success.
      def match_cpat(pat, pos, dir, flags, n, &cont)
        case pat
        when CPat::Class
          idx = dir == 1 ? pos : pos - 1
          return false unless idx >= 0 && idx < n && (flags[idx] & pat.mask) != 0

          cont.call(pos + dir)
        when CPat::Star
          match_star(pat.mask, pos, dir, flags, n, &cont)
        when CPat::Plus
          idx = dir == 1 ? pos : pos - 1
          return false unless idx >= 0 && idx < n && (flags[idx] & pat.mask) != 0

          match_star(pat.mask, pos + dir, dir, flags, n, &cont)
        when CPat::Maybe
          if (idx = dir == 1 ? pos : pos - 1) >= 0 && idx < n && (flags[idx] & pat.mask) != 0
            return true if cont.call(pos + dir)
          end
          cont.call(pos)
        when CPat::Anchor
          pat.kind.at?(pos, n) ? cont.call(pos) : false
        when CPat::Seq
          match_seq(pat.elements, 0, pos, dir, flags, n, &cont)
        when CPat::Alt
          pat.elements.each do |el|
            return true if match_cpat(el, pos, dir, flags, n, &cont)
          end
          false
        when CPat::Rep
          match_rep(pat, 0, pos, dir, flags, n, &cont)
        else
          false
        end
      end

      def match_seq(elements, i, pos, dir, flags, n, &cont)
        return cont.call(pos) if i == elements.length

        match_cpat(elements[i], pos, dir, flags, n) do |np|
          match_seq(elements, i + 1, np, dir, flags, n, &cont)
        end
      end

      # Zero-or-more of one class: greedy run walk with backtracking.
      def match_star(mask, pos, dir, flags, n, &cont)
        if dir == 1
          q = pos
          q += 1 while q < n && (flags[q] & mask) != 0
          while q >= pos
            return true if cont.call(q)

            q -= 1
          end
        else
          q = pos
          q -= 1 while q > 0 && (flags[q - 1] & mask) != 0
          while q <= pos
            return true if cont.call(q)

            q += 1
          end
        end
        false
      end

      def match_rep(rep, count, pos, dir, flags, n, &cont)
        if rep.max.nil? || count < rep.max
          ok = match_cpat(rep.child, pos, dir, flags, n) do |np|
            if np == pos
              count + 1 >= rep.min && cont.call(np)
            else
              match_rep(rep, count + 1, np, dir, flags, n, &cont)
            end
          end
          return true if ok
        end
        count >= rep.min && cont.call(pos)
      end
    end

    class << self
      # The boundary offsets of text for a break kind (rhoella.rb's
      # public surfaces call this): an Array of code point indices,
      # always including 0 and the text length; [0] for the empty text.
      def boundaries(kind, text, locale: nil)
        ruleset(kind, locale).boundaries(text.to_s)
      end

      # The segments of text (the substrings between consecutive
      # boundary offsets).
      def segments(kind, text, locale: nil)
        ruleset(kind, locale).segments(text.to_s)
      end

      # The compiled ruleset for a kind and locale argument: cached in
      # the calling Context under the :cldr surface (reset!/data_path=
      # drop it with the rest of the compiled CLDR state).
      def ruleset(kind, locale)
        name = KIND_ALIASES[kind.to_s]
        unless name
          raise ArgumentError,
                "unknown segmentation kind #{kind.inspect} (kinds: #{KINDS.join(', ')})"
        end

        loc = resolve_locale(locale)
        Context.current.memo([:cldr, :segmentation, name, loc]) do
          Ruleset.new(name, loc, Cldr.segmentation_rules, Cldr.unicode_properties)
        end
      end

      private

      # The locale override through the subtag ladder (the baked
      # locales section keys); nil when no section applies (the root
      # chain) — a locale with no override inherits the root rules.
      def resolve_locale(locale)
        return nil if locale.nil?

        keys = Cldr.segmentation_rules["locales"].keys
        parts = locale.to_s.tr("_", "-").split("-")
        until parts.empty?
          candidate = parts.join("-")
          return candidate if keys.include?(candidate)

          parts.pop
        end
        nil
      end
    end
  end
end
