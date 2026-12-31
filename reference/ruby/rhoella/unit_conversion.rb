# frozen_string_literal: true

module Rhoella
  # CLDR unit conversion — rhoella/rhoella#445.
  #
  # Converts quantities between CLDR unit identifiers from the sealed
  # conversion tables (rhoella-cldr data/unit-conversion.json: the SI/
  # IEC prefixes, the unit quantities and base units, the 157 convertUnit
  # factors and offsets with their raw expressions, the unit-id
  # components and the deprecated unit aliases) and applies the locale's
  # unit preferences (data/unit-preferences.json) to pick the preferred
  # unit for a quantity and usage (TR35 Part 6, Unit Conversion and Unit
  # Preferences).
  #
  # The conversion to the base unit is `value × factor + offset`, back
  # `(base − offset) / factor` (a missing factor is 1, a missing offset
  # 0). Compound unit ids are decomposed per the TR35 unit grammar into
  # their single units (with prefixes, power tokens `square-` / `cubic-`
  # / `powN-`, unit constants like `100`, and the `per` denominator) and
  # reduced to a dimension vector of the base units; two units are
  # convertible when their dimension vectors are equal. The deprecated
  # unit ids are resolved through the unit alias table first. The one
  # special conversion, beaufort, uses the Beaufort wind scale
  # `v = 0.836 × B^(3/2)` m/s (evaluated in double precision and rounded
  # to 12 significant digits).
  #
  # Arithmetic is exact rational (the decimal factor/offset strings are
  # read as exact decimals). The result is a plain decimal string: the
  # exact decimal when it terminates, otherwise rounded half-up to 15
  # significant digits (12 for the floating-point beaufort conversion),
  # with no exponent and trailing zeros stripped.
  #
  # == Mixed units
  #
  # A mixed unit id (`foot-and-inch`, `minute-and-second`,
  # `pound-and-ounce`) is a chain of units of the same dimension,
  # largest first. convert_unit_to_parts decomposes the value: every
  # part but the last is the truncated (toward zero) integer count, the
  # last carries the remaining exact value; the sign is applied to each
  # part.
  #
  # == Preferences
  #
  # convert_unit_to_preferred derives the quantity from the input
  # unit, looks the locale's ranked preference list for the quantity and
  # usage (TR35 usage truncation through the baked unit_preference), and
  # returns the first ranked unit whose threshold `geq` (given in the
  # candidate's largest unit; implicit 0 for the last candidate and 1
  # otherwise; compared against the absolute value in base units) the
  # value reaches. A mixed candidate is decomposed into its chain. When
  # the locale has no record or the quantity has no preference list the
  # base unit of the input measure is returned.
  module UnitConversion
    class Error < Rhoella::Error; end
    class UnknownUnitError < Error; end
    class IncompatibleUnitsError < Error; end

    Parsed = Struct.new(:id, :dims, :factor, :offset, :special, :parts)
    WS = /[ \t\n\r\f\v]/

    class << self
      # Convert a value between two unit ids; returns the decimal String.
      def convert(value, from, to)
        f = parse(from)
        raise mixed_from_error(from) if f.parts

        t = parse(to)
        raise mixed_to_error(to) if t.parts

        r = convert_parsed(to_rational(value), f, t)
        format_number(r)
      end

      # Decompose a value into a chain of target units (a mixed unit id
      # or an Array of unit ids), returning [{ "unit" =>, "value" => }].
      def convert_to_parts(value, from, to)
        f = parse(from)
        raise mixed_from_error(from) if f.parts

        units = to_units(to)
        raise UnknownUnitError, "no target units for #{to.inspect}" if units.empty?

        r = to_rational(value)
        if units.length == 1
          t = parse(units[0])
          raise mixed_to_error(units[0]) if t.parts

          return [{ "unit" => units[0],
                    "value" => format_number(convert_parsed(r, f, t)) }]
        end

        parts = []
        rem = r
        rem_unit = f
        units.each_with_index do |uid, idx|
          t = parse(uid)
          raise mixed_to_error(uid) if t.parts

          v = convert_parsed(rem, rem_unit, t)
          if idx < units.length - 1
            raise IncompatibleUnitsError, "no mixed chain on a non-linear unit" unless v.is_a?(Rational)

            n = v.truncate
            parts << { "unit" => uid, "value" => format_decimal(Rational(n)) }
            rem = v - n
            rem_unit = t
          else
            parts << { "unit" => uid, "value" => format_number(v) }
          end
        end
        parts
      end

      # Apply the locale's unit preferences: returns
      # { "unit" => selected unit id, "parts" => [{ "unit" =>, "value" => }] }.
      def convert_to_preferred(value, from, locale: "en-US", usage: "default")
        f = parse(from)
        raise mixed_from_error(from) if f.parts

        r = to_rational(value)
        u = usage_string(usage)
        quantity = quantity_for_dims(f.dims)
        base_id, base_parsed = base_unit_for(quantity, f)
        category = quantity && Cldr::UNIT_PREFERENCE_CATEGORIES.include?(quantity)
        prefs = category ? Cldr.unit_preference(quantity, locale, usage: u) : nil
        return preferred_fallback(r, f, base_id, base_parsed) if prefs.nil? || prefs.empty?

        base_value = convert_parsed(r, f, base_parsed)
        v = base_value.is_a?(Rational) ? base_value.abs : Rational(base_value.to_s).abs
        chosen = choose_candidate(prefs, v, base_parsed, base_id)
        return preferred_fallback(r, f, base_id, base_parsed) if chosen.nil?

        if chosen.include?("-and-")
          { "unit" => chosen,
            "parts" => convert_to_parts(r, from, chosen.split("-and-")) }
        else
          t = parse(chosen)
          raise IncompatibleUnitsError,
                "preferred unit #{chosen.inspect} is not convertible from #{from.inspect}" unless t.dims == f.dims

          { "unit" => chosen,
            "parts" => [{ "unit" => chosen,
                          "value" => format_number(convert_parsed(r, f, t)) }] }
        end
      end

      # The quantity (CLDR unit category) of a unit id — e.g. "kilometer"
      # → "length", "mile-per-hour" → "speed" — or nil for an unknown id
      # or a unit with no quantity.
      def quantity(unit)
        p = parse(unit)
        quantity_for_dims(p.dims)
      rescue UnknownUnitError
        nil
      end

      # --- unit id parsing --------------------------------------------

      # Parse a unit id into its dimension vector, factor, offset and
      # special conversion. Mixed unit ids parse to `parts` (the list of
      # parsed chain units) with the shared dims.
      def parse(unit)
        id = unit.to_s.strip
        raise UnknownUnitError, "unknown unit #{unit.inspect}" if id.empty?

        id = resolve_alias(id)
        raise UnknownUnitError, "unknown unit #{unit.inspect}" if id.empty?

        if id.include?("-and-")
          chain = id.split("-and-").map { |part| parse_core(part) }
          raise UnknownUnitError, "unknown unit #{unit.inspect}" if chain.any?(&:nil?)

          dims = chain[0].dims
          unless chain.all? { |p| p.dims == dims && p.special.nil? }
            raise IncompatibleUnitsError,
                  "the mixed unit #{unit.inspect} combines units that are not convertible"
          end
          return Parsed.new(id, dims, nil, nil, nil, chain)
        end

        parsed = parse_core(id)
        raise UnknownUnitError, "unknown unit #{unit.inspect}" if parsed.nil?

        parsed
      end

      # --- number parsing / formatting --------------------------------

      # The exact rational factor of a convertUnit row: the raw CLDR
      # expression evaluated as a rational (TR35: `*` binds tighter
      # than `/`, so a * b / c * d is (a * b) / (c * d)), else the baked
      # decimal.
      def unit_factor(entry)
        expr = entry["factor_expression"]
        v = expr && expr_value(expr)
        v || Rational(entry["factor"] || "1")
      end

      def unit_offset(entry)
        return Rational(0) unless entry["offset"]

        expr = entry["offset_expression"]
        v = expr && expr_value(expr)
        v || Rational(entry["offset"])
      end

      # Evaluate a CLDR unit-expression as an exact Rational over the
      # constants table (numbers may carry an E exponent). nil when the
      # grammar is not understood.
      def expr_value(expr)
        cache = Context.current.memo([:cldr, :unit_conversion, :exprs]) { {} }
        cache.fetch(expr) { cache[expr] = eval_expr(expr, cache) }
      end

      def eval_expr(expr, cache)
        tokens = expr.to_s.scan(%r{[*/]|[0-9]+(?:\.[0-9]+)?(?:[Ee][+-]?[0-9]+)?|[A-Za-z_][A-Za-z0-9_]*|[^\s*/]+})
        return nil if tokens.empty?

        num = Rational(1)
        den = Rational(1)
        in_den = false
        expect_factor = true
        tokens.each do |t|
          if t == "*"
            return nil unless expect_factor == false

            expect_factor = true
          elsif t == "/"
            return nil unless expect_factor == false

            in_den = true
            expect_factor = true
          else
            return nil unless expect_factor

            v = if t.match?(/\A[0-9]+(?:\.[0-9]+)?(?:[Ee][+-]?[0-9]+)?\z/)
                  Rational(t)
                else
                  const_value(t, cache)
                end
            return nil if v.nil?

            if in_den
              den *= v
            else
              num *= v
            end
            expect_factor = false
          end
        end
        return nil if expect_factor

        num / den
      rescue ArgumentError, TypeError
        nil
      end

      def const_value(name, cache)
        consts = artifact["constants"] || {}
        c = consts[name]
        return nil unless c

        if c["expression"] && !c["expression"].include?(name)
          v = cache.fetch(c["expression"]) { cache[c["expression"]] = eval_expr(c["expression"], cache) }
          return v if v
        end
        c["value"] ? Rational(c["value"]) : nil
      end

      # A numeric value as an exact Rational: an Integer, Rational,
      # Float (via its shortest round-trip decimal), BigDecimal (to_r)
      # or a decimal String.
      def to_rational(value)
        case value
        when Integer then Rational(value)
        when Rational then value
        when Float then Rational(value.to_s)
        when String
          begin
            Rational(value.strip)
          rescue ArgumentError, TypeError
            raise ArgumentError, "not a decimal number: #{value.inspect}"
          end
        else
          return Rational(value.to_r) if value.respond_to?(:to_r)

          raise ArgumentError, "not a number: #{value.inspect}"
        end
      end

      # Format a Rational as a plain decimal string: exact when it
      # terminates, else rounded half-up to `sig` significant digits.
      def format_decimal(r, sig: 15)
        return "0" if r.zero?

        sign = r.negative? ? "-" : ""
        a = r.abs
        e = a.numerator.to_s.length - a.denominator.to_s.length
        e -= 1 while a < (Rational(10)**e)
        e += 1 while a >= (Rational(10**(e + 1)))
        scale = sig - 1 - e
        scaled = a * (Rational(10)**scale)
        q, rem = scaled.numerator.divmod(scaled.denominator)
        n = rem * 2 >= scaled.denominator ? q + 1 : q
        sign + render_plain(n, scale)
      end

      def format_number(x)
        if x.is_a?(Rational)
          format_decimal(x)
        else
          format_decimal(Rational(x.to_s), sig: 12)
        end
      end

      private

      def render_plain(n, scale)
        digits = n.to_s
        if scale <= 0
          return digits + ("0" * -scale)
        end
        if digits.length <= scale
          out = "0." + ("0" * (scale - digits.length)) + digits
        else
          out = digits[0...-scale] + "." + digits[-scale..]
        end
        out = out.sub(/0+\z/, "")
        out = out.chomp(".")
        out
      end

      # The alias table closure: deprecated ids map to their replacement.
      def resolve_alias(id)
        aliases = artifact["unit_aliases"] || {}
        10.times do
          entry = aliases[id]
          break unless entry
          break if entry["replacement"] == id

          id = entry["replacement"]
        end
        id
      end

      def usage_string(usage)
        u = usage.to_s
        aliases = artifact["usage_aliases"] || {}
        10.times do
          entry = aliases[u]
          break unless entry
          break if entry["replacement"] == u

          u = entry["replacement"]
        end
        u
      end

      # Parse a core (non-mixed) unit id into dims / factor / offset /
      # special. Returns nil for an unknown id.
      def parse_core(id)
        units = artifact["units"]
        if units.key?(id)
          entry = units[id]
          base_id = entry["base_unit"]
          dims = dims_of(base_id)
          return nil if dims.nil?

          if entry["special"]
            return Parsed.new(id, dims, nil, nil, entry["special"].to_sym, nil)
          end

          factor = unit_factor(entry)
          offset = unit_offset(entry)
          return Parsed.new(id, dims, factor, offset, nil, nil)
        end

        chunks = id.split("-per-")
        if id.start_with?("per-")
          num_tokens = []
          den_tokens = id[4..].split("-")
        elsif chunks.length > 1
          num_tokens = chunks[0].split("-")
          den_tokens = chunks[1..].flat_map { |c| c.split("-") }
        else
          num_tokens = id.split("-")
          den_tokens = []
        end
        dims = Hash.new(0)
        factor = Rational(1)
        special = nil

        [num_tokens, den_tokens].each_with_index do |tokens, side|
          sign = side.zero? ? 1 : -1
          i = 0
          while i < tokens.length
            t = tokens[i]
            next if t.empty?

            power = 1
            if t == "square"
              power = 2
              i += 1
              t = tokens[i]
            elsif t == "cubic"
              power = 3
              i += 1
              t = tokens[i]
            elsif (m = /\Apow(\d+)\z/.match(t))
              power = m[1].to_i
              i += 1
              t = tokens[i]
            end
            return nil if t.nil?

            if constant_token?(t) && !units.key?(t)
              cf = constant_value(t)
              factor *= (cf**(sign * power))
              i += 1
              next
            end

            found = match_unit(tokens, i)
            return nil if found.nil?

            key, next_i, prefix_factor = found
            entry = units[key]
            base_id = entry["base_unit"]
            entry_dims = dims_of(base_id)
            return nil if entry_dims.nil?

            exponent = sign * power
            entry_dims.each { |atom, e| dims[atom] += exponent * e }
            uf = unit_factor(entry)
            factor *= ((prefix_factor * uf)**exponent)
            if entry["special"]
              special = entry["special"].to_sym if exponent == 1 && prefix_factor == 1 &&
                                                    num_tokens.length == 1 && den_tokens.empty?
            end
            i = next_i
          end
        end

        dims.delete_if { |_, e| e.zero? }
        Parsed.new(id, dims.freeze, factor, Rational(0), special, nil)
      end

      def constant_token?(t)
        t.match?(/\A[1-9][0-9]*(?:e[1-9][0-9]*)?\z/)
      end

      def constant_value(t)
        mantissa, exp = t.split("e", 2)
        Rational(mantissa.to_i) * (Rational(10)**exp.to_i)
      end

      # Match one single unit at tokens[i]: the longest hyphen-joined
      # units key (fluid-ounce, pound-force, ...), a plain key, or a
      # prefixed key (kilometer = kilo + meter).
      def match_unit(tokens, i)
        units = artifact["units"]
        (tokens.length - i).downto(1) do |len|
          joined = tokens[i, len].join("-")
          return [joined, i + len, Rational(1)] if units.key?(joined)
        end

        t = tokens[i]
        return [t, i + 1, Rational(1)] if units.key?(t)

        prefixes.each do |pname, prec|
          next unless t.start_with?(pname) && t.length > pname.length

          rest = t[pname.length..]
          next unless units.key?(rest)

          pf = if prec.key?("power10")
                 Rational(10)**prec["power10"]
               else
                 Rational(2)**prec["power2"]
               end
          return [rest, i + 1, pf]
        end
        nil
      end

      def prefixes
        Context.current.memo([:cldr, :unit_conversion, :prefixes]) do
          artifact["prefixes"].sort_by { |name, _| -name.length }.to_h
        end
      end

      # The dimension vector of a base-unit id (an atom sequence with
      # power tokens and `per`): { atom => integer exponent }.
      def dims_of(base_id)
        Context.current.memo([:cldr, :unit_conversion, :dims, base_id]) do
          units = artifact["units"]
          dims = Hash.new(0)
          sign = 1
          tokens = base_id.split("-")
          i = 0
          ok = true
          while i < tokens.length
            t = tokens[i]
            if t == "per"
              sign = -1
              i += 1
              next
            end
            power = 1
            if t == "square"
              power = 2
              i += 1
              t = tokens[i]
            elsif t == "cubic"
              power = 3
              i += 1
              t = tokens[i]
            elsif (m = /\Apow(\d+)\z/.match(t))
              power = m[1].to_i
              i += 1
              t = tokens[i]
            end
            if t.nil? || !units.key?(t) || units[t]["base_unit"] != t
              ok = false
              break
            end
            dims[t] += sign * power
            i += 1
          end
          dims.delete_if { |_, e| e.zero? }
          ok ? dims.freeze : nil
        end
      end

      def dims_key(dims)
        dims.sort_by { |atom, _| atom }
      end

      def artifact
        Cldr.unit_conversion
      end

      # quantity name for a dimension vector, or nil.
      def quantity_for_dims(dims)
        key = dims_key(dims)
        table = Context.current.memo([:cldr, :unit_conversion, :quantities]) do
          h = {}
          artifact["quantities"].each do |qname, q|
            d = dims_of(q["base_unit"])
            h[dims_key(d)] ||= qname if d
          end
          h
        end
        table[key]
      end

      def base_unit_for(quantity, from_parsed)
        if quantity
          q = artifact["quantities"][quantity]
          base_id = q["base_unit"]
          return [base_id, parse(base_id)]
        end
        base_id = canonical_base_unit(from_parsed.dims)
        [base_id, parse(base_id)]
      end

      def canonical_base_unit(dims)
        key = dims_key(dims)
        table = Context.current.memo([:cldr, :unit_conversion, :base_units]) do
          h = {}
          artifact["base_units"].each do |bid, _q|
            d = dims_of(bid)
            h[dims_key(d)] ||= bid if d
          end
          h
        end
        return table[key] if table[key]

        num = []
        den = []
        dims.sort_by { |atom, _| atom }.each do |atom, exp|
          list = exp.positive? ? num : den
          n = exp.abs
          prefix = case n
                   when 1 then ""
                   when 2 then "square-"
                   when 3 then "cubic-"
                   else "pow#{n}-"
                   end
          list << "#{prefix}#{atom}"
        end
        out = num.join("-")
        out += "-" unless out.empty?
        out + "per-" + den.join("-")
      end

      def preferred_fallback(r, f, base_id, base_parsed)
        { "unit" => base_id,
          "parts" => [{ "unit" => base_id,
                        "value" => format_number(convert_parsed(r, f, base_parsed)) }] }
      end

      # The first ranked candidate whose threshold the base-unit value
      # reaches (absolute value), or nil when none does.
      def choose_candidate(prefs, v, base_parsed, base_id)
        prefs.each_with_index do |cand, idx|
          uid = cand["unit"].to_s
          geq = if cand.key?("geq")
                  Rational(cand["geq"].to_s)
                elsif idx == prefs.length - 1
                  Rational(0)
                else
                  Rational(1)
                end
          largest = uid.include?("-and-") ? uid.split("-and-").first : uid
          begin
            t = parse(largest)
            next unless t.dims == base_parsed.dims

            threshold = convert_parsed(geq, t, base_parsed)
            return uid if v >= threshold
          rescue Error
            next
          end
        end
        nil
      end

      def convert_parsed(value, from, to)
        raise IncompatibleUnitsError,
              "#{from.id.inspect} and #{to.id.inspect} are not convertible" unless from.dims == to.dims

        if from.special == :beaufort || to.special == :beaufort
          return convert_beaufort(value, from, to)
        end

        base = value * from.factor + from.offset
        (base - to.offset) / to.factor
      end

      # The Beaufort wind scale: v(m/s) = 0.836 × B^(3/2).
      def convert_beaufort(value, from, to)
        return value if from.special == :beaufort && to.special == :beaufort

        if from.special == :beaufort
          b = value.to_f
          raise Error, "the Beaufort force cannot be negative" if b.negative?

          base = 0.836 * b * Math.sqrt(b)
          return (base - to.offset.to_f) / to.factor.to_f
        end
        base = (value * from.factor + from.offset).to_f
        raise Error, "a negative speed cannot be converted to Beaufort" if base.negative?

        c = Math.cbrt(base / 0.836)
        c * c
      end

      def to_units(to)
        if to.is_a?(Array)
          to.map(&:to_s).reject(&:empty?)
        else
          s = to.to_s.strip
          s.include?("-and-") ? s.split("-and-") : [s].reject(&:empty?)
        end
      end

      def mixed_from_error(from)
        ArgumentError.new(
          "the mixed unit #{from.inspect} cannot be the source of a single value; convert each part"
        )
      end

      def mixed_to_error(to)
        ArgumentError.new(
          "the mixed unit #{to.inspect} is a chain; use convert_unit_to_parts"
        )
      end
    end
  end
end
