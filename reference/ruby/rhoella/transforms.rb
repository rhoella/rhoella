# frozen_string_literal: true

module Rhoella
  # CLDR transforms — transliteration by rule (rhoella/rhoella#445).
  #
  # The engine evaluates the sealed CLDR 49 transform rules
  # (rhoella-cldr data/transforms.json: all 380 transforms with their
  # verbatim tRule text, metadata and the alias index) over the sealed
  # Unicode property tables (data/unicode-properties.json, UCD 18.0.0)
  # — no ICU: the rules and the properties are data.
  #
  # Public surfaces (rhoella.rb): Rhoella.transforms (the transform
  # catalogue with a `supported` flag), Rhoella.transform_lookup(id)
  # (alias resolution through the baked alias index, including the
  # backward aliases and the CLDR script-name aliases) and
  # Rhoella.transliterate(text, id).
  #
  # == The rule notation (TR35 Part 2, Transform Rules Syntax; the ICU
  #    RuleBasedTransliterator semantics)
  #
  # A transform's rule text is a list of `;`-terminated statements:
  #
  #   :: [set] ;            global filter: only characters in the set
  #                         are modified (contexts still see the rest
  #                         of the text); directional — `:: ([set])` is
  #                         the inverse filter
  #   :: Name ;             invoke another transform over the whole
  #                         text (`:: Name (Inverse)` names what the
  #                         inverse direction runs; `:: (Name)` runs
  #                         only in the inverse direction;
  #                         `:: [filter] Name` filters that invocation;
  #                         the predefined NFC/NFD/NFKC/NFKD/Lower/
  #                         Upper/Null/Remove are the Unicode operations,
  #                         plus the two ICU builtin half/full-width
  #                         transforms derived from the Unicode
  #                         compatibility decompositions)
  #   $name = pattern ;     variable definition (a macro expanded at
  #                         the point of use)
  #   before { key } after → completed | revisit ;
  #                         a conversion rule: `→` forward only, `←`
  #                         backward only (the inverse direction swaps
  #                         the halves), `↔` both (dual). `{`/`}` mark
  #                         the replaced span (the context is not
  #                         consumed); `|` in the result places the
  #                         cursor (the text after it is revisited);
  #                         `(...)` captures with `$1`.. references;
  #                         `?` `*` `+` are possessive quantifiers;
  #                         `^` anchors the match at the start of the
  #                         text; `$` at the end anchors at the end;
  #                         `[$]` (or a negated set) in a context
  #                         matches the start/end of the text (the
  #                         noncharacter U+FFFF, ICU's "aether");
  #                         `&Name($1)` applies a transform to a
  #                         capture.
  #
  # Sets: `[ ... ]` (union by juxtaposition, `&` intersection, `-`
  # difference, ranges, nested sets, leading `^` complement),
  # `[:name:]` / `\p{...}` / `\P{...}` property sets resolved against
  # unicode-properties.json, `\uXXXX` / `\UXXXXXXXX` / `\x{...}` /
  # `\xHH` escapes, `$` = U+FFFF, `$var` variable references, and the
  # `{abc}` string elements (a sequence matched as one alternative,
  # longest first beside the single code points).
  #
  # The matcher follows ICU's semantics: rules are tried in order at
  # the current position; the before context is matched right to left,
  # the key and the after context left to right; a repetition is
  # possessive (greedy, no backtracking); after a replacement the
  # cursor moves to the `|` mark (or the end of the result), clamped to
  # the matched context; a run of text matching the filter is scanned
  # from its start while contexts see the whole text.
  #
  # == Scope
  #
  # A transform is *supported* when its rule text (both directions for
  # a bidirectional transform) compiles and every transform it invokes
  # is supported. `Rhoella.transforms` lists the catalogue with the
  # `supported` flag and transform_lookup exposes the compiled scope;
  # transliterate raises UnsupportedTransformError naming an
  # unsupported transform, and UnknownTransformError for an id no alias
  # names. 285 of the 380 baked transforms are supported; the 95
  # unsupported ones are the chains to transforms the package does not
  # carry (the FONIPA/`-t-` language transform targets, `Any-BreakInternal`,
  # `Latin-ASCII`, `Latin-NumericPinyin`). `Any-Title` (`Title`), the
  # UnicodeSet string elements, `\xHH` escapes, quoted backslashes and
  # the width special-inverse pair are implemented (rhoella#470).
  module Transforms
    class Error < Rhoella::Error; end
    class UnknownTransformError < Error; end
    class UnsupportedTransformError < Error; end

    # The virtual character at the boundaries of the text (ICU's
    # "aether"): U+FFFF, a noncharacter that never appears in text.
    ETHER = 0xFFFF
    MAX_CP = 0x10FFFF

    # The predefined transforms (Unicode operations; ICU's Any-* IDs).
    PREDEFINED = {
      "nfc" => :nfc, "nfd" => :nfd, "nfkc" => :nfkc, "nfkd" => :nfkd,
      "lower" => :lower, "upper" => :upper, "title" => :title,
      "null" => :null, "remove" => :remove,
      "fullwidth-halfwidth" => :fullwidth_halfwidth,
      "halfwidth-fullwidth" => :halfwidth_fullwidth
    }.freeze

    PREDEF_NAMES = {
      nfc: "NFC", nfd: "NFD", nfkc: "NFKC", nfkd: "NFKD",
      lower: "Lower", upper: "Upper", title: "Title", null: "Null",
      remove: "Remove",
      fullwidth_halfwidth: "Fullwidth-Halfwidth",
      halfwidth_fullwidth: "Halfwidth-Fullwidth"
    }.freeze

    # The special inverses (ICU's registered special inverse table).
    SPECIAL_INVERSE = {
      nfc: :nfd, nfd: :nfc, nfkc: :nfkd, nfkd: :nfkc,
      lower: :upper, upper: :lower, null: :null, title: :lower,
      fullwidth_halfwidth: :halfwidth_fullwidth,
      halfwidth_fullwidth: :fullwidth_halfwidth
    }.freeze

    # --- match-side AST ---------------------------------------------------

    Lit = Struct.new(:cps)              # literal code points (Array<Integer>)
    CharSet = Struct.new(:set)          # one code point from a UnicodeSet (0xFFFF = aether)
    Group = Struct.new(:children, :cap) # capturing group (cap = index or nil)
    Seq = Struct.new(:children)         # a sequence atom (a variable expansion)
    Repeat = Struct.new(:child, :min, :max) # possessive repetition
    Ref = Struct.new(:index)            # $1.. in a result
    Func = Struct.new(:name, :args)     # &Name($1, ...) in a result
    VarRef = Struct.new(:name)          # the variable being defined (LHS of =)

    Half = Struct.new(:elements, :ante, :post, :cursor, :cursor_offset,
                      :anchor_start, :anchor_end)
    Match = Struct.new(:ante_start, :key_end, :post_end, :caps)

    # A compiled UnicodeSet expression: the code-point ranges (a
    # UnicodeSet) plus the string elements (ICU's UnicodeSet string
    # elements — `{abc}` in a rule set, a multi-code-point alternative).
    # A CharSet matches one of the string elements (longest first) or
    # one code point from the ranges.
    class SetExpr
      attr_reader :ranges, :strings

      def initialize(ranges, strings = [])
        @ranges = ranges
        @strings = strings.uniq.sort_by { |s| -s.length }.map(&:freeze).freeze
        freeze
      end

      def self.of(set)
        new(set, [])
      end

      def self.point(cp)
        new(UnicodeSet.new([[cp, cp]]), [])
      end

      def self.empty
        new(UnicodeSet.empty, [])
      end

      def union(other)
        SetExpr.new(@ranges.union(other.ranges), @strings + other.strings)
      end

      def intersect(other)
        SetExpr.new(@ranges.intersect(other.ranges), @strings & other.strings)
      end

      def difference(other)
        SetExpr.new(@ranges.difference(other.ranges), @strings - other.strings)
      end

      def complement
        SetExpr.new(@ranges.complement, @strings)
      end

      def member?(cp)
        @ranges.member?(cp)
      end

      # Match at pos, forward: the longest string element, else one
      # code point from the ranges. Returns the new position or nil.
      def match_forward(cps, pos)
        n = cps.length
        @strings.each do |s|
          len = s.length
          return pos + len if pos + len <= n && cps[pos, len] == s
        end
        return pos + 1 if pos < n && @ranges.member?(cps[pos])

        nil
      end

      # Match before pos, backward (the string's last code point is at
      # pos - 1): the longest string element, else one code point.
      def match_backward(cps, pos)
        @strings.each do |s|
          len = s.length
          return pos - len if pos >= len && cps[pos - len, len] == s
        end
        return pos - 1 if pos.positive? && @ranges.member?(cps[pos - 1])

        nil
      end
    end

    # --- result units -----------------------------------------------------

    # The compiled form of a conversion rule: the before/key/after
    # element lists and the result units ([:cp, cp] | [:ref, n] |
    # [:func, name, units]), the cursor position in buffer units, the
    # cursor offset (`@`) and the anchors.
    class Rule
      attr_reader :ante, :key, :post, :units, :cursor_units, :cursor_offset

      def initialize(ante, key, post, units, cursor_units, cursor_offset,
                     anchor_start, anchor_end)
        @ante = ante
        @key = key
        @post = post
        @units = units
        @cursor_units = cursor_units
        @cursor_offset = cursor_offset
        @anchor_start = anchor_start
        @anchor_end = anchor_end
        freeze
      end

      # Does the rule match at pos? Returns a Match or nil.
      def match(cps, pos)
        caps = {}
        ante_start = if @ante.empty?
                       pos
                     else
                       Matcher.backward(@ante, cps, pos, caps)
                     end
        return nil if ante_start.nil?
        return nil if @anchor_start && ante_start != 0

        # The key sees the end-of-text aether too (ICU: a set containing
        # $ — or a negated set like $BOUNDARY = [^[:L:][:M:][:N:]] — matches
        # the text boundary in the key, zero-width).
        key_end = Matcher.forward(@key, cps, pos, caps, ether: true)
        return nil if key_end.nil?

        post_end = key_end
        unless @post.empty?
          post_end = Matcher.forward(@post, cps, key_end, caps, ether: true)
          return nil if post_end.nil?
        end
        return nil if @anchor_end && post_end != cps.length

        Match.new(ante_start, key_end, post_end, caps)
      end

      # Replace the matched key at pos and return [new_pos, delta].
      def apply(cps, pos, m)
        key_start = pos
        key_end = m.key_end
        out, cursor_cp = build_result(cps, m)
        delta = out.length - (key_end - key_start)
        cps[key_start...key_end] = out

        new_start = if @cursor_offset.zero?
                      key_start + (cursor_cp || out.length)
                    else
                      cursor_with_offset(cps, key_start, out, cursor_cp)
                    end

        limit = cps.length
        upper = [m.post_end + delta, limit].min
        new_start = [[new_start, upper].min, m.ante_start].max
        [new_start, delta]
      end

      private

      # The expanded result: the code point array and the cursor
      # position in code points (nil when no `|`).
      def build_result(cps, m)
        out = []
        cursor_cp = nil
        @units.each_with_index do |unit, idx|
          cursor_cp = out.length if @cursor_units && idx == @cursor_units
          case unit[0]
          when :cp
            out << unit[1]
          when :ref
            span = m.caps[unit[1]]
            out.concat(cps[span[0]...span[1]]) if span
          when :func
            out.concat(Transforms.apply_function(unit[1], expand_units(cps, m, unit[2])))
          end
        end
        if @cursor_units && @cursor_units >= @units.length
          cursor_cp = out.length
        end
        [out, cursor_cp]
      end

      def expand_units(cps, m, units)
        out = []
        units.each do |unit|
          case unit[0]
          when :cp then out << unit[1]
          when :ref
            span = m.caps[unit[1]]
            out.concat(cps[span[0]...span[1]]) if span
          end
        end
        out
      end

      # The `@` cursor offset: the cursor position is measured in
      # buffer units; a position before the output moves left of the
      # key start, a position after it moves right of the replacement.
      def cursor_with_offset(cps, key_start, out, cursor_cp)
        units = @units.length
        pos = (@cursor_units || units) + @cursor_offset
        if pos.negative?
          p = key_start
          n = pos
          while n.negative? && p.positive?
            p -= 1
            n += 1
          end
          p + n
        elsif pos > units
          p = key_start + out.length
          n = pos - units
          while n.positive? && p < cps.length
            p += 1
            n -= 1
          end
          p + n
        else
          key_start + (cursor_cp || out.length)
        end
      end
    end

    # The element matchers: forward (key, after context), backward
    # (before context), with the aether at the text boundary.
    module Matcher
      module_function

      def forward(elements, cps, pos, caps, ether: false)
        elements.each do |el|
          case el
          when Lit
            c = el.cps
            return nil unless cps[pos, c.length] == c

            pos += c.length
          when CharSet
            if pos < cps.length
              npos = el.set.match_forward(cps, pos)
              return nil if npos.nil?

              pos = npos
            elsif !(ether && el.set.member?(ETHER))
              return nil
            end
          when Seq
            r = forward(el.children, cps, pos, caps, ether: ether)
            return nil if r.nil?

            pos = r
          when Group
            start = pos
            r = forward(el.children, cps, pos, caps, ether: ether)
            return nil if r.nil?

            pos = r
            caps[el.cap] = [start, pos] if el.cap
          when Repeat
            pos, ok = repeat_forward(el, cps, pos, caps, ether)
            return nil unless ok
          else
            raise UnsupportedTransformError, "unexpected pattern element #{el.class}"
          end
        end
        pos
      end

      def repeat_forward(rep, cps, pos, caps, ether)
        count = 0
        loop do
          break if rep.max && count >= rep.max

          snap = caps.dup
          r = forward([rep.child], cps, pos, caps, ether: ether)
          if r.nil?
            caps.replace(snap)
            break
          end
          count += 1
          break if r == pos

          pos = r
        end
        [pos, count >= rep.min]
      end

      def backward(elements, cps, pos, caps)
        i = elements.length - 1
        while i >= 0
          el = elements[i]
          case el
          when Lit
            c = el.cps
            l = c.length
            return nil if pos < l
            return nil unless cps[pos - l, l] == c

            pos -= l
          when CharSet
            if pos.positive?
              npos = el.set.match_backward(cps, pos)
              return nil if npos.nil?

              pos = npos
            elsif !el.set.member?(ETHER)
              return nil
            end
          when Seq
            r = backward(el.children, cps, pos, caps)
            return nil if r.nil?

            pos = r
          when Group
            start = pos
            r = backward(el.children, cps, pos, caps)
            return nil if r.nil?

            pos = r
            caps[el.cap] = [pos, start] if el.cap
          when Repeat
            pos, ok = repeat_backward(el, cps, pos, caps)
            return nil unless ok
          else
            raise UnsupportedTransformError, "unexpected pattern element #{el.class}"
          end
          i -= 1
        end
        pos
      end

      def repeat_backward(rep, cps, pos, caps)
        count = 0
        loop do
          break if rep.max && count >= rep.max

          snap = caps.dup
          r = backward([rep.child], cps, pos, caps)
          if r.nil?
            caps.replace(snap)
            break
          end
          count += 1
          break if r == pos

          pos = r
        end
        [pos, count >= rep.min]
      end
    end

    # A group of conversion rules applied as one scan pass (ICU's
    # TransliterationRuleSet::transliterate): at each position the
    # first matching rule wins; after a replacement the cursor moves
    # as the rule's cursor says and scanning continues.
    class GroupStep
      attr_reader :rules

      def initialize(rules)
        @rules = rules
        freeze
      end

      # Runs the rules over [start, limit) of cps; returns the new limit.
      def apply(cps, start, limit)
        pos = start
        budget = 16 * (cps.length + 1) + 1024
        while pos < limit && budget.positive?
          budget -= 1
          matched = false
          @rules.each do |rule|
            m = rule.match(cps, pos)
            next unless m

            no_progress = m.key_end == pos && m.post_end == pos &&
                          rule.ante.empty? && rule.units.empty?
            next if no_progress

            new_pos, delta = rule.apply(cps, pos, m)
            limit += delta
            pos = new_pos
            matched = true
            break
          end
          pos += 1 unless matched
        end
        limit
      end
    end

    # A step that invokes another transform (a data transform or a
    # predefined op) over the whole text, optionally filtered.
    class InvokeStep
      attr_reader :target, :op, :filter

      def initialize(target: nil, op: nil, filter: nil)
        @target = target # [transform_id, direction]
        @op = op
        @filter = filter
        freeze
      end

      # Returns the new limit.
      def apply(cps, start, limit)
        if @filter
          pos = start
          loop do
            pos += 1 while pos < limit && !@filter.member?(cps[pos])
            run_start = pos
            pos += 1 while pos < limit && @filter.member?(cps[pos])
            run_limit = pos
            break if run_start == run_limit

            new_limit = run(cps, run_start, run_limit)
            limit += new_limit - run_limit
            pos = new_limit
          end
          limit
        else
          run(cps, start, limit)
        end
      end

      private

      def run(cps, start, limit)
        if @op
          Transforms.apply_predef(@op, cps, start, limit)
        else
          target = Transforms.compiled_for(@target[0], @target[1])
          Transforms.apply_steps(target, cps, start, limit)
        end
      end
    end

    # The compiled form of one transform in one direction: the global
    # filter and the ordered steps.
    class Compiled
      attr_reader :transform, :direction, :filter, :steps

      def initialize(transform, direction, filter, steps)
        @transform = transform
        @direction = direction
        @filter = filter
        @steps = steps
        freeze
      end

      # Transliterate text (a String) and return the String.
      def apply_text(text)
        cps = text.codepoints
        apply(cps)
        cps.pack("U*")
      end

      # Apply to a code point array in place.
      def apply(cps)
        if @filter
          pos = 0
          loop do
            n = cps.length
            pos += 1 while pos < n && !@filter.member?(cps[pos])
            run_start = pos
            pos += 1 while pos < n && @filter.member?(cps[pos])
            run_limit = pos
            break if run_start == run_limit

            pos = apply_steps(cps, run_start, run_limit)
          end
        else
          apply_steps(cps, 0, cps.length)
        end
        cps
      end

      def apply_steps(cps, start, limit)
        @steps.each do |step|
          limit = step.apply(cps, start, limit)
        end
        limit
      end
    end

    # Marks an unsupported transform (compiled with a reason).
    Unsupported = Struct.new(:reason)

    # --- character utilities ----------------------------------------------

    module TextUtil
      WS_CHARS = " \t\n\r\f\v\u0085\u200e\u200f\u2028\u2029"
      module_function

      def ws?(c)
        c ? WS_CHARS.include?(c) : false
      end

      def name_start?(c)
        c && c.match?(/\p{L}/)
      end

      def name_char?(c)
        c && c.match?(/[\p{L}\p{N}_]/)
      end

      # A transform-ID name at chars[i]: identifier characters with
      # optional "-" / "/" separators (Hiragana-Katakana, Latin-Greek/UNGEGN).
      def scan_name(chars, i)
        return nil unless name_start?(chars[i])

        j = i + 1
        j += 1 while name_char?(chars[j])
        loop do
          sep = chars[j]
          break unless sep == "-" || sep == "/"
          break unless name_char?(chars[j + 1])

          j += 2
          j += 1 while name_char?(chars[j])
        end
        chars[i...j].join
      end
    end

    # --- UnicodeSet expressions in rule text ------------------------------

    # Parses a UnicodeSet expression (`[ ... ]`) of a transform rule
    # against the sealed unicode-properties artifact: ranges, nesting,
    # `^` complement, `&` intersection, `-` difference, `[:name:]` /
    # `\p{...}` / `\P{...}` properties, `\uXXXX` escapes, `$` as the
    # aether U+FFFF and `$var` variable sets. `{...}` string elements
    # are not supported. Operates on a character array.
    class SetReader
      def initialize(chars, pos, properties, var_set = nil)
        @chars = chars
        @pos = pos
        @props = properties
        @var_set = var_set
      end

      attr_reader :pos

      # Parse `[ ... ]` at @pos; returns [UnicodeSet, end_pos].
      def parse_bracket
        raise UnsupportedTransformError, "expected [" unless @chars[@pos] == "["
        return parse_posix if @chars[@pos + 1] == ":"

        @pos += 1
        negate = false
        if @chars[@pos] == "^"
          negate = true
          @pos += 1
        end
        set = parse_content("]")
        raise UnsupportedTransformError, "unterminated UnicodeSet" unless @chars[@pos] == "]"

        @pos += 1
        set = set.complement if negate
        [set, @pos]
      end

      # Parse `[:name:]` at @pos; returns [set, end_pos].
      def parse_posix
        save = @pos
        @pos += 1
        raise UnsupportedTransformError, "bad property set" unless @chars[@pos] == ":"

        @pos += 1
        skip_ws
        negate = false
        if @chars[@pos] == "^"
          negate = true
          @pos += 1
        end
        name = +""
        while (c = @chars[@pos])
          if c == ":" && @chars[@pos + 1] == "]"
            @pos += 2
            return [SetExpr.of(@props.property(name.strip, negate)), @pos]
          end
          name << c
          @pos += 1
        end
        @pos = save
        raise UnsupportedTransformError, "unterminated property set"
      end

      # Parse `\p{...}` / `\P{...}` at @pos; returns [set, end_pos].
      def parse_property_escape
        unless @chars[@pos] == "\\" && (@chars[@pos + 1] == "p" || @chars[@pos + 1] == "P") &&
               @chars[@pos + 2] == "{"
          raise UnsupportedTransformError, "bad property escape"
        end

        negate = @chars[@pos + 1] == "P"
        @pos += 3
        name = +""
        while (c = @chars[@pos])
          if c == "}"
            @pos += 1
            return [SetExpr.of(@props.property(name.strip, negate)), @pos]
          end
          name << c
          @pos += 1
        end
        raise UnsupportedTransformError, "unterminated property escape"
      end

      private

      def parse_content(stop)
        # Accumulate the plain union as raw ranges (a UnicodeSet
        # normalize per item would be quadratic on the big Han sets);
        # materialize a SetExpr only for the set operators. String
        # elements (`{abc}`) collect beside the ranges.
        ranges = []
        strings = []
        pending = nil # a single code point that a following '-' may range with
        loop do
          skip_ws
          c = @chars[@pos]
          break if c.nil? || c == stop

          case c
          when "&"
            @pos += 1
            cur = SetExpr.new(UnicodeSet.new(ranges), strings).intersect(parse_chunk(stop))
            ranges = cur.ranges.ranges.dup
            strings = cur.strings.dup
            pending = nil
          when "-"
            if pending.nil? && ranges.empty? && strings.empty?
              ranges << [0x2D, 0x2D]
              @pos += 1
              next
            end
            save = @pos
            @pos += 1
            skip_ws
            if pending && peek_single_char(stop)
              c2 = read_char_item(stop)
              if c2
                lo, hi = [pending, c2].minmax
                ranges << [lo, hi]
                pending = nil
                next
              end
            end
            @pos = save + 1
            skip_ws
            if @pos >= @chars.length || @chars[@pos] == stop
              ranges << [0x2D, 0x2D]
              next
            end
            cur = SetExpr.new(UnicodeSet.new(ranges), strings).difference(parse_chunk(stop))
            ranges = cur.ranges.ranges.dup
            strings = cur.strings.dup
            pending = nil
          else
            set, single = parse_item(stop)
            ranges.concat(set.ranges.ranges)
            strings.concat(set.strings)
            pending = single
          end
        end
        SetExpr.new(UnicodeSet.new(ranges), strings)
      end

      # One operand of `&` / `-`: a bracketed set, property, variable
      # reference or single character.
      def parse_chunk(stop)
        skip_ws
        if @pos >= @chars.length || @chars[@pos] == stop
          raise UnsupportedTransformError, "missing set operand"
        end

        set, = parse_item(stop)
        set
      end

      def parse_item(_stop)
        c = @chars[@pos]
        case c
        when "["
          set, = parse_bracket
          [set, nil]
        when "\\"
          if @chars[@pos + 1] == "p" || @chars[@pos + 1] == "P"
            set, = parse_property_escape
            [set, nil]
          else
            cp = read_escape
            [SetExpr.point(cp), cp]
          end
        when "$"
          if TextUtil.name_start?(@chars[@pos + 1])
            @pos += 1
            start = @pos
            @pos += 1 while TextUtil.name_char?(@chars[@pos])
            name = @chars[start...@pos].join
            set = @var_set ? @var_set.call(name) : nil
            raise UnsupportedTransformError, "undefined variable $#{name} in a set" unless set

            [set, nil]
          else
            @pos += 1
            [SetExpr.point(ETHER), ETHER]
          end
        when "{"
          [parse_string_element, nil]
        when "]"
          raise UnsupportedTransformError, "unexpected ] in UnicodeSet"
        else
          cp = read_char_item(nil)
          raise UnsupportedTransformError, "unexpected #{c.inspect} in UnicodeSet" if cp.nil?

          [SetExpr.point(cp), cp]
        end
      end

      # A UnicodeSet string element at @pos: `{...}` — a sequence of
      # code points matched as one alternative (ICU's string elements,
      # e.g. {ԵՎ} or {t͡ʃ}; escapes allowed).
      def parse_string_element
        @pos += 1
        cps = []
        loop do
          c = @chars[@pos]
          raise UnsupportedTransformError, "unterminated string element" if c.nil?

          if c == "}"
            @pos += 1
            break
          end
          if c == "\\"
            cps << read_escape
          else
            cps << c.ord
            @pos += 1
          end
        end
        raise UnsupportedTransformError, "empty string element" if cps.empty?

        SetExpr.new(UnicodeSet.empty, [cps])
      end

      # Truthy if a single-character item is next (else nil).
      def peek_single_char(stop)
        c = @chars[@pos]
        return nil if c.nil? || c == stop || c == "]" || c == "&" || c == "-" || c == "[" || c == "{"
        return nil if c == "\\" && (@chars[@pos + 1] == "p" || @chars[@pos + 1] == "P")
        return nil if c == "$" && TextUtil.name_start?(@chars[@pos + 1])

        true
      end

      def read_char_item(_stop)
        c = @chars[@pos]
        if c == "\\"
          return nil if @chars[@pos + 1] == "p" || @chars[@pos + 1] == "P"

          read_escape
        elsif c == "$" && !TextUtil.name_start?(@chars[@pos + 1])
          @pos += 1
          ETHER
        else
          @pos += 1
          c.ord
        end
      end

      def read_escape
        # @pos at '\'
        c = @chars[@pos + 1]
        raise UnsupportedTransformError, "trailing backslash" if c.nil?

        case c
        when "u"
          hex = @chars[@pos + 2, 4].join
          raise UnsupportedTransformError, "bad \\u escape" unless hex.match?(/\A[0-9A-Fa-f]{4}\z/)

          @pos += 6
          hex.to_i(16)
        when "U"
          hex = @chars[@pos + 2, 8].join
          raise UnsupportedTransformError, "bad \\U escape" unless hex.match?(/\A[0-9A-Fa-f]{8}\z/)

          @pos += 10
          hex.to_i(16)
        when "x"
          if @chars[@pos + 2] == "{"
            j = @pos + 3
            hex = +""
            while (ch = @chars[j]) && ch != "}"
              hex << ch
              j += 1
            end
            unless @chars[j] == "}" && hex.match?(/\A[0-9A-Fa-f]{1,6}\z/)
              raise UnsupportedTransformError, "bad \\x escape"
            end

            @pos = j + 1
            hex.to_i(16)
          else
            hex = @chars[@pos + 2, 2].join
            raise UnsupportedTransformError, "bad \\x escape" unless hex.match?(/\A[0-9A-Fa-f]{2}\z/)

            @pos += 4
            hex.to_i(16)
          end
        when "c"
          ch = @chars[@pos + 2]
          raise UnsupportedTransformError, "bad \\c escape" if ch.nil?

          @pos += 3
          ch.upcase.ord - 64
        when "t" then @pos += 2; 0x09
        when "n" then @pos += 2; 0x0A
        when "r" then @pos += 2; 0x0D
        else
          @pos += 2
          c.ord
        end
      end

      def skip_ws
        @pos += 1 while TextUtil.ws?(@chars[@pos])
      end

      def point_set(cp)
        SetExpr.point(cp)
      end
    end

    # --- pattern half parser ----------------------------------------------

    # Parses one side of a conversion rule (or a variable definition's
    # right side) into the element list plus the `{`/`}` context marks,
    # the `|` cursor, the `@` cursor offset and the anchors.
    class HalfReader
      def initialize(properties, variables, capture_counter)
        @props = properties
        @variables = variables
        @capture_counter = capture_counter
        @defining = nil
      end

      attr_accessor :defining

      def parse(text)
        parse_chars(text.chars)
      end

      def parse_chars(chars)
        elements = []
        ante = nil
        post = nil
        cursor = nil
        cursor_offset = 0
        cursor_offset_pos = nil
        anchor_start = false
        anchor_end = false
        i = 0
        n = chars.length
        while i < n
          ch = chars[i]
          if TextUtil.ws?(ch)
            i += 1
            next
          end
          case ch
          when "\\"
            if chars[i + 1] == "p" || chars[i + 1] == "P"
              set, i = SetReader.new(chars, i, @props, var_set_proc).parse_property_escape
              elements << CharSet.new(set)
            else
              cp, i = read_escape(chars, i)
              elements << Lit.new([cp].freeze)
            end
          when "'"
            str, i = read_quoted(chars, i)
            elements << Lit.new(str.codepoints.freeze) unless str.empty?
          when "["
            set, i = SetReader.new(chars, i, @props, var_set_proc).parse_bracket
            elements << CharSet.new(set)
          when "("
            @capture_counter[0] += 1
            cap = @capture_counter[0]
            close = matching_paren(chars, i + 1)
            raise UnsupportedTransformError, "unclosed ( in rule" unless close

            inner = parse_chars(chars[(i + 1)...close])
            if inner.ante || inner.post || inner.cursor || inner.anchor_start ||
               inner.anchor_end || inner.cursor_offset != 0
              raise UnsupportedTransformError, "context markers inside a group"
            end

            elements << Group.new(inner.elements, cap)
            i = close + 1
          when ")"
            raise UnsupportedTransformError, "unmatched ) in rule"
          when "$"
            nxt = chars[i + 1]
            if nxt && nxt.match?(/[1-9]/)
              j = i + 1
              j += 1 while chars[j] && chars[j].match?(/[0-9]/)
              elements << Ref.new(chars[(i + 1)...j].join.to_i)
              i = j
            elsif TextUtil.name_start?(nxt)
              j = i + 2
              j += 1 while TextUtil.name_char?(chars[j])
              name = chars[(i + 1)...j].join
              if @variables.key?(name)
                elements << Seq.new(@variables[name])
              elsif @defining && @defining == name && !defined_placeholder?(elements)
                elements << VarRef.new(name)
              else
                raise UnsupportedTransformError, "undefined variable $#{name}"
              end
              i = j
            else
              anchor_end = true
              i += 1
            end
          when "&"
            fn, i = read_function(chars, i)
            elements << fn
          when "."
            elements << CharSet.new(dot_set)
            i += 1
          when "*", "+", "?"
            raise UnsupportedTransformError, "misplaced quantifier" if elements.empty?

            atom = elements.pop
            min, max = { "*" => [0, nil], "+" => [1, nil], "?" => [0, 1] }[ch]
            elements << Repeat.new(atom, min, max)
            i += 1
          when "{"
            raise UnsupportedTransformError, "multiple before contexts" unless ante.nil?

            ante = elements.length
            i += 1
          when "}"
            post = elements.length
            i += 1
          when "|"
            cursor = elements.length
            i += 1
          when "@"
            if cursor_offset.negative?
              raise UnsupportedTransformError, "misplaced @" unless elements.empty?

              cursor_offset -= 1
            elsif cursor_offset.positive?
              unless elements.length == cursor_offset_pos && cursor.nil?
                raise UnsupportedTransformError, "misplaced @"
              end

              cursor_offset += 1
            elsif cursor == 0 && elements.empty?
              cursor_offset = -1
            elsif cursor.nil?
              cursor_offset_pos = elements.length
              cursor_offset = 1
            else
              raise UnsupportedTransformError, "misplaced @"
            end
            i += 1
          when "^"
            raise UnsupportedTransformError, "misplaced ^" unless elements.empty? && !anchor_start

            anchor_start = true
            i += 1
          else
            elements << Lit.new([ch.ord].freeze)
            i += 1
          end
        end
        Half.new(elements, ante, post, cursor, cursor_offset,
                 anchor_start, anchor_end)
      end

      private

      def defined_placeholder?(elements)
        elements.any? { |el| el.is_a?(VarRef) }
      end

      def var_set_proc
        return nil if @variables.empty?

        lambda do |name|
          elements = @variables[name]
          return nil if elements.nil?

          char_set_of(elements)
        end
      end

      def char_set_of(elements)
        acc = SetExpr.empty
        elements.each do |el|
          case el
          when Lit
            if el.cps.length == 1
              acc = acc.union(SetExpr.point(el.cps[0]))
            else
              raise UnsupportedTransformError, "a multi-character variable cannot be used inside a set"
            end
          when CharSet
            acc = acc.union(el.set)
          when Seq
            acc = acc.union(char_set_of(el.children))
          when Group
            acc = acc.union(char_set_of(el.children))
          when Repeat
            acc = acc.union(char_set_of([el.child]))
          else
            raise UnsupportedTransformError, "a variable of this shape cannot be used inside a set"
          end
        end
        acc
      end

      def dot_set
        @dot_set ||= begin
          reader = SetReader.new("[^[:Zp:][:Zl:]\\r\\n$]".chars, 0, @props, nil)
          set, = reader.parse_bracket
          set
        end
      end

      def matching_paren(chars, start)
        depth = 1
        i = start
        n = chars.length
        while i < n
          c = chars[i]
          if c == "\\"
            i += 2
            next
          elsif c == "'"
            _, i = read_quoted(chars, i)
            next
          elsif c == "["
            # A set in the scan may reference a variable: resolve it
            # with the half's variable table so the bracket balances.
            _, i = SetReader.new(chars, i, @props, var_set_proc).parse_bracket
            next
          elsif c == "("
            depth += 1
          elsif c == ")"
            depth -= 1
            return i if depth.zero?
          end
          i += 1
        end
        nil
      end

      def read_quoted(chars, i)
        # chars[i] == "'"
        return ["'", i + 2] if chars[i + 1] == "'"

        out = +""
        j = i + 1
        n = chars.length
        loop do
          k = j
          k += 1 while k < n && chars[k] != "'"
          raise UnsupportedTransformError, "unterminated quote" if k >= n

          out << chars[j...k].join
          if chars[k + 1] == "'"
            out << "'"
            j = k + 2
          else
            return [out, k + 1]
          end
        end
      end

      def read_escape(chars, i)
        c = chars[i + 1]
        raise UnsupportedTransformError, "trailing backslash" if c.nil?

        case c
        when "u"
          hex = chars[i + 2, 4].join
          raise UnsupportedTransformError, "bad \\u escape" unless hex.match?(/\A[0-9A-Fa-f]{4}\z/)

          [hex.to_i(16), i + 6]
        when "U"
          hex = chars[i + 2, 8].join
          raise UnsupportedTransformError, "bad \\U escape" unless hex.match?(/\A[0-9A-Fa-f]{8}\z/)

          [hex.to_i(16), i + 10]
        when "x"
          if chars[i + 2] == "{"
            j = i + 3
            hex = +""
            while (ch = chars[j]) && ch != "}"
              hex << ch
              j += 1
            end
            unless chars[j] == "}" && hex.match?(/\A[0-9A-Fa-f]{1,6}\z/)
              raise UnsupportedTransformError, "bad \\x escape"
            end

            [hex.to_i(16), j + 1]
          else
            hex = chars[i + 2, 2].join
            raise UnsupportedTransformError, "bad \\x escape" unless hex.match?(/\A[0-9A-Fa-f]{2}\z/)

            [hex.to_i(16), i + 4]
          end
        when "c"
          ch = chars[i + 2]
          raise UnsupportedTransformError, "bad \\c escape" if ch.nil?

          [ch.upcase.ord - 64, i + 3]
        when "t" then [0x09, i + 2]
        when "n" then [0x0A, i + 2]
        when "r" then [0x0D, i + 2]
        else
          [c.ord, i + 2]
        end
      end

      # &Name(args): a transform applied to the captured text.
      def read_function(chars, i)
        j = i + 1
        j += 1 while TextUtil.ws?(chars[j])
        name = TextUtil.scan_name(chars, j)
        raise UnsupportedTransformError, "malformed function call" unless name

        j += name.length
        j += 1 while TextUtil.ws?(chars[j])
        raise UnsupportedTransformError, "function call without ( : #{name}" unless chars[j] == "("

        close = matching_paren(chars, j + 1)
        raise UnsupportedTransformError, "unclosed function call" unless close

        args = parse_chars(chars[(j + 1)...close])
        if args.ante || args.post || args.cursor || args.anchor_start ||
           args.anchor_end || args.cursor_offset != 0
          raise UnsupportedTransformError, "context markers inside a function call"
        end

        [Func.new(name, args.elements), close + 1]
      end
    end

    # Compiles one transform's rule text for one direction into the
    # steps and the global filter (ICU's TransliteratorParser for a
    # RuleBasedTransliterator, without the stand-in indirection).
    class RuleCompiler
      attr_reader :filter, :steps

      def initialize(artifact, properties, direction, stack)
        @props = properties
        @direction = direction.to_s == "forward" ? :forward : :reverse
        @stack = stack
        @variables = {}
        @steps = []
        @rules = []
        @filter = nil
        @capture_counter = [0]
        @half = HalfReader.new(properties, @variables, @capture_counter)
      end

      def compile(rule_text)
        each_statement(rule_text.chars) do |stmt|
          begin
            if stmt.start_with?("::")
              flush
              handle_id_rule(stmt[2..].strip)
            else
              op_pos, op_len, kind = self.class.find_operator(stmt)
              raise UnsupportedTransformError, "rule without an operator" unless kind

              case kind
              when :define
                handle_variable_def(stmt, op_pos, op_len)
              else
                handle_conversion(stmt, op_pos, op_len, kind)
              end
            end
          rescue UnsupportedTransformError => e
            raise UnsupportedTransformError,
                  "#{e.message} (rule: #{stmt[0, 90].inspect})"
          end
        end
        flush
        @steps.reverse! if @direction == :reverse
        self
      end

      # The top-level operator of a rule statement: `=`, `→`/`←`/`↔`,
      # the ASCII forms `>`, `<`, `<>`, at depth 0 outside quotes, sets
      # and escapes. Returns [char_index, length, kind].
      def self.find_operator(s)
        chars = s.chars
        i = 0
        n = chars.length
        depth = 0
        quote = nil
        while i < n
          c = chars[i]
          if c == "\\"
            i += 2
            next
          end
          if quote
            quote = nil if c == quote
            i += 1
            next
          end
          case c
          when "'"
            quote = c if depth.zero?
            i += 1
          when "["
            depth += 1
            i += 1
          when "]"
            depth = [depth - 1, 0].max
            i += 1
          when "=", ">", "<", "→", "←", "↔"
            if depth.zero?
              if c == "<" && chars[i + 1] == ">"
                return [i, 2, :both]
              end

              kind = { "=" => :define, ">" => :forward, "→" => :forward,
                       "<" => :backward, "←" => :backward,
                       "↔" => :both }[c]
              return [i, 1, kind]
            end
            i += 1
          else
            i += 1
          end
        end
        nil
      end

      private

      def flush
        return if @rules.empty?

        @steps << GroupStep.new(@rules)
        @rules = []
      end

      # `;`-terminated statements; `#` starts a comment to the end of
      # the line outside quotes and sets.
      def each_statement(chars)
        buf = +""
        i = 0
        n = chars.length
        depth = 0
        quote = nil
        while i < n
          c = chars[i]
          # Inside a quoted literal nothing is an escape (a quote is
          # closed only by the next quote, and `''` toggles closed and
          # open again) — so a backslash there is an ordinary character
          # ('\\' is the one-character string "\\").
          if quote
            buf << c
            quote = nil if c == quote
            i += 1
            next
          end
          if c == "\\" && i + 1 < n
            buf << c << chars[i + 1]
            i += 2
            next
          end
          if c == "'" && depth.zero?
            quote = c
            buf << c
            i += 1
            next
          end
          if c == "#" && depth.zero?
            i += 1 while i < n && chars[i] != "\n"
            next
          end
          if c == "["
            depth += 1
          elsif c == "]"
            depth = [depth - 1, 0].max
          end
          if c == ";" && depth.zero?
            s = buf.strip
            yield s unless s.empty?
            buf = +""
            i += 1
            next
          end
          buf << c
          i += 1
        end
        s = buf.strip
        yield s unless s.empty?
      end

      def handle_variable_def(stmt, op_pos, op_len)
        lhs = stmt[0...op_pos].strip
        rhs = stmt[(op_pos + op_len)..].strip
        m = /\A\$(\p{L}[\p{L}\p{N}_]*)\z/.match(lhs)
        raise UnsupportedTransformError, "malformed variable definition #{lhs.inspect}" unless m

        name = m[1]
        @half.defining = name
        @capture_counter[0] = 0
        value = @half.parse(rhs)
        @half.defining = nil
        if value.ante || value.post || value.cursor || value.anchor_start ||
           value.anchor_end || value.cursor_offset != 0
          raise UnsupportedTransformError, "context markers in the definition of $#{name}"
        end

        @variables[name] = value.elements
      end

      def handle_conversion(stmt, op_pos, op_len, kind)
        active = case @direction
                 when :forward then kind == :forward || kind == :both
                 else kind == :backward || kind == :both
                 end
        return unless active

        lhs_text = stmt[0...op_pos]
        rhs_text = stmt[(op_pos + op_len)..]

        @capture_counter[0] = 0
        @half.defining = nil
        lhs = @half.parse(lhs_text)
        rhs = @half.parse(rhs_text)

        lhs, rhs = rhs, lhs if @direction == :reverse

        if kind == :both
          rhs = strip_context(rhs)
          lhs = clear_cursor(lhs)
        end

        if rhs.ante || rhs.post || rhs.anchor_start || rhs.anchor_end
          raise UnsupportedTransformError, "context or anchor on the result side"
        end
        if lhs.cursor
          raise UnsupportedTransformError, "cursor on the input side"
        end

        a = lhs.ante || 0
        b = lhs.post || lhs.elements.length
        raise UnsupportedTransformError, "misplaced context braces" if b < a

        ante = lhs.elements[0...a].freeze
        key = lhs.elements[a...b].freeze
        post = (lhs.elements[b..] || []).freeze

        ra = rhs.ante || 0
        rb = rhs.post || rhs.elements.length
        res_elements = rhs.elements[ra...rb]
        cursor_index = rhs.cursor ? [rhs.cursor - ra, 0].max : nil
        if cursor_index && cursor_index > res_elements.length
          raise UnsupportedTransformError, "cursor outside the result text"
        end

        units = flatten_output(res_elements)
        cursor_units = cursor_index ? flatten_output(res_elements[0...cursor_index]).length : nil
        validate_refs(ante, key, post, units)

        @rules << Rule.new(ante, key, post, units.freeze, cursor_units,
                           rhs.cursor_offset, lhs.anchor_start, lhs.anchor_end)
      end

      def strip_context(half)
        a = half.ante || 0
        b = half.post || half.elements.length
        elems = half.elements[a...b]
        cursor = half.cursor && (half.cursor - a)
        Half.new(elems, nil, nil, cursor, half.cursor_offset, false, false)
      end

      def clear_cursor(half)
        Half.new(half.elements, half.ante, half.post, nil, 0,
                 half.anchor_start, half.anchor_end)
      end

      def flatten_output(elements)
        units = []
        elements.each do |el|
          case el
          when Lit
            el.cps.each { |cp| units << [:cp, cp].freeze }
          when Seq
            units.concat(flatten_output(el.children))
          when Ref
            units << [:ref, el.index].freeze
          when Func
            units << [:func, el.name, flatten_output(el.args).freeze].freeze
          when VarRef
            raise UnsupportedTransformError, "a variable cannot be defined recursively"
          else
            raise UnsupportedTransformError, "a #{el.class} element is not allowed in a result"
          end
        end
        units
      end

      def validate_refs(ante, key, post, units)
        refs = []
        (ante + key + post).each { |el| refs.concat(collect_refs(el)) }
        refs.concat(collect_unit_refs(units))
        max = @capture_counter[0]
        refs.each do |n|
          if n < 1 || n > max
            raise UnsupportedTransformError, "segment reference $#{n} has no capture"
          end
        end
      end

      def collect_refs(el)
        case el
        when Lit, CharSet then []
        when Seq, Group then el.children.flat_map { |c| collect_refs(c) }
        when Repeat then collect_refs(el.child)
        when Ref then [el.index]
        else []
        end
      end

      def collect_unit_refs(units)
        units.flat_map do |u|
          case u[0]
          when :ref then [u[1]]
          when :func then collect_unit_refs(u[2])
          else []
          end
        end
      end

      # A `::` statement: a transform invocation or a global filter.
      def handle_id_rule(text)
        chars = text.chars
        spec = parse_single_id(chars)
        unless spec == :not_single
          return if spec.nil?

          @steps << Transforms.step_for(spec[:name], spec[:filter],
                                        inverse: spec[:inverse], stack: @stack)
          return
        end

        gf = parse_global_filter(chars)
        raise UnsupportedTransformError, "unparseable transform rule :: #{text.inspect}" unless gf

        set, with_parens = gf
        applies = (@direction == :forward) == (with_parens.zero?)
        return unless applies
        raise UnsupportedTransformError, "multiple global filters" if @filter

        @filter = set
      end

      def parse_global_filter(chars)
        i = 0
        i += 1 while TextUtil.ws?(chars[i])
        with_parens = 0
        if chars[i] == "("
          with_parens = 1
          i += 1
          i += 1 while TextUtil.ws?(chars[i])
        end
        return nil unless chars[i] == "["

        set, pos = SetReader.new(chars, i, @props, nil).parse_bracket
        rest = chars[pos..].to_a.join.strip
        if with_parens == 1
          return nil unless rest == ")"

          rest = ""
        end
        return nil unless rest.empty?

        [set, with_parens]
      end

      # Parse the ID part of a `::` rule into {name:, filter:, inverse:},
      # nil (no active part in this direction), or :not_single.
      def parse_single_id(chars)
        i = 0
        n = chars.length
        skip = lambda { i += 1 while TextUtil.ws?(chars[i]) }
        skip.call
        f0 = nil
        if chars[i] == "["
          f0, i = SetReader.new(chars, i, @props, nil).parse_bracket
          skip.call
        end
        saw_paren = false
        specs_a = nil
        specs_b = nil
        if chars[i] == "("
          saw_paren = true
          i += 1
          skip.call
          f1 = nil
          if chars[i] == "["
            f1, i = SetReader.new(chars, i, @props, nil).parse_bracket
            skip.call
          end
          name1 = TextUtil.scan_name(chars, i)
          i += name1.length if name1
          skip.call
          return :not_single unless chars[i] == ")"

          i += 1
          if name1.nil?
            # `:: ([set])` is the inverse global filter; `:: [set] ()` is invalid
            return :not_single if f1 || f0

            specs_b = nil # `:: ()` — the null transform
          else
            specs_b = { name: name1, filter: f1 }
          end
        else
          name0 = TextUtil.scan_name(chars, i)
          return :not_single unless name0

          i += name0.length
          specs_a = { name: name0, filter: f0 }
          skip.call
          if chars[i] == "("
            saw_paren = true
            i += 1
            skip.call
            f1 = nil
            if chars[i] == "["
              f1, i = SetReader.new(chars, i, @props, nil).parse_bracket
              skip.call
            end
            name1 = TextUtil.scan_name(chars, i)
            i += name1.length if name1
            skip.call
            return :not_single unless chars[i] == ")"

            i += 1
            specs_b = name1 ? { name: name1, filter: f1 } : nil
          end
        end
        skip.call
        raise UnsupportedTransformError, "trailing text in transform rule :: #{chars.join.inspect}" if i < n

        if @direction == :forward
          specs_a ? { name: specs_a[:name], filter: specs_a[:filter], inverse: false } : nil
        elsif saw_paren
          specs_b ? { name: specs_b[:name], filter: specs_b[:filter], inverse: false } : nil
        else
          { name: specs_a[:name], filter: specs_a[:filter], inverse: true }
        end
      end
    end

    # --- the fullwidth/halfwidth builtin maps -----------------------------

    # Halfwidth-Fullwidth: the Unicode Halfwidth and Fullwidth Forms
    # compatibility expansions (ASCII printable → fullwidth forms, the
    # halfwidth katakana/punctuation/hangul block and the halfwidth
    # symbols → their fullwidth forms). Verified against ICU 78 over the
    # whole BMP.
    HALFWIDTH_TO_FULLWIDTH = begin
      m = { 0x20 => [0x3000].freeze }
      (0x21..0x7E).each { |c| m[c] = [c + 0xFEE0].freeze }
      (0xFF61..0xFFDC).each { |c| m[c] = [c].pack("U").unicode_normalize(:nfkc).codepoints.freeze }
      (0xFFE8..0xFFEE).each { |c| m[c] = [c].pack("U").unicode_normalize(:nfkc).codepoints.freeze }
      { 0xA2 => 0xFFE0, 0xA3 => 0xFFE1, 0xA5 => 0xFFE5, 0xA6 => 0xFFE4,
        0xAC => 0xFFE2, 0xAF => 0xFFE3, 0x20A9 => 0xFFE6 }.each do |k, v|
        m[k] = [v].freeze
      end
      m.freeze
    end

    # Fullwidth-Halfwidth: the inverse map (fullwidth forms → halfwidth
    # forms), with the voiced/semi-voiced katakana decomposing to
    # base + halfwidth mark (ガ → ｶﾞ).
    FULLWIDTH_TO_HALFWIDTH = begin
      rev = {}
      HALFWIDTH_TO_FULLWIDTH.each do |hw, full|
        rev[full[0]] ||= hw if full.length == 1
      end
      rev.freeze
    end

    class << self
      # The transform catalogue: one record per baked CLDR transform,
      # sorted by id, each carrying its metadata and the `supported`
      # flag (its rules compile and every transform it invokes is
      # supported).
      def listing
        Cldr.transforms["transforms"].map do |rec|
          id = rec["id"]
          supported = supported?(id, "forward") &&
                      (rec["direction"] == "both" ? supported?(id, "backward") : true)
          {
            "id" => id, "aliases" => rec["aliases"],
            "backward_aliases" => rec["backward_aliases"],
            "source" => rec["source"], "target" => rec["target"],
            "direction" => rec["direction"], "visibility" => rec["visibility"],
            "variant" => rec["variant"], "draft" => rec["draft"],
            "supported" => supported
          }
        end.sort_by { |h| h["id"] }
      end

      # Resolve a transform id through the baked alias index (CLDR ids,
      # the BCP 47-style aliases, the backward aliases, the predefined
      # operations and the CLDR script-name aliases like Hira-Latin):
      # { "transform" => canonical id, "direction" => "forward" |
      # "backward", "supported" => bool }, or nil for an unknown id.
      def lookup(id)
        key = id.to_s.strip
        return nil if key.empty?

        op = predef_op(key)
        if op
          return { "transform" => PREDEF_NAMES[op], "direction" => "forward",
                   "supported" => true }
        end

        entry = alias_lookup(key)
        return nil unless entry

        tid = entry["transform"]
        dir = entry["direction"]
        { "transform" => tid, "direction" => dir,
          "supported" => supported?(tid, dir) }
      end

      # Apply a transform (or a predefined operation) to text. Raises
      # UnknownTransformError for an id no alias names and
      # UnsupportedTransformError for a known transform whose rules are
      # outside the engine's scope.
      def transliterate(text, id)
        key = id.to_s.strip
        op = predef_op(key)
        if op
          cps = text.to_s.codepoints
          apply_predef(op, cps, 0, cps.length)
          return cps.pack("U*")
        end

        entry = alias_lookup(key)
        raise UnknownTransformError, "unknown transform #{id.inspect}" unless entry

        compiled = compiled_for(entry["transform"], entry["direction"])
        compiled.apply_text(text.to_s)
      end

      # --- engine internals (used by the compiled transform) ------------

      # Resolve a name appearing in a `::` rule (or a `&Name(...)`
      # function) to a step. `inverse` asks for the inverse ID (the
      # special inverses for the predefined transforms, the swapped
      # source-target for a data transform).
      def step_for(name, filter, inverse:, stack:)
        if inverse
          op = predef_op(name)
          if op
            inv = SPECIAL_INVERSE[op]
            raise UnsupportedTransformError, "no inverse for #{PREDEF_NAMES[op]}" if inv.nil?

            return InvokeStep.new(op: inv, filter: filter)
          end
          swapped = swap_id(name)
          raise UnsupportedTransformError, "no inverse for #{name}" if swapped.nil?

          entry = alias_lookup(swapped)
          unless entry
            raise UnsupportedTransformError,
                  "the inverse of #{name} (#{swapped}) is not in the package"
          end

          return validated_step(entry, filter, stack)
        end

        op = predef_op(name)
        return InvokeStep.new(op: op, filter: filter) if op

        entry = alias_lookup(name)
        unless entry
          raise UnsupportedTransformError,
                "references #{name}, which is not in the package"
        end

        validated_step(entry, filter, stack)
      end

      def validated_step(entry, filter, stack)
        # force compilation now so an unsupported dependency marks this
        # transform unsupported too
        compiled_for(entry["transform"], entry["direction"], stack)
        InvokeStep.new(target: [entry["transform"], entry["direction"]],
                       filter: filter)
      end

      def swap_id(name)
        base, variant = name.split("/", 2)
        parts = base.split("-")
        return nil unless parts.length == 2

        swapped = "#{parts[1]}-#{parts[0]}"
        swapped += "/#{variant}" if variant
        swapped
      end

      def apply_function(name, cps)
        op = predef_op(name)
        if op
          out = cps.dup
          apply_predef(op, out, 0, out.length)
          return out
        end
        entry = alias_lookup(name)
        unless entry
          raise UnsupportedTransformError, "function transform #{name.inspect} is not in the package"
        end

        compiled = compiled_for(entry["transform"], entry["direction"])
        out = cps.dup
        compiled.apply(out)
        out
      end

      # Run a compiled transform's steps over cps[start...limit];
      # returns the new limit.
      def apply_steps(compiled, cps, start, limit)
        compiled.apply_steps(cps, start, limit)
      end

      # Apply a predefined operation to cps[start...limit]; returns the
      # new limit.
      def apply_predef(op, cps, start, limit)
        slice = cps[start...limit]
        out = case op
              when :null
                return start + slice.length
              when :remove
                []
              when :fullwidth_halfwidth
                fullwidth_to_halfwidth(slice)
              when :halfwidth_fullwidth
                halfwidth_to_fullwidth(slice)
              when :nfc, :nfd, :nfkc, :nfkd
                normalize_cps(op, slice)
              when :title
                titlecase_cps(cps, start, limit)
              else
                str = slice.pack("U*")
                norm = case op
                       when :lower then str.downcase
                       when :upper then str.upcase
                       else raise UnsupportedTransformError, "unknown predefined transform #{op.inspect}"
                       end
                norm.codepoints
              end
        cps[start...limit] = out
        start + out.length
      end

      # Any-Title (ICU's TitlecaseTransliterator): the first cased
      # character of each word is titlecased and the rest of the word
      # lowercased; a word starts at the start of the run or after an
      # uncased, non-case-ignorable character (case-ignorable characters
      # are copied unchanged and keep the mode); the preceding context
      # of the run decides the starting mode (`cased case-ignorable*` →
      # lowercase mode). Full case mappings are used (Ruby's capitalize /
      # downcase over one character: ǆ → ǅ, ß → Ss in titlecase).
      def titlecase_cps(cps, start, limit)
        props = unicode_properties
        cased = props.property("Cased", false)
        ignorable = props.property("Case_Ignorable", false)

        do_title = true
        i = start - 1
        while i >= 0
          cp = cps[i]
          if cased.member?(cp)
            do_title = false
            break
          elsif !ignorable.member?(cp)
            break
          end
          i -= 1
        end

        out = []
        k = start
        while k < limit
          cp = cps[k]
          k += 1
          is_cased = cased.member?(cp)
          if !is_cased && ignorable.member?(cp)
            out << cp
            next
          end
          out.concat(case_map_one(cp, do_title ? :title : :lower))
          do_title = !is_cased
        end
        out
      end

      # One code point's full case mapping (titlecase through Ruby's
      # String#capitalize of the single character, lowercase through
      # String#downcase — both full Unicode mappings).
      def case_map_one(cp, mode)
        ch = cp.chr(Encoding::UTF_8)
        (mode == :title ? ch.capitalize : ch.downcase).codepoints
      end

      # Halfwidth-Fullwidth with the kana voiced/semi-voiced composition:
      # a mapped combining dakuten (U+3099 / U+309A) composes with the
      # preceding kana (ｶﾞ → ガ) the way ICU's transform does.
      def halfwidth_to_fullwidth(slice)
        out = []
        slice.each do |cp|
          mapped = HALFWIDTH_TO_FULLWIDTH[cp] || [cp]
          mapped.each do |m|
            if (m == 0x3099 || m == 0x309A) && !out.empty?
              comp = kana_compose_map[[out[-1], m]]
              if comp
                out[-1] = comp
                next
              end
            end
            out << m
          end
        end
        out
      end

      # NFC/NFD/NFKC/NFKD over a code point slice, pinned to the baked
      # Unicode 18.0.0 tables on every Ractor (main and worker alike):
      # the canonical decompositions and canonical combining classes
      # come from Rhoella::Collation::NFD_DECOMPOSITIONS /
      # CANONICAL_COMBINING_CLASSES (rhoella/rhoella#301), the
      # compatibility decompositions and the Full_Composition_Exclusion
      # set from the sealed normalization.json artifact (rhoella-cldr
      # 0.2.57, rhoella/rhoella#470). String#unicode_normalize is not
      # used: its Unicode version follows the Ruby runtime (Ruby 4.0
      # embeds Unicode 17) and a worker Ractor cannot read its cache —
      # the baked tables make the four forms deterministic and
      # byte-identical in every Ractor and on every Ruby.
      def normalize_cps(op, slice)
        case op
        when :nfd then worker_nfd(slice)
        when :nfc then worker_nfc(slice)
        when :nfkd then worker_nfkd(slice)
        when :nfkc then worker_nfkc(slice)
        else
          raise UnsupportedTransformError, "unknown normalization #{op.inspect}"
        end
      end

      def nfd_decompositions
        Context.current.memo([:cldr, :transforms, :nfd]) do
          Rhoella::Collation::NFD_DECOMPOSITIONS
        end
      end

      def ccc_table
        Context.current.memo([:cldr, :transforms, :ccc]) do
          Rhoella::Collation::CANONICAL_COMBINING_CLASSES
        end
      end

      # "U+XXXX" → Integer (the UCD code point spelling the baked
      # artifacts use).
      def parse_code_point(token)
        token.delete_prefix("U+").to_i(16)
      end

      # The compatibility decompositions (NFKD's extra table) from the
      # sealed normalization.json artifact: { code point => frozen
      # array of raw one-step target code points }. Parsed once per
      # Context.
      def compatibility_decompositions
        Context.current.memo([:cldr, :transforms, :nfkd]) do
          raw = Rhoella::Cldr.normalization["compatibility_decompositions"] || {}
          table = {}
          raw.each do |cp, targets|
            table[parse_code_point(cp)] = targets.map { |t| parse_code_point(t) }.freeze
          end
          table.freeze
        end
      end

      # The Full_Composition_Exclusion set from normalization.json
      # (script-specific + singleton + non-starter exclusions): a
      # composition pass must never compose one of these back.
      def composition_exclusions
        Context.current.memo([:cldr, :transforms, :compose_exclusions]) do
          raw = Rhoella::Cldr.normalization["composition_exclusions"] || []
          raw.each_with_object({}) { |t, h| h[parse_code_point(t)] = true }.freeze
        end
      end

      def worker_nfd(slice)
        out = []
        slice.each { |cp| decompose_cp(out, cp) }
        canonical_order(out)
      end

      # UAX #15 canonical ordering: stable sort of each run of
      # non-starters by combining class.
      def canonical_order(out)
        ccc = ccc_table
        i = 1
        while i < out.length
          cls = ccc[out[i]]
          if cls && cls.positive?
            j = i - 1
            while j >= 0
              prev = ccc[out[j]]
              break if prev.nil? || prev.zero? || prev <= cls

              out[j], out[j + 1] = out[j + 1], out[j]
              j -= 1
            end
          end
          i += 1
        end
        out
      end

      def decompose_cp(out, cp)
        if cp.between?(0xAC00, 0xD7A3)
          index = cp - 0xAC00
          t = index % 28
          out << (0x1100 + index / 588) << (0x1161 + (index % 588) / 28)
          out << (0x11A7 + t) if t.positive?
        elsif (d = nfd_decompositions[cp])
          out.concat(d)
        else
          out << cp
        end
      end

      # A defensive depth bound: the sealed artifact is acyclic (the
      # bake verifies it), and the canonical table is fully expanded.
      COMPAT_DEPTH_LIMIT = 32

      def worker_nfkd(slice)
        compat = compatibility_decompositions
        out = []
        slice.each { |cp| decompose_compat_cp(out, cp, compat, 0) }
        canonical_order(out)
      end

      def decompose_compat_cp(out, cp, compat, depth)
        if depth >= COMPAT_DEPTH_LIMIT
          raise UnsupportedTransformError,
                format("compatibility decomposition cycle at U+%04X", cp)
        end

        if (d = compat[cp])
          # A compatibility entry: expand through the compatibility table
          # again (compat targets may re-enter compatibility or canonical
          # decompositions).
          d.each { |c| decompose_compat_cp(out, c, compat, depth + 1) }
        elsif cp.between?(0xAC00, 0xD7A3)
          decompose_cp(out, cp)
        elsif (d = nfd_decompositions[cp])
          # A canonical decomposition: its targets are expanded through
          # the compatibility table too — a canonical target can carry a
          # compatibility decomposition of its own (U+0385 → U+00A8
          # U+0301, and U+00A8 → SPACE U+0308 under NFKD).
          d.each { |c| decompose_compat_cp(out, c, compat, depth + 1) }
        else
          out << cp
        end
      end

      # The canonical composition table (primary composites, UAX #15):
      # derived from the baked NFD tables ([a, b] → composite). The
      # singleton, non-starter and Full_Composition_Exclusion composites
      # are excluded: the singleton and non-starter shapes drop out of
      # the derivation and the exclusions (normalization.json) are
      # skipped here, so an excluded code point never shadows a
      # composable one that shares its decomposition (U+212B ANGSTROM
      # SIGN vs U+00C5: both expand to 0041 030A; only U+00C5 composes).
      def compose_table
        Context.current.memo([:cldr, :transforms, :compose]) do
          dec = nfd_decompositions
          ccc = ccc_table
          excluded = composition_exclusions
          by_seq = {}
          dec.each do |cp, d|
            next if excluded[cp]

            by_seq[d] = cp if d.length > 1
          end
          table = {}
          dec.each do |cp, d|
            next if excluded[cp]
            next if d.length < 2
            next if ccc[d[0]].to_i.positive?

            if d.length == 2
              table[[d[0], d[1]]] = cp
            else
              prefix = by_seq[d[0...-1]]
              table[[prefix, d[-1]]] = cp if prefix
            end
          end
          table
        end
      end

      def worker_nfc(slice)
        compose_cps(worker_nfd(slice))
      end

      def worker_nfkc(slice)
        compose_cps(worker_nfkd(slice))
      end

      # UAX #15 canonical composition over a canonically ordered
      # decomposition: Hangul algorithmically, the rest from the
      # derived composition table, skipping the Full_Composition_Exclusion
      # composites.
      def compose_cps(decomposed)
        ccc = ccc_table
        table = compose_table
        excluded = composition_exclusions
        out = []
        starter = nil
        last_ccc = 0
        decomposed.each do |cp|
          # Hangul composition (L + V → LV, LV + T → LVT)
          if starter && last_ccc.zero? && cp.between?(0x1161, 0x1175) &&
             out[starter].between?(0x1100, 0x1112)
            l = out[starter] - 0x1100
            out[starter] = 0xAC00 + ((l * 21) + (cp - 0x1161)) * 28
            next
          end
          if starter && last_ccc.zero? && cp.between?(0x11A8, 0x11C2) &&
             out[starter].between?(0xAC00, 0xD7A3) && ((out[starter] - 0xAC00) % 28).zero?
            out[starter] += cp - 0x11A7
            next
          end
          cls = ccc[cp].to_i
          if starter && (last_ccc.zero? || last_ccc < cls)
            comp = table[[out[starter], cp]]
            comp = nil if comp && excluded[comp]
            if comp
              out[starter] = comp
              next
            end
          end
          out << cp
          if cls.zero?
            starter = out.length - 1
            last_ccc = 0
          else
            last_ccc = cls
          end
        end
        out
      end

      # The kana + voiced mark compositions (ｶﾞ → ガ) from the baked
      # canonical decomposition table.
      def kana_compose_map
        Context.current.memo([:cldr, :transforms, :kana_compose]) do
          m = {}
          nfd_decompositions.each do |cp, d|
            next unless d.length == 2
            next unless d[1] == 0x3099 || d[1] == 0x309A

            m[[d[0], d[1]]] = cp
          end
          m
        end
      end

      def fullwidth_to_halfwidth(slice)
        out = []
        slice.each do |cp|
          r = FULLWIDTH_TO_HALFWIDTH[cp]
          if r
            out << r
          elsif cp >= 0x30A1 && cp <= 0x30FA
            d = nfd_decompositions[cp]
            if d && d.length > 1 && d.all? { |x| FULLWIDTH_TO_HALFWIDTH.key?(x) }
              d.each { |x| out << FULLWIDTH_TO_HALFWIDTH[x] }
            else
              out << cp
            end
          else
            out << cp
          end
        end
        out
      end

      # The compiled transform for (id, direction), cached per Context
      # (rhans with the rest of the compiled CLDR state on reset! /
      # data_path=). Raises UnsupportedTransformError for an unsupported
      # transform.
      def compiled_for(id, direction, stack = [])
        key = [id, direction]
        if stack.include?(key)
          raise UnsupportedTransformError, "circular transform chain through #{id}"
        end

        entry = Context.current.memo([:cldr, :transforms, :compiled, id, direction]) do
          compile_uncached(id, direction, stack + [key])
        end
        raise UnsupportedTransformError, entry.reason if entry.is_a?(Unsupported)

        entry
      end

      def supported?(id, direction)
        compiled_for(id, direction)
        true
      rescue UnsupportedTransformError
        false
      end

      private

      def compile_uncached(id, direction, stack)
        artifact = Cldr.transforms
        rec = record_index[id]
        raise UnsupportedTransformError, "no transform #{id.inspect}" unless rec

        compiler = RuleCompiler.new(artifact, unicode_properties, direction, stack)
        compiler.compile(rec["rule"])
        Compiled.new(id, direction, compiler.filter, compiler.steps)
      rescue UnsupportedTransformError => e
        Unsupported.new(e.message)
      end

      def record_index
        Context.current.memo([:cldr, :transforms, :records]) do
          Cldr.transforms["transforms"].each_with_object({}) { |r, h| h[r["id"]] = r }
        end
      end

      def unicode_properties
        Context.current.memo([:cldr, :transforms, :properties]) do
          UnicodeProperties.new(Cldr.unicode_properties)
        end
      end

      def predef_op(name)
        n = name.to_s.downcase
        return PREDEFINED[n] if PREDEFINED.key?(n)

        if n.start_with?("any-")
          rest = n[4..]
          return PREDEFINED[rest] if PREDEFINED.key?(rest)
        end
        nil
      end

      def alias_lookup(key)
        al = Cldr.transforms["aliases"]
        entry = al[key]
        return entry if entry

        norm = normalize_script_id(key)
        if norm
          entry = al[norm]
          return entry if entry
        end

        ci = ci_aliases
        entry = ci[key.downcase]
        return entry if entry

        norm ? ci[norm.downcase] : nil
      end

      def ci_aliases
        Context.current.memo([:cldr, :transforms, :ci]) do
          h = {}
          Cldr.transforms["aliases"].each { |k, v| h[k.downcase] ||= v }
          h
        end
      end

      # CLDR script-name aliases in an id: Hira-Latin → Hiragana-Latin,
      # Hani-Latn → Han-Latin, Kana-Latin → Katakana-Latin.
      def normalize_script_id(key)
        base, variant = key.split("/", 2)
        parts = base.split("-")
        return nil unless parts.length.between?(1, 2)
        return nil unless parts.all? { |p| p.match?(/\A[A-Za-z]+\z/) }

        aliases = Cldr.unicode_properties["value_aliases"]["Script"] || {}
        norm = parts.map { |p| aliases[p] || p }
        return nil if norm == parts

        norm.join("-") + (variant ? "/#{variant}" : "")
      end
    end
  end
end
