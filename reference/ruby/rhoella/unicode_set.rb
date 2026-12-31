# frozen_string_literal: true

module Rhoella
  # The shared Unicode set and property machinery of the CLDR-driven
  # engines (rhoella/rhoella#442, #445): a set of Unicode scalar values
  # as sorted disjoint inclusive [lo, hi] ranges with the UnicodeSet
  # algebra, and the \p{...} / \P{...} property-escape resolver over
  # the sealed unicode-properties.json artifact (UCD 18.0.0).
  # A set of Unicode scalar values as sorted, disjoint, inclusive
  # [lo, hi] ranges — the UnicodeSet subset the baked rules use.
  class UnicodeSet
    MAX_CP = 0x10FFFF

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
      UnicodeSet.new(@ranges + other.ranges)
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
      UnicodeSet.new(out)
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
      UnicodeSet.new(out)
    end

    def complement
      out = []
      cur = 0
      @ranges.each do |lo, hi|
        out << [cur, lo - 1] if cur < lo
        cur = hi + 1
      end
      out << [cur, MAX_CP] if cur <= MAX_CP
      UnicodeSet.new(out)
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

  # Resolves \p{...} / \P{...} property escapes against the sealed
  # unicode-properties.json artifact (UCD 18.0.0): properties keyed by
  # canonical name, values by canonical value name, with the UCD
  # alias tables; a lone name is a binary property (\p{Extended_Pictographic}
  # → True) or a Script value (\p{Hiragana} → Script=Hiragana).
  class UnicodeProperties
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
      if @props.key?(prop)
        if value.nil?
          return from_table(prop, "True") if @props[prop].key?("True")

          raise CldrError, "property #{name.inspect} needs a value"
        end

        aliases = @value_aliases[prop]
        canon = (aliases && aliases[value]) || value
        unless @props[prop].key?(canon)
          raise CldrError, "unknown value #{value.inspect} for property #{prop}"
        end

        return from_table(prop, canon)
      end

      # A bare name that is not a property: a General_Category value
      # ([:L:], [:Nd:], [:Uppercase_Letter:]) or a Script value
      # ([:Latin:], [:Hiragana:]) — the UnicodeSet shorthand.
      if value.nil?
        %w[General_Category Script].each do |table|
          canon = (@value_aliases[table] || {})[name] || name
          return from_table(table, canon) if @props[table].key?(canon)
        end
      end

      raise CldrError, "unknown Unicode property #{name.inspect}"
    end

    def from_table(prop, value)
      UnicodeSet.new(@props[prop][value])
    end
  end
end
