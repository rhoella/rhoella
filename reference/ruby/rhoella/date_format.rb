# frozen_string_literal: true

module Rhoella
  # The date/time pattern engine over the sealed CLDR calendar symbols
  # and date-formats data: the CLDR pattern renderer (field letters →
  # localized names, day periods, UTC zone names) and its two
  # consumers — the MF2 :date/:time/:datetime options (spec
  # functions/datetime.md) and the Fluent DATETIME builtin's
  # Intl.DateTimeFormat-shaped options (rhoella/rhoella#441,
  # `format_intl`).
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

    # The UTC zone whose names the Fluent DATETIME renders (the sealed
    # package carries zone names and the zone → metazone map, not
    # transition rules, so UTC is the one representable zone).
    UTC_ZONE = "Etc/UTC"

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

    # Render a CLDR date/time pattern. `locale:` and `options:` extend
    # the renderer for the Fluent DATETIME contract: the hour cycle
    # (:h11 :h12 :h23 :h24) picks the 12/24-hour mapping, fractional
    # seconds (:fractional_second_digits), flexible day periods (B) and
    # the UTC zone names (z v O) resolve against the package. Without
    # them the MF2 behavior is unchanged.
    def render(pattern, c, symbols, locale: nil, options: {})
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
          out << field(ch, j - i, c, symbols, locale: locale, options: options)
          i = j
        else
          out << ch
          i += 1
        end
      end
      out
    end

    def field(letter, count, c, symbols, locale: nil, options: {})
      case letter
      when "y"
        year = c[:y].to_i
        count == 2 ? pad("%02d", year % 100) : year.to_s
      when "M", "L"
        month_name(symbols, c[:mo].to_i, count) || (count <= 2 ? pad("%0#{count}d", c[:mo]) : c[:mo].to_s)
      when "d"
        count >= 2 ? pad("%02d", c[:d]) : c[:d].to_s
      when "E", "e", "c"
        weekday_name(symbols, c, count >= 4 ? "wide" : "abbreviated")
      when "H"
        hour_digits(c[:h], count, options[:hour_cycle] || :h23)
      when "h"
        hour_digits(c[:h], count, options[:hour_cycle] || :h12)
      when "K"
        pad("%0#{count}d", c[:h] % 12)
      when "k"
        pad("%0#{count}d", c[:h].zero? ? 24 : c[:h])
      when "m"
        pad("%0#{count}d", c[:mi])
      when "s"
        second_text(c, count, locale, options)
      when "S"
        fractional_second(c, count)
      when "a"
        day_period(symbols, c[:h], options[:hour_cycle])
      when "B", "b"
        flexible_day_period(symbols, c, locale)
      when "G"
        era = symbols["eras"] || {}
        table =
          case count
          when 5 then era["narrow"] || era["abbreviated"]
          when 4 then era["wide"]
          else era["abbreviated"]
          end
        (table || {})[c[:y].to_i.negative? ? "0" : "1"].to_s
      when "Q", "q"
        quarter = ((c[:mo] - 1) / 3) + 1
        count <= 2 ? quarter.to_s : ((symbols["quarters"] || {})["abbreviated"] || {})[quarter.to_s].to_s
      when "z"
        time_zone_name(locale, count >= 4 ? "long" : "short")
      when "v"
        time_zone_generic(locale, count >= 4 ? "long" : "short")
      when "O"
        time_zone_offset(locale, count >= 4 ? "long" : "short")
      else
        ""
      end
    end

    # The 12/24-hour mapping per hour cycle (Fluent DATETIME): h11 is
    # 0-11, h12 is 1-12, h23 is 0-23, h24 is 1-24.
    def hour_digits(hour, count, cycle)
      value =
        case cycle
        when :h11 then hour % 12
        when :h24 then hour.zero? ? 24 : hour
        when :h23 then hour
        else
          h = hour % 12
          h.zero? ? 12 : h
        end
      pad("%0#{count}d", value)
    end

    def second_text(c, count, locale, options)
      text = pad("%0#{count}d", c[:s])
      digits = options[:fractional_second_digits]
      return text unless digits

      symbols = Rhoella::Cldr.number_symbols(locale || "en-US")
      decimal = (symbols && symbols.dig("symbols", "decimal")) || "."
      "#{text}#{decimal}#{fractional_second(c, digits)}"
    end

    # Fractional seconds from the millisecond field (:ms, 0-999).
    def fractional_second(c, count)
      text = ::Kernel.format("%03d", c[:ms].to_i % 1000)
      if count <= 3
        text[0, count].to_s
      else
        text + ("0" * (count - 3))
      end
    end

    # The day-period marker: "am"/"pm" for the hour cycle (h11: 0-10 am,
    # 11-23 pm; otherwise 0-11 am, 12-23 pm).
    def day_period(symbols, hour, cycle = nil)
      periods = ((symbols["dayPeriods"] || {})["format"] || {})
      table = periods["wide"] || periods["abbreviated"] || {}
      key =
        if cycle == :h11
          hour < 11 ? "am" : "pm"
        else
          hour < 12 ? "am" : "pm"
        end
      table[key].to_s
    end

    # The flexible day period (pattern letter B): the locale's rule
    # table (day-period-rules.json) names the period ("afternoon1" …),
    # and the calendar symbols' wide table supplies its text. The
    # sealed package bakes only the wide table, so every requested
    # width renders it.
    def flexible_day_period(symbols, c, locale)
      time = ::Kernel.format("%02d:%02d", c[:h].to_i, c[:mi].to_i)
      name = begin
        Rhoella::Cldr.day_period(time, locale || "en-US")
      rescue Rhoella::CldrError
        c[:h].to_i < 12 ? "am" : "pm"
      end
      periods = ((symbols["dayPeriods"] || {})["format"] || {})
      table = periods["wide"] || periods["abbreviated"] || {}
      table[name] || table[c[:h].to_i < 12 ? "am" : "pm"] || ""
    end

    # ---- the UTC zone names (Fluent DATETIME timeZoneName and the
    # z / v / O pattern letters) -----------------------------------------

    def time_zone_name(locale, width)
      loc = locale || "en-US"
      Rhoella::Cldr.time_zone_name(UTC_ZONE, loc, width: width, kind: "standard") ||
        Rhoella::Cldr.time_zone_name(UTC_ZONE, "en-US", width: width, kind: "standard") ||
        (width == "long" ? "Coordinated Universal Time" : "UTC")
    end

    # Generic names (pattern letter v / the *Generic timeZoneName
    # values): the package has no generic name for Etc/UTC, so the
    # CLDR offset form is the fallback (short "GMT+0", long
    # "GMT+00:00").
    def time_zone_generic(locale, width)
      loc = locale || "en-US"
      Rhoella::Cldr.time_zone_name(UTC_ZONE, loc, width: width, kind: "generic") ||
        Rhoella::Cldr.time_zone_name(UTC_ZONE, "en-US", width: width, kind: "generic") ||
        time_zone_offset(locale, width)
    end

    # The zero-offset GMT form built from the locale's time-zone
    # templates: gmt_format ("GMT{0}") over hour_format ("+HH:mm;-HH:mm")
    # — long zeroes every field ("GMT+00:00"), short collapses the hour
    # run to one zero and drops the minutes ("GMT+0").
    def time_zone_offset(locale, width)
      loc = locale || "en-US"
      formats = Rhoella::Cldr.time_zone_formats(loc) ||
                Rhoella::Cldr.time_zone_formats("en-US") ||
                {}
      gmt = formats["gmt_format"] || "GMT{0}"
      hour_format = formats["hour_format"] || "+HH:mm;-HH:mm"
      pos = hour_format.split(";", 2).first.to_s
      if width == "long"
        offset = pos.gsub(/H+/) { |run| "0" * run.length }
                    .gsub(/m+/) { |run| "0" * run.length }
      else
        short = pos.sub(/[^HhKk]*[mM]+\z/, "")
        offset = short.gsub(/H+/, "0")
      end
      gmt.gsub("{0}", offset)
    end

    def zone_text(locale, style)
      case style
      when "short" then time_zone_name(locale, "short")
      when "long" then time_zone_name(locale, "long")
      when "shortOffset" then time_zone_offset(locale, "short")
      when "longOffset" then time_zone_offset(locale, "long")
      when "shortGeneric" then time_zone_generic(locale, "short")
      when "longGeneric" then time_zone_generic(locale, "long")
      else ""
      end
    end

    # ---- the Fluent DATETIME contract (rhoella/rhoella#441) ------------

    # Render a UTC instant for the Fluent DATETIME builtin. `options`
    # is the validated hash from Rhoella::Functions.datetime_options:
    # date_style / time_style, the component options (weekday era year
    # month day hour minute second fractional_second_digits day_period
    # hour_cycle time_zone_name), locale passed separately.
    #
    #   * dateStyle / timeStyle render the locale's CLDR date/time
    #     pattern for the style (date-formats artifacts); both
    #     together compose through the locale's datetime glue pattern
    #     for the date style ("{1}, {0}"; {1} date, {0} time).
    #   * Component options build a CLDR skeleton in canonical order
    #     (G y M E d B h/H m s), look it up in the locale's
    #     availableFormats (exact, then width-normalised, then en-US),
    #     adjust the matched pattern's field widths to the requested
    #     ones, and render it. A skeleton the package cannot express
    #     raises Rhoella::FunctionError (the DATETIME() fallback).
    #   * With no date/time option at all the shape is Intl's default:
    #     year, month and day numeric (skeleton "yMd").
    #   * timeZoneName appends the UTC zone text after the time part.
    def format_intl(components, options, locale)
      symbols = calendar_symbols(locale)
      if options[:date_style] || options[:time_style]
        date = if options[:date_style]
                 pattern = style_pattern(locale, "date", options[:date_style])
                 render(pattern, components, symbols, locale: locale, options: options)
               end
        time = if options[:time_style]
                 pattern = style_pattern(locale, "time", options[:time_style])
                 render(pattern, components, symbols, locale: locale, options: options)
               end
        return date if time.nil?
        return time if date.nil?

        glue = style_pattern(locale, "datetime", options[:date_style] || "short")
        return glue.gsub("{1}", date).gsub("{0}", time)
      end

      skeleton = intl_skeleton(options, locale)
      pattern = intl_pattern(locale, skeleton)
      text =
        if pattern
          render(adjust_intl_pattern(pattern, options, locale), components, symbols,
                 locale: locale, options: options)
        elsif (split = intl_split_datetime(components, options, locale, symbols))
          split
        else
          raise Rhoella::FunctionError,
                "DATETIME cannot express the requested options in locale #{locale.inspect} " \
                "(no #{skeleton.inspect} skeleton)"
        end
      if (zone = options[:time_zone_name])
        text = "#{text} #{zone_text(locale, zone)}"
      end
      text
    end

    # The availableFormats skeletons are single-purpose (date "yMMMd" or
    # time "hms"); a component request mixing date and time fields has
    # no combined key. When that happens the date and time parts are
    # looked up as their own skeletons and joined through the locale's
    # medium datetime glue pattern ("{1}, {0}"; {1} date, {0} time) —
    # nil when either half has no skeleton, so the caller falls back.
    def intl_split_datetime(components, options, locale, symbols)
      date_keys = %i[weekday era year month day]
      time_keys = %i[hour minute second day_period]
      return nil unless date_keys.any? { |key| options[key] }
      return nil unless time_keys.any? { |key| options[key] }

      date_options = options.reject do |key, _|
        time_keys.include?(key) || key == :time_zone_name || key == :fractional_second_digits
      end
      time_options = options.reject { |key, _| date_keys.include?(key) || key == :time_zone_name }
      date_pattern = intl_pattern(locale, intl_skeleton(date_options, locale))
      return nil unless date_pattern
      return nil if time_options[:fractional_second_digits] && time_options[:second].nil?

      time_pattern = intl_pattern(locale, intl_skeleton(time_options, locale))
      return nil unless time_pattern

      date_text = render(adjust_intl_pattern(date_pattern, date_options, locale), components, symbols,
                         locale: locale, options: date_options)
      time_text = render(adjust_intl_pattern(time_pattern, time_options, locale), components, symbols,
                         locale: locale, options: time_options)
      glue = style_pattern(locale, "datetime", "medium")
      glue.gsub("{1}", date_text).gsub("{0}", time_text)
    end

    def style_pattern(locale, kind, style)
      Rhoella::Cldr.date_pattern(locale, kind: kind, format: style) ||
        Rhoella::Cldr.date_pattern("en-US", kind: kind, format: style) ||
        raise(Rhoella::CldrError, "no baked #{kind} pattern for #{style.inspect}")
    end

    # The lookup skeleton for the requested component options, in CLDR
    # skeleton order (G y M E d B h m s). The skeleton keys the
    # availableFormats map: numeric width variants share one key
    # ("hm" serves hour numeric and 2-digit alike — the width is
    # applied to the matched pattern by adjust_intl_pattern), while
    # month/weekday/era encode their name style. The day-period B is
    # kept here (skeleton "Bh"/"Bhm"/"Bhms"); intl_pattern drops it
    # when the locale has no B skeleton.
    def intl_skeleton(options, locale)
      skeleton = +""
      skeleton << intl_era(options[:era]) if options[:era]
      skeleton << "y" if options[:year]
      skeleton << intl_skeleton_month(options[:month]) if options[:month]
      skeleton << intl_weekday(options[:weekday]) if options[:weekday]
      skeleton << "d" if options[:day]
      skeleton << "B" if options[:day_period]
      skeleton << (twelve_hour?(options, locale) ? "h" : "H") if options[:hour]
      skeleton << "m" if options[:minute]
      skeleton << "s" if options[:second]
      skeleton
    end

    def intl_era(value)
      { "long" => "GGGG", "short" => "G", "narrow" => "GGGGG" }[value] || "G"
    end

    # The lookup skeleton's month letters: the numeric widths share
    # "M" ("yMd" serves numeric, 2-digit and mixed requests alike — the
    # requested width is applied to the matched pattern afterwards).
    def intl_skeleton_month(value)
      case value
      when "long" then "MMMM"
      when "short", "narrow" then "MMM"
      else "M"
      end
    end

    def intl_month(value)
      case value
      when "2-digit" then "MM"
      when "long" then "MMMM"
      when "short", "narrow" then "MMM"
      else "M"
      end
    end

    def intl_weekday(value)
      value == "long" ? "EEEE" : "E"
    end

    def twelve_hour?(options, locale)
      case options[:hour_cycle]
      when :h11, :h12 then true
      when :h23, :h24 then false
      else default_twelve_hour?(locale)
      end
    end

    # The locale's default hour cycle from its short time pattern: h/K
    # is 12-hour, H/k is 24-hour.
    def default_twelve_hour?(locale)
      pattern = Rhoella::Cldr.date_pattern(locale, kind: "time", format: "short") ||
                Rhoella::Cldr.date_pattern(locale, kind: "time", format: "medium") || ""
      scan = pattern.gsub(/'[^']*'/, "")
      scan.match?(/[hK]/)
    end

    # The skeleton lookup: the skeleton itself, then width-normalised
    # variants (MMMM→MMM, EEEE→E, G-run→G, and the same with the
    # day-period B dropped — the am/pm skeleton), the locale first,
    # then en-US.
    def intl_pattern(locale, skeleton)
      variants = [skeleton]
      norm = normalize_skeleton(skeleton)
      variants << norm if norm != skeleton
      if norm.include?("B")
        without = norm.delete("B")
        variants << without unless without.empty? || variants.include?(without)
      end
      [locale, "en-US"].uniq.each do |loc|
        variants.each do |variant|
          next if variant.empty?

          pattern = Rhoella::Cldr.date_skeleton(loc, variant)
          return pattern if pattern
        end
      end
      nil
    end

    def normalize_skeleton(skeleton)
      skeleton.gsub(/G{4,5}/, "G")
              .gsub(/M{4}(?![M])/, "MMM")
              .gsub(/E{4,5}/, "E")
              .gsub(/h{3,}/, "hh")
              .gsub(/H{3,}/, "HH")
              .gsub(/m{3,}/, "mm")
              .gsub(/s{3,}/, "ss")
    end

    # Apply the requested field widths to the matched skeleton pattern
    # (the pattern's literals, separators and day-period markers stay).
    def adjust_intl_pattern(pattern, options, locale)
      out = +""
      i = 0
      while i < pattern.length
        ch = pattern[i]
        if ch == "'"
          if pattern[i + 1] == "'"
            out << "''"
            i += 2
          else
            j = pattern.index("'", i + 1) || pattern.length
            out << pattern[i..j]
            i = j + 1
          end
        elsif ch =~ /[A-Za-z]/
          j = i
          j += 1 while j < pattern.length && pattern[j] == ch
          out << adjust_field(ch, j - i, options, locale)
          i = j
        else
          out << ch
          i += 1
        end
      end
      out
    end

    def adjust_field(letter, count, options, locale)
      case letter
      when "y", "Y"
        return count.to_s unless options[:year]

        options[:year] == "2-digit" ? "yy" : "y"
      when "M", "L"
        return letter * count unless options[:month]
        # A numeric-width pattern field is kept even for a name-width
        # request: ja/zh availableFormats map the name skeletons to the
        # same "y年M月d日" pattern (the month name there already carries
        # the 月 literal, and the wide name "1月" would double it).
        return letter * count if count < 3 && %w[long short narrow].include?(options[:month])

        intl_month(options[:month])
      when "d"
        return "d" * count unless options[:day]

        options[:day] == "2-digit" ? "dd" : "d"
      when "E", "e", "c"
        return letter * count unless options[:weekday]

        options[:weekday] == "long" ? "EEEE" : "E"
      when "G"
        return "G" * count unless options[:era]

        intl_era(options[:era])
      when "h", "H", "K", "k"
        # The skeleton's hour letter picks the family (h/K 12-hour,
        # H/k 24-hour); "2-digit" doubles it, "numeric" keeps the
        # matched pattern's width (Intl's rule: de "Hm" → "HH:mm"
        # renders 05:04; en "hm" → "h:mm a" renders 5:04 AM).
        return letter * count unless options[:hour]

        options[:hour] == "2-digit" ? letter * 2 : letter * count
      when "m"
        return "m" * count unless options[:minute]

        options[:minute] == "2-digit" ? "mm" : "m" * count
      when "s"
        return "s" * count unless options[:second]

        options[:second] == "2-digit" ? "ss" : "s" * count
      else
        letter * count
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
  end
end
