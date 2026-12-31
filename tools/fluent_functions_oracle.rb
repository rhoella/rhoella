# frozen_string_literal: true

# The Fluent function oracle (rhoella/rhoella#441): the NUMBER option
# matrix and the DATETIME matrix, generated from the Ruby reference and
# replayed by every leg (the semantics/expected vectors' sibling).
#
#   testsuite/semantics/expected/fluent-functions.json
#
# Each case is self-contained: the raw pattern, the variables, and the
# expected rendered value — or the error class and message when the
# function raises (CldrError for a locale/currency/unit the sealed
# package does not carry). A FunctionError is not an oracle error: the
# formatter renders the `NUMBER()` / `DATETIME()` fallback, which is
# the expected value.
#
# The cases run at the bundle defaults (use_isolating off, en-US); the
# locale and every option travel inside the pattern, because the
# registered functions receive only the rendered arguments and named
# options (the registry contract).
module FluentFunctionsOracle
  module_function

  def number_cases
    cases = {}
    add = lambda do |id, pattern, vars|
      cases[id] = { "pattern" => pattern, "vars" => vars }
    end
    num = lambda do |id, options, value|
      pattern = "{ NUMBER($n#{options.empty? ? '' : ", #{options}"}) }"
      add.call(id, pattern, { "n" => value })
    end

    # -- baseline NUMBER semantics (pre-#441 contract, unchanged) ------
    num.call("number-default", "", 3)
    num.call("number-grouping", "", "1234.5")
    num.call("number-min-fraction", 'minimumFractionDigits: 2', 3)
    num.call("number-max-fraction", 'maximumFractionDigits: 1', "3.14159")
    num.call("number-min-integer", 'minimumIntegerDigits: 4', 3)
    num.call("number-no-grouping", 'useGrouping: "false"', "1234.5")
    num.call("number-negative", "", "-1234.5")
    num.call("number-negative-zero", "", "-0")
    num.call("number-round-half-up", 'maximumFractionDigits: 2', "0.995")
    num.call("number-round-down", 'maximumFractionDigits: 2', "0.994")
    num.call("number-non-numeric", "", "soon")
    num.call("number-locale-de", 'locale: "de"', "1234.5")
    num.call("number-locale-de-ch", 'locale: "de-CH"', "1234567.25")
    num.call("number-locale-ja-negative", 'locale: "ja"', "-1234.5")
    num.call("number-locale-es-short-group", 'locale: "es", maximumFractionDigits: 0', "9999")
    num.call("number-locale-es-group", 'locale: "es", maximumFractionDigits: 0', "10000")
    num.call("number-locale-fr-group", 'locale: "fr"', "1234.5")
    num.call("number-locale-ar", 'locale: "ar"', "1234.5")
    num.call("number-locale-unknown", 'locale: "xx"', 1)

    # -- useGrouping ----------------------------------------------------
    num.call("number-usage-always", 'useGrouping: "always"', "1234")
    num.call("number-usage-true", 'useGrouping: "true"', "1234")
    num.call("number-usage-never", 'useGrouping: "never"', "1234")
    num.call("number-usage-min2-short", 'useGrouping: "min2"', "1234")
    num.call("number-usage-min2-long", 'useGrouping: "min2"', "12345")
    num.call("number-usage-invalid", 'useGrouping: "sometimes"', "1234")

    # -- signDisplay ----------------------------------------------------
    num.call("number-sign-always-positive", 'signDisplay: "always"', 5)
    num.call("number-sign-always-negative", 'signDisplay: "always"', -5)
    num.call("number-sign-always-zero", 'signDisplay: "always"', 0)
    num.call("number-sign-never-negative", 'signDisplay: "never"', -5)
    num.call("number-sign-never-positive", 'signDisplay: "never"', 5)
    num.call("number-sign-except-zero-zero", 'signDisplay: "exceptZero"', 0)
    num.call("number-sign-except-zero-negative-zero", 'signDisplay: "exceptZero"', "-0")
    num.call("number-sign-except-zero-positive", 'signDisplay: "exceptZero"', 5)
    num.call("number-sign-except-zero-negative", 'signDisplay: "exceptZero"', -5)
    num.call("number-sign-always-arab", 'locale: "ar", numberingSystem: "arab", signDisplay: "always"', 5)
    num.call("number-sign-invalid", 'signDisplay: "bogus"', 1)

    # -- significant digits --------------------------------------------
    num.call("number-sig-max-3", "maximumSignificantDigits: 3", "123456")
    num.call("number-sig-max-2-roundup", "maximumSignificantDigits: 2", "999")
    num.call("number-sig-max-2-decimal", "maximumSignificantDigits: 2", "1234.5")
    num.call("number-sig-min-3", "minimumSignificantDigits: 3", "1.5")
    num.call("number-sig-min-3-zero", "minimumSignificantDigits: 3", "0")
    num.call("number-sig-max-2-small", "maximumSignificantDigits: 2", "0.0012345")
    num.call("number-sig-min-2-max-4", "minimumSignificantDigits: 2, maximumSignificantDigits: 4", "1.23456")
    num.call("number-sig-min-2-max-4-short", "minimumSignificantDigits: 2, maximumSignificantDigits: 4", "1.5")
    num.call("number-sig-invalid", 'maximumSignificantDigits: "x"', 1)
    num.call("number-digit-negative", "maximumFractionDigits: -1", 1)

    # -- style: percent -------------------------------------------------
    num.call("number-percent-half", 'style: "percent"', "0.5")
    num.call("number-percent-rounds", 'style: "percent"', "0.1234")
    num.call("number-percent-negative", 'style: "percent"', "-0.25")
    num.call("number-percent-max-fraction", 'style: "percent", maximumFractionDigits: 1', "0.1268")
    num.call("number-percent-min-fraction", 'style: "percent", minimumFractionDigits: 2', "0.5")
    num.call("number-percent-de", 'style: "percent", locale: "de"', "0.5")
    num.call("number-percent-fr", 'style: "percent", locale: "fr"', "0.5")
    num.call("number-percent-sign-always", 'style: "percent", signDisplay: "always"', "0.5")
    num.call("number-percent-significant", 'style: "percent", maximumSignificantDigits: 2', "0.1234")

    # -- style: currency -------------------------------------------------
    num.call("number-currency-usd", 'style: "currency", currency: "USD"', "1234.5")
    num.call("number-currency-usd-negative", 'style: "currency", currency: "USD"', "-1234.5")
    num.call("number-currency-usd-zero", 'style: "currency", currency: "USD"', 0)
    num.call("number-currency-usd-half-up", 'style: "currency", currency: "USD"', "1.005")
    num.call("number-currency-usd-min-fraction", 'style: "currency", currency: "USD", minimumFractionDigits: 0', "1234.5")
    num.call("number-currency-jpy", 'style: "currency", currency: "JPY"', "1234.5")
    num.call("number-currency-kwd", 'style: "currency", currency: "KWD"', "1234.5")
    num.call("number-currency-eur-de", 'style: "currency", currency: "EUR", locale: "de"', "1234.5")
    num.call("number-currency-eur-fr", 'style: "currency", currency: "EUR", locale: "fr"', "1234.5")
    num.call("number-currency-eur-ja", 'style: "currency", currency: "JPY", locale: "ja"', "1234")
    num.call("number-currency-chf-de-ch-negative", 'style: "currency", currency: "CHF", locale: "de-CH"', "-1234.5")
    num.call("number-currency-usd-sign-always", 'style: "currency", currency: "USD", signDisplay: "always"', 5)
    num.call("number-currency-usd-sign-never", 'style: "currency", currency: "USD", signDisplay: "never"', -5)
    num.call("number-currency-narrow", 'style: "currency", currency: "CAD", currencyDisplay: "narrowSymbol"', 5)
    num.call("number-currency-code", 'style: "currency", currency: "USD", currencyDisplay: "code"', "1234.5")
    num.call("number-currency-name-plural", 'style: "currency", currency: "USD", currencyDisplay: "name"', "1234.5")
    num.call("number-currency-name-one", 'style: "currency", currency: "USD", currencyDisplay: "name"', "1.00")
    num.call("number-currency-name-de", 'style: "currency", currency: "EUR", currencyDisplay: "name", locale: "de"', "1234.5")
    num.call("number-currency-name-negative", 'style: "currency", currency: "USD", currencyDisplay: "name"', "-1234.5")
    num.call("number-currency-missing", 'style: "currency"', 5)
    num.call("number-currency-bad-code", 'style: "currency", currency: "US"', 5)
    num.call("number-currency-unknown", 'style: "currency", currency: "XYZ"', 5)
    num.call("number-currency-ignored-without-style", 'currency: "USD"', "1234.5")

    # -- style: unit ------------------------------------------------------
    num.call("number-unit-short", 'style: "unit", unit: "kilometer"', "12.5")
    num.call("number-unit-short-one", 'style: "unit", unit: "kilometer"', 1)
    num.call("number-unit-long-plural", 'style: "unit", unit: "kilometer", unitDisplay: "long"', 2)
    num.call("number-unit-long-one", 'style: "unit", unit: "kilometer", unitDisplay: "long"', 1)
    num.call("number-unit-narrow", 'style: "unit", unit: "megabyte", unitDisplay: "narrow"', 3)
    num.call("number-unit-de-long", 'style: "unit", unit: "kilometer", unitDisplay: "long", locale: "de"', 1)
    num.call("number-unit-de-long-two", 'style: "unit", unit: "kilometer", unitDisplay: "long", locale: "de"', 2)
    num.call("number-unit-compound-long", 'style: "unit", unit: "kilometer-per-hour", unitDisplay: "long"', 1)
    num.call("number-unit-compound-de-long", 'style: "unit", unit: "kilometer-per-hour", unitDisplay: "long", locale: "de"', 1)
    num.call("number-unit-compound-short", 'style: "unit", unit: "kilometer-per-hour"', "12.5")
    num.call("number-unit-squared", 'style: "unit", unit: "square-kilometer", unitDisplay: "long"', 5)
    num.call("number-unit-baked-id", 'style: "unit", unit: "length-meter", unitDisplay: "long"', 3)
    num.call("number-unit-negative", 'style: "unit", unit: "kilometer", unitDisplay: "long"', -3)
    num.call("number-unit-missing", 'style: "unit"', 5)
    num.call("number-unit-bad-name", 'style: "unit", unit: "kilo meter!"', 5)
    num.call("number-unit-unknown", 'style: "unit", unit: "widget"', 5)
    num.call("number-unit-ignored-without-style", 'unit: "kilometer"', 5)

    # -- notation: scientific / engineering ------------------------------
    num.call("number-sci-basic", 'notation: "scientific"', 1234)
    num.call("number-sci-small", 'notation: "scientific"', "0.00123")
    num.call("number-sci-zero", 'notation: "scientific"', 0)
    num.call("number-sci-negative", 'notation: "scientific"', -1234)
    num.call("number-sci-rounds", 'notation: "scientific"', "1.23456")
    num.call("number-sci-max-fraction", 'notation: "scientific", maximumFractionDigits: 2', 12345)
    num.call("number-sci-de", 'notation: "scientific", locale: "de"', "1234.5")
    num.call("number-sci-hi", 'notation: "scientific", locale: "hi"', 1234)
    num.call("number-sci-lo", 'notation: "scientific", locale: "lo"', 1234)
    num.call("number-sci-carry", 'notation: "scientific", maximumFractionDigits: 2', "9.999")
    num.call("number-eng-basic", 'notation: "engineering"', 1234)
    num.call("number-eng-two-digits", 'notation: "engineering"', 12345)
    num.call("number-eng-millions", 'notation: "engineering"', 1234567)
    num.call("number-eng-small", 'notation: "engineering"', "0.00123")
    num.call("number-eng-zero", 'notation: "engineering"', 0)
    num.call("number-eng-tens", 'notation: "engineering"', 12)
    num.call("number-eng-carry", 'notation: "engineering", maximumFractionDigits: 1', "999.9")
    num.call("number-notation-invalid", 'notation: "log"', 1)

    # -- notation: compact -------------------------------------------------
    num.call("number-compact-k", 'notation: "compact"', 1234)
    num.call("number-compact-k2", 'notation: "compact"', 12345)
    num.call("number-compact-k3", 'notation: "compact"', 123456)
    num.call("number-compact-thousand", 'notation: "compact"', 1000)
    num.call("number-compact-below", 'notation: "compact"', 999)
    num.call("number-compact-rounds-up", 'notation: "compact"', "999.5")
    num.call("number-compact-million", 'notation: "compact"', 1000000)
    num.call("number-compact-billion", 'notation: "compact"', 1200000000)
    num.call("number-compact-one-half-k", 'notation: "compact"', 1500)
    num.call("number-compact-decimal", 'notation: "compact"', "1234.5")
    num.call("number-compact-zero", 'notation: "compact"', 0)
    num.call("number-compact-negative", 'notation: "compact"', -1234)
    num.call("number-compact-long", 'notation: "compact", compactDisplay: "long"', 1234)
    num.call("number-compact-long-million", 'notation: "compact", compactDisplay: "long"', 1000000)
    num.call("number-compact-invalid-display", 'notation: "compact", compactDisplay: "medium"', 1234)
    num.call("number-compact-de-short-small", 'notation: "compact", locale: "de"', 1234)
    num.call("number-compact-de-short-million", 'notation: "compact", locale: "de"', 1000000)
    num.call("number-compact-de-short-million-half", 'notation: "compact", locale: "de"', 1500000)
    num.call("number-compact-de-long-million", 'notation: "compact", compactDisplay: "long", locale: "de"', 1000000)
    num.call("number-compact-de-long-million-two", 'notation: "compact", compactDisplay: "long", locale: "de"', 2000000)
    num.call("number-compact-fr-long-mille", 'notation: "compact", compactDisplay: "long", locale: "fr"', 1000)
    num.call("number-compact-fr-long-millier", 'notation: "compact", compactDisplay: "long", locale: "fr"', 1500)
    num.call("number-compact-fr-long-mille-plural", 'notation: "compact", compactDisplay: "long", locale: "fr"', 2000)
    num.call("number-compact-fr-short", 'notation: "compact", locale: "fr"', 1234)
    num.call("number-compact-ja", 'notation: "compact", locale: "ja"', 12345)
    num.call("number-compact-ja-oku", 'notation: "compact", locale: "ja"', 123456789)
    num.call("number-compact-ja-man", 'notation: "compact", locale: "ja"', 10000)
    num.call("number-compact-ru-short", 'notation: "compact", locale: "ru"', 1000)
    num.call("number-compact-ru-short-two", 'notation: "compact", locale: "ru"', 2000)
    num.call("number-compact-ru-long-one", 'notation: "compact", compactDisplay: "long", locale: "ru"', 1000)
    num.call("number-compact-ru-long-few", 'notation: "compact", compactDisplay: "long", locale: "ru"', 2000)
    num.call("number-compact-ru-long-many", 'notation: "compact", compactDisplay: "long", locale: "ru"', 5000)
    num.call("number-compact-zh", 'notation: "compact", locale: "zh"', 12345)
    num.call("number-compact-max-fraction-zero", 'notation: "compact", maximumFractionDigits: 0', 999999)
    num.call("number-compact-max-fraction-zero-small", 'notation: "compact", maximumFractionDigits: 0', 1234)
    num.call("number-compact-max-sig-3", 'notation: "compact", maximumSignificantDigits: 3', 1234)
    num.call("number-compact-max-sig-3-k", 'notation: "compact", maximumSignificantDigits: 3', 123456)
    num.call("number-compact-percent", 'notation: "compact", style: "percent"', "0.1234")
    num.call("number-compact-currency", 'notation: "compact", style: "currency", currency: "USD"', 1234)
    num.call("number-compact-unit", 'notation: "compact", style: "unit", unit: "kilometer"', 1234)

    # -- numberingSystem ----------------------------------------------------
    num.call("number-ns-arab-ar", 'locale: "ar", numberingSystem: "arab"', "1234.5")
    num.call("number-ns-deva-hi", 'locale: "hi", numberingSystem: "deva"', "1234567.5")
    num.call("number-ns-arabext-fa", 'locale: "fa", numberingSystem: "arabext"', "1234.5")
    num.call("number-ns-arab-en", 'numberingSystem: "arab"', "1234.5")
    num.call("number-ns-latn-ar", 'locale: "ar", numberingSystem: "latn"', "1234.5")
    num.call("number-ns-hanidec-zh", 'locale: "zh", numberingSystem: "hanidec"', "1234")
    num.call("number-ns-algorithmic", 'numberingSystem: "roman"', "1234")
    num.call("number-ns-unknown", 'numberingSystem: "bogus"', "1234")
    num.call("number-ns-currency", 'style: "currency", currency: "EGP", locale: "ar", numberingSystem: "arab"', "1234.5")

    # -- unknown option names are ignored; option combinations ------------
    num.call("number-unknown-option", 'bogus: "x"', 5)
    num.call("number-style-invalid", 'style: "money"', 5)
    num.call("number-combo-significant-over-fraction",
             "maximumSignificantDigits: 3, maximumFractionDigits: 1", "123.456")
    num.call("number-combo-de-percent-currency",
             'style: "currency", currency: "EUR", locale: "de", minimumFractionDigits: 0', "5")
    cases
  end

  def datetime_cases
    cases = {}
    add = lambda do |id, options, value|
      pattern = "{ DATETIME($d#{options.empty? ? '' : ", #{options}"}) }"
      cases[id] = { "pattern" => pattern, "vars" => { "d" => value } }
    end

    # -- ISO-8601 input shapes (the default shape: yMd) -------------------
    add.call("datetime-date-only", "", "2026-12-30")
    add.call("datetime-datetime-default", "", "2026-12-30T15:04:05")
    add.call("datetime-date-ymd", 'year: "numeric", month: "numeric", day: "numeric"', "2026-01-05")
    add.call("datetime-offset-negative", 'dateStyle: "short", timeStyle: "short"', "2026-12-30T23:30:00-05:00")
    add.call("datetime-offset-positive", 'dateStyle: "medium"', "2026-12-30T00:30:00+09:00")
    add.call("datetime-zulu", 'timeStyle: "medium"', "2026-12-30T15:04:05Z")
    add.call("datetime-fraction-ignored", 'timeStyle: "medium"', "2026-12-30T15:04:05.987")
    add.call("datetime-offset-with-fraction", 'timeStyle: "long"', "2026-12-30T15:04:05.987+02:00")
    add.call("datetime-hour-minute-only", 'timeStyle: "short"', "2026-12-30T15:04")
    add.call("datetime-invalid-text", "", "soon")
    add.call("datetime-invalid-month", "", "2026-13-01")
    add.call("datetime-invalid-february", "", "2026-02-30")
    add.call("datetime-invalid-hour", "", "2026-12-30T25:00")
    add.call("datetime-invalid-space-separator", "", "2026-12-30 15:04")
    add.call("datetime-invalid-slash-date", "", "12/30/2026")
    add.call("datetime-invalid-empty", "", "")
    add.call("datetime-leap-day", 'dateStyle: "medium"', "2024-02-29")
    add.call("datetime-unknown-option", 'bogus: "x", dateStyle: "medium"', "2026-12-30")

    # -- timeZone ---------------------------------------------------------
    add.call("datetime-timezone-utc", 'dateStyle: "medium", timeZone: "UTC"', "2026-12-30")
    add.call("datetime-timezone-etc-utc", 'dateStyle: "medium", timeZone: "Etc/UTC"', "2026-12-30")
    add.call("datetime-timezone-unsupported", 'hour: "numeric", timeZone: "Europe/Berlin"', "2026-12-30T15:04:05")

    # -- dateStyle / timeStyle ---------------------------------------------
    %w[full long medium short].each do |style|
      add.call("datetime-datestyle-#{style}", %(dateStyle: "#{style}"), "2026-12-30")
    end
    %w[full long medium short].each do |style|
      add.call("datetime-timestyle-#{style}", %(timeStyle: "#{style}"), "2026-12-30T15:04:05")
    end
    add.call("datetime-styles-medium-short", 'dateStyle: "medium", timeStyle: "short"', "2026-12-30T15:04:05")
    add.call("datetime-styles-long-medium", 'dateStyle: "long", timeStyle: "medium"', "2026-12-30T15:04:05")
    add.call("datetime-styles-full-full", 'dateStyle: "full", timeStyle: "full"', "2026-12-30T15:04:05")
    add.call("datetime-styles-short-short", 'dateStyle: "short", timeStyle: "short"', "2026-12-30T15:04:05")
    %w[de fr ja].each do |locale|
      add.call("datetime-datestyle-medium-#{locale}", %(dateStyle: "medium", locale: "#{locale}"), "2026-12-30")
      add.call("datetime-datestyle-full-#{locale}", %(dateStyle: "full", locale: "#{locale}"), "2026-12-30")
      add.call("datetime-timestyle-medium-#{locale}", %(timeStyle: "medium", locale: "#{locale}"), "2026-12-30T15:04:05")
      add.call("datetime-styles-medium-short-#{locale}",
               %(dateStyle: "medium", timeStyle: "short", locale: "#{locale}"), "2026-12-30T15:04:05")
      add.call("datetime-styles-long-medium-#{locale}",
               %(dateStyle: "long", timeStyle: "medium", locale: "#{locale}"), "2026-12-30T15:04:05")
    end
    add.call("datetime-datestyle-medium-ar", 'dateStyle: "medium", locale: "ar"', "2026-12-30")
    add.call("datetime-datestyle-medium-ru", 'dateStyle: "medium", locale: "ru"', "2026-12-30")
    add.call("datetime-datestyle-medium-zh", 'dateStyle: "medium", locale: "zh"', "2026-12-30")
    add.call("datetime-timestyle-full-zh", 'timeStyle: "full", locale: "zh"', "2026-12-30T15:04:05")
    add.call("datetime-timestyle-long-de", 'timeStyle: "long", locale: "de"', "2026-12-30T15:04:05")
    add.call("datetime-timestyle-full-en", 'timeStyle: "full"', "2026-12-30T15:04:05")
    add.call("datetime-locale-unknown", 'dateStyle: "medium", locale: "xx"', "2026-12-30")
    add.call("datetime-style-invalid", 'dateStyle: "huge"', "2026-12-30")
    add.call("datetime-style-with-component", 'dateStyle: "medium", year: "numeric"', "2026-12-30")
    add.call("datetime-style-with-timezone-name", 'timeStyle: "short", timeZoneName: "short"', "2026-12-30T15:04:05")

    # -- component options ---------------------------------------------------
    add.call("datetime-comp-ymd", 'year: "numeric", month: "numeric", day: "numeric"', "2026-01-05")
    add.call("datetime-comp-ymd-de", 'year: "numeric", month: "numeric", day: "numeric", locale: "de"', "2026-01-05")
    add.call("datetime-comp-ymd-ja", 'year: "numeric", month: "numeric", day: "numeric", locale: "ja"', "2026-01-05")
    add.call("datetime-comp-y2-md2", 'year: "numeric", month: "2-digit", day: "2-digit"', "2026-01-05")
    add.call("datetime-comp-y2digit", 'year: "2-digit", month: "numeric", day: "numeric"', "2026-01-05")
    add.call("datetime-comp-md2", 'month: "2-digit", day: "2-digit"', "2026-01-05")
    add.call("datetime-comp-mlong-day", 'month: "long", day: "numeric"', "2026-01-05")
    add.call("datetime-comp-mlong-day-de", 'month: "long", day: "numeric", locale: "de"', "2026-01-05")
    add.call("datetime-comp-mshort-day", 'month: "short", day: "numeric"', "2026-01-05")
    add.call("datetime-comp-mnarrow-day", 'month: "narrow", day: "numeric"', "2026-01-05")
    add.call("datetime-comp-ymmlong-d", 'year: "numeric", month: "long", day: "numeric"', "2026-01-05")
    add.call("datetime-comp-ymmlong-d-de", 'year: "numeric", month: "long", day: "numeric", locale: "de"', "2026-01-05")
    add.call("datetime-comp-ymmlong-d-ja", 'year: "numeric", month: "long", day: "numeric", locale: "ja"', "2026-01-05")
    add.call("datetime-comp-weekday-long-md", 'weekday: "long", month: "short", day: "numeric"', "2026-01-05")
    add.call("datetime-comp-weekday-short-ymd", 'weekday: "short", year: "numeric", month: "numeric", day: "numeric"', "2026-01-05")
    add.call("datetime-comp-weekday-narrow-ymd",
             'weekday: "narrow", year: "numeric", month: "numeric", day: "numeric"', "2026-01-05")
    add.call("datetime-comp-weekday-long-ymmlongd",
             'weekday: "long", year: "numeric", month: "long", day: "numeric"', "2026-01-05")
    add.call("datetime-comp-era-long", 'era: "long", year: "numeric"', "2026-01-05")
    add.call("datetime-comp-era-short", 'era: "short", year: "numeric"', "2026-01-05")
    add.call("datetime-comp-era-narrow", 'era: "narrow", year: "numeric"', "2026-01-05")
    add.call("datetime-comp-era-ymd", 'era: "short", year: "numeric", month: "short", day: "numeric"', "2026-01-05")

    # -- time components ------------------------------------------------------
    add.call("datetime-comp-hm", 'hour: "numeric", minute: "numeric"', "2026-12-30T15:04:05")
    add.call("datetime-comp-hm-morning", 'hour: "numeric", minute: "numeric"', "2026-12-30T05:04:05")
    add.call("datetime-comp-hm-2digit", 'hour: "2-digit", minute: "2-digit"', "2026-12-30T05:04:05")
    add.call("datetime-comp-hms", 'hour: "numeric", minute: "numeric", second: "numeric"', "2026-12-30T15:04:05")
    add.call("datetime-comp-hms-2digit",
             'hour: "2-digit", minute: "2-digit", second: "2-digit"', "2026-12-30T05:04:05")
    add.call("datetime-comp-hm-de", 'hour: "numeric", minute: "numeric", locale: "de"', "2026-12-30T05:04:05")
    add.call("datetime-comp-hm-de-pm", 'hour: "numeric", minute: "numeric", locale: "de"', "2026-12-30T15:04:05")
    add.call("datetime-comp-hm-ja", 'hour: "numeric", minute: "numeric", locale: "ja"', "2026-12-30T05:04:05")
    add.call("datetime-comp-hm-fr", 'hour: "numeric", minute: "numeric", locale: "fr"', "2026-12-30T15:04:05")
    add.call("datetime-comp-hour-only", 'hour: "numeric"', "2026-12-30T15:04:05")
    add.call("datetime-comp-hour-only-de", 'hour: "numeric", locale: "de"', "2026-12-30T15:04:05")
    add.call("datetime-comp-second-only", 'second: "numeric"', "2026-12-30T15:04:05")
    add.call("datetime-comp-minute-only", 'minute: "numeric"', "2026-12-30T15:04:05")
    add.call("datetime-comp-hour12-false", 'hour: "numeric", minute: "numeric", hour12: "false"', "2026-12-30T05:04:05")
    add.call("datetime-comp-hour12-true", 'hour: "numeric", minute: "numeric", hour12: "true"', "2026-12-30T15:04:05")
    add.call("datetime-comp-hour12-de", 'hour: "numeric", minute: "numeric", hour12: "true", locale: "de"', "2026-12-30T15:04:05")
    add.call("datetime-comp-hourcycle-h11", 'hour: "numeric", minute: "numeric", hourCycle: "h11"', "2026-12-30T00:04:05")
    add.call("datetime-comp-hourcycle-h12", 'hour: "numeric", minute: "numeric", hourCycle: "h12"', "2026-12-30T00:04:05")
    add.call("datetime-comp-hourcycle-h23", 'hour: "numeric", minute: "numeric", hourCycle: "h23"', "2026-12-30T00:04:05")
    add.call("datetime-comp-hourcycle-h24", 'hour: "numeric", minute: "numeric", hourCycle: "h24"', "2026-12-30T00:04:05")
    add.call("datetime-comp-hourcycle-invalid", 'hour: "numeric", hourCycle: "h99"', "2026-12-30T15:04:05")
    add.call("datetime-comp-hour12-invalid", 'hour: "numeric", hour12: "maybe"', "2026-12-30T15:04:05")
    add.call("datetime-comp-frac-1", 'second: "numeric", fractionalSecondDigits: 1', "2026-12-30T15:04:05.123")
    add.call("datetime-comp-frac-2", 'second: "numeric", fractionalSecondDigits: 2', "2026-12-30T15:04:05.123")
    add.call("datetime-comp-frac-3",
             'hour: "numeric", minute: "numeric", second: "numeric", fractionalSecondDigits: 3', "2026-12-30T15:04:05.123")
    add.call("datetime-comp-frac-de",
             'hour: "numeric", minute: "numeric", second: "numeric", fractionalSecondDigits: 2, locale: "de"', "2026-12-30T15:04:05.123")
    add.call("datetime-comp-frac-without-second", 'hour: "numeric", fractionalSecondDigits: 2', "2026-12-30T15:04:05.123")
    add.call("datetime-comp-frac-invalid", 'second: "numeric", fractionalSecondDigits: 4', "2026-12-30T15:04:05.123")

    # -- day periods ----------------------------------------------------------
    add.call("datetime-comp-dayperiod-afternoon", 'hour: "numeric", dayPeriod: "long"', "2026-12-30T15:04:05")
    add.call("datetime-comp-dayperiod-morning", 'hour: "numeric", dayPeriod: "long"', "2026-12-30T09:04:05")
    add.call("datetime-comp-dayperiod-short", 'hour: "numeric", dayPeriod: "short"', "2026-12-30T15:04:05")
    add.call("datetime-comp-dayperiod-narrow", 'hour: "numeric", dayPeriod: "narrow"', "2026-12-30T15:04:05")
    add.call("datetime-comp-dayperiod-noon", 'hour: "numeric", dayPeriod: "long"', "2026-12-30T12:00:00")
    add.call("datetime-comp-dayperiod-midnight", 'hour: "numeric", dayPeriod: "long"', "2026-12-30T00:30:00")
    add.call("datetime-comp-dayperiod-hm", 'hour: "numeric", minute: "numeric", dayPeriod: "long"', "2026-12-30T15:04:05")
    add.call("datetime-comp-dayperiod-de", 'hour: "numeric", dayPeriod: "long", locale: "de"', "2026-12-30T09:04:05")
    add.call("datetime-comp-dayperiod-without-hour", 'minute: "numeric", dayPeriod: "long"', "2026-12-30T15:04:05")

    # -- timeZoneName ---------------------------------------------------------
    %w[short long shortOffset longOffset shortGeneric longGeneric].each do |zone|
      add.call("datetime-tzname-#{zone}",
               %(hour: "numeric", minute: "numeric", timeZoneName: "#{zone}"), "2026-12-30T15:04:05")
    end
    add.call("datetime-tzname-long-de", 'hour: "numeric", minute: "numeric", timeZoneName: "long", locale: "de"', "2026-12-30T15:04:05")
    add.call("datetime-tzname-short-ja", 'hour: "numeric", minute: "numeric", timeZoneName: "short", locale: "ja"', "2026-12-30T15:04:05")
    add.call("datetime-tzname-long-zh", 'hour: "numeric", minute: "numeric", timeZoneName: "long", locale: "zh"', "2026-12-30T15:04:05")
    add.call("datetime-tzname-invalid", 'hour: "numeric", timeZoneName: "zone"', "2026-12-30T15:04:05")
    add.call("datetime-tzname-without-time", 'dateStyle: "medium", timeZoneName: "short"', "2026-12-30")

    # -- combined date + time components (split through the glue) -------------
    add.call("datetime-comp-date-time",
             'year: "numeric", month: "short", day: "numeric", hour: "numeric", minute: "numeric"',
             "2026-01-05T15:04:05")
    add.call("datetime-comp-date-time-de",
             'year: "numeric", month: "long", day: "numeric", hour: "numeric", minute: "2-digit", locale: "de"',
             "2026-01-05T15:04:05")
    add.call("datetime-comp-date-time-tz",
             'month: "short", day: "numeric", hour: "numeric", minute: "numeric", timeZoneName: "short"',
             "2026-01-05T15:04:05")
    add.call("datetime-comp-date-time-frac",
             'month: "short", day: "numeric", hour: "numeric", minute: "numeric", second: "numeric", fractionalSecondDigits: 2',
             "2026-01-05T15:04:05.123")
    add.call("datetime-comp-era-time",
             'era: "short", year: "numeric", hour: "numeric", minute: "numeric"', "2026-01-05T15:04:05")
    add.call("datetime-comp-unsupported", 'weekday: "long", hour: "numeric"', "2026-01-05T15:04:05")
    cases
  end

  def generate
    out = {}
    [["number", number_cases], ["datetime", datetime_cases]].each do |name, cases|
      out[name] = cases.to_h do |id, entry|
        result = { "pattern" => entry["pattern"], "vars" => entry["vars"] }
        begin
          result["expected"] = Rhoella.format(entry["pattern"], entry["vars"])
        rescue Rhoella::Error => e
          result["error"] = e.class.name.split("::").last
          result["error_message"] = e.message
        end
        [id, result]
      end
    end
    out
  end
end
