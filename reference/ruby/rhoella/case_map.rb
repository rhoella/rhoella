# frozen_string_literal: true

module Rhoella
  # Unicode 18.0.0 locale-aware case mapping (rhoella/rhoella#495,
  # rhoella/rhoella#496): the full case mappings of the Unicode Character
  # Database — the simple one-to-one mappings of UnicodeData.txt, the
  # unconditional and conditional entries of SpecialCasing.txt, and the
  # full case folding of CaseFolding.txt — read from the sealed
  # casing.json artifact (rhoella-cldr 0.2.58). The conditional rules
  # (Final_Sigma, After_Soft_Dotted, More_Above, Before_Dot, After_I,
  # Not_Before_Dot) read the Unicode properties from the sealed
  # unicode-properties.json artifact: Cased, Case_Ignorable, Soft_Dotted
  # and the canonical combining classes. No host upcase/lowercase or
  # normalizer is consulted: the tables are the data, on every Ractor.
  #
  # Public surface (rhoella.rb): Rhoella.case_map(text, type, locale: nil)
  # with type upper, lower, title or fold. The language subtag of locale
  # selects the SpecialCasing language entries (tr, az, lt); everything
  # else uses the root mappings. The tables are the shared Data layer
  # (Cldr.casing / Cldr.unicode_properties); the parsed lookup tables
  # are per-Context compiled state.
  module CaseMap
    TYPES = %w[upper lower title fold].freeze
    TURKIC = %w[tr az].freeze

    # The parsed casing tables: integer-keyed maps built once per
    # Context from the sealed artifacts. Upper/lower/title map a code
    # point to one code point; special entries select by language and
    # condition, and an empty mapping list is a deletion.
    class Tables
      attr_reader :special, :simple_upper, :simple_lower, :simple_title, :fold, :fold_turkic

      def initialize(casing, props)
        @simple_upper = parse_simple(casing.dig("simple", "upper"))
        @simple_lower = parse_simple(casing.dig("simple", "lower"))
        @simple_title = parse_simple(casing.dig("simple", "title"))
        @fold = parse_fold(casing.dig("folding", "default"))
        @fold_turkic = parse_fold(casing.dig("folding", "turkic"))
        @special = Hash.new { |hash, key| hash[key] = [] }
        (casing["special"] || []).each do |entry|
          @special[hex(entry["code"])] << {
            language: entry["language"],
            condition: entry["condition"],
            lower: (entry["lower"] || []).map { |token| hex(token) },
            title: (entry["title"] || []).map { |token| hex(token) },
            upper: (entry["upper"] || []).map { |token| hex(token) },
          }
        end
        @special.each_value do |list|
          list.sort_by! { |e| [e[:language] ? 0 : 1, e[:condition] ? 0 : 1, e[:language].to_s, e[:condition].to_s] }
        end
        properties = props["properties"] || {}
        @cased = properties.dig("Cased", "True") || []
        @case_ignorable = properties.dig("Case_Ignorable", "True") || []
        @soft_dotted = properties.dig("Soft_Dotted", "True") || []
        @ccc = build_ccc(properties["Canonical_Combining_Class"] || {})
      end

      def cased?(cp)
        in_ranges?(@cased, cp)
      end

      def case_ignorable?(cp)
        in_ranges?(@case_ignorable, cp)
      end

      def soft_dotted?(cp)
        in_ranges?(@soft_dotted, cp)
      end

      # The canonical combining class of a code point (0 when unlisted).
      def ccc(cp)
        ranges = @ccc
        lo = 0
        hi = ranges.length - 1
        while lo <= hi
          mid = (lo + hi) / 2
          range = ranges[mid]
          if cp < range[0]
            hi = mid - 1
          elsif cp > range[1]
            lo = mid + 1
          else
            return range[2]
          end
        end
        0
      end

      private

      def hex(token)
        token.delete_prefix("U+").to_i(16)
      end

      def parse_simple(map)
        out = {}
        (map || {}).each { |from, to| out[hex(from)] = hex(to) }
        out
      end

      def parse_fold(map)
        out = {}
        (map || {}).each { |from, to| out[hex(from)] = to.map { |token| hex(token) } }
        out
      end

      # The nonzero combining-class ranges, as a lo-sorted [lo, hi, ccc]
      # list (the classes partition the code points).
      def build_ccc(by_class)
        ranges = []
        by_class.each do |klass, list|
          value = klass.to_i
          next if value.zero?

          list.each { |lo, hi| ranges << [lo, hi, value] }
        end
        ranges.sort_by! { |range| range[0] }
        ranges
      end

      def in_ranges?(ranges, cp)
        lo = 0
        hi = ranges.length - 1
        while lo <= hi
          mid = (lo + hi) / 2
          range = ranges[mid]
          if cp < range[0]
            hi = mid - 1
          elsif cp > range[1]
            lo = mid + 1
          else
            return true
          end
        end
        false
      end
    end

    module_function

    # Rhoella.case_map(text, type, locale: nil) — type upper, lower,
    # title or fold (strings or symbols); locale's language subtag
    # selects the Turkic (tr, az) and Lithuanian (lt) SpecialCasing
    # entries. A type outside the four raises ArgumentError.
    def apply(text, type, locale: nil)
      kind = normalize_type(type)
      source = text.to_s
      cps = source.codepoints
      return "" if cps.empty?

      tables = case_tables
      lang = language_of(locale)
      out = case kind
            when "fold" then fold_cps(tables, cps, lang)
            when "title" then title_cps(tables, cps, source, lang)
            else map_cps(tables, cps, kind, lang)
            end
      out.pack("U*")
    end

    def normalize_type(type)
      name = type.to_s
      return name if TYPES.include?(name)

      raise ArgumentError,
            "unknown case_map type #{type.inspect} (types: #{TYPES.join(', ')})"
    end

    def language_of(locale)
      return nil if locale.nil?

      lang = locale.to_s.tr("_", "-").split("-").first
      lang.nil? || lang.empty? ? nil : lang.downcase
    end

    # The parsed casing tables in this Context (compiled state): built
    # from the sealed casing.json and unicode-properties.json artifacts.
    def case_tables
      Context.current.memo([:cldr, :case_map, :tables]) do
        Tables.new(Cldr.casing, Cldr.unicode_properties)
      end
    end

    def map_cps(tables, cps, kind, lang)
      out = []
      cps.each_with_index do |cp, index|
        out.concat(map_cp(tables, cp, kind, index, cps, lang))
      end
      out
    end

    # The mapping of one code point in context: the applicable
    # SpecialCasing entry (language- and condition-specific entries
    # first), else the simple mapping (title falling back to upper),
    # else the code point itself.
    def map_cp(tables, cp, kind, index, cps, lang)
      entry = select_special(tables, cp, kind, index, cps, lang)
      return entry if entry

      mapped = case kind
               when "upper" then tables.simple_upper[cp]
               when "lower" then tables.simple_lower[cp]
               when "title" then tables.simple_title[cp] || tables.simple_upper[cp]
               end
      mapped ? [mapped] : [cp]
    end

    # The applicable SpecialCasing mapping list for cp at index, or nil:
    # the entries whose language is absent or the active language and
    # whose condition is absent or holds, most specific first
    # (language-tagged before untagged, conditional before plain; then
    # language and condition tokens).
    def select_special(tables, cp, kind, index, cps, lang)
      list = tables.special[cp]
      return nil if list.empty?

      list.each do |entry|
        next if entry[:language] && entry[:language] != lang
        next if entry[:condition] && !condition_holds?(tables, entry[:condition], index, cps)

        return entry[kind.to_sym]
      end
      nil
    end

    # The SpecialCasing conditions (Unicode Standard §3.13, Default Case
    # Algorithms). The scans skip the "removable" characters (combining
    # class neither 0 nor 230 for the Lithuanian/Turkic rules; case
    # ignorable characters for Final_Sigma).
    def condition_holds?(tables, condition, index, cps)
      case condition
      when "Final_Sigma" then final_sigma?(tables, index, cps)
      when "After_Soft_Dotted" then after_soft_dotted?(tables, index, cps)
      when "More_Above" then more_above?(tables, index, cps)
      when "Before_Dot" then before_dot?(tables, index, cps)
      when "After_I" then after_i?(tables, index, cps)
      when "Not_Before_Dot" then !before_dot?(tables, index, cps)
      else false
      end
    end

    # Final_Sigma: preceded by a cased letter and zero or more
    # case-ignorable characters, and not followed by zero or more
    # case-ignorable characters and a cased letter.
    def final_sigma?(tables, index, cps)
      j = index - 1
      j -= 1 while j >= 0 && tables.case_ignorable?(cps[j])
      return false unless j >= 0 && tables.cased?(cps[j])

      k = index + 1
      k += 1 while k < cps.length && tables.case_ignorable?(cps[k])
      !(k < cps.length && tables.cased?(cps[k]))
    end

    # The index of the previous character with combining class 0 or 230
    # (the characters between may be removed), or -1.
    def previous_anchor(tables, index, cps)
      j = index - 1
      while j >= 0
        klass = tables.ccc(cps[j])
        break if klass.zero? || klass == 230

        j -= 1
      end
      j
    end

    # The index of the next character with combining class 0 or 230, or
    # cps.length.
    def next_anchor(tables, index, cps)
      k = index + 1
      while k < cps.length
        klass = tables.ccc(cps[k])
        break if klass.zero? || klass == 230

        k += 1
      end
      k
    end

    def after_soft_dotted?(tables, index, cps)
      j = previous_anchor(tables, index, cps)
      j >= 0 && tables.soft_dotted?(cps[j])
    end

    def after_i?(tables, index, cps)
      j = previous_anchor(tables, index, cps)
      j >= 0 && cps[j] == 0x0049
    end

    def more_above?(tables, index, cps)
      k = next_anchor(tables, index, cps)
      k < cps.length && tables.ccc(cps[k]) == 230
    end

    def before_dot?(tables, index, cps)
      k = next_anchor(tables, index, cps)
      k < cps.length && cps[k] == 0x0307
    end

    # Titlecasing: per word (the engine's UAX #29 word boundaries), the
    # first cased code point takes its title mapping (special, else
    # simple title, else simple upper) and every other code point in the
    # word its lower mapping; context conditions read the original text.
    def title_cps(tables, cps, source, lang)
      out = []
      Segmentation.boundaries(:word, source).each_cons(2) do |start, stop|
        first = nil
        (start...stop).each do |index|
          next unless first.nil? && tables.cased?(cps[index])

          first = index
        end
        (start...stop).each do |index|
          kind = index == first ? "title" : "lower"
          out.concat(map_cp(tables, cps[index], kind, index, cps, lang))
        end
      end
      out
    end

    # Full case folding (CaseFolding.txt C + F); the Turkic (T) entries
    # override for tr/az.
    def fold_cps(tables, cps, lang)
      turkic = TURKIC.include?(lang)
      out = []
      cps.each do |cp|
        mapped = (turkic && tables.fold_turkic[cp]) || tables.fold[cp]
        mapped ? out.concat(mapped) : out << cp
      end
      out
    end
  end
end
