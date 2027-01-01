# frozen_string_literal: true

# The catalog-workflow oracle (rhoella/rhoella#495, rhoella/rhoella#497):
# the reference's `qa_catalog`, `diff_catalog` and `pseudo_localize`
# surfaces as the byte-exact expectations the Rust, TypeScript and
# Python legs replay (fixtures/catalog-workflow-oracle.json in the
# ports; spec replay in this repository).
#
#   qa      the curated (source, target) FTL catalog pairs across the
#           target locales en, pl, ar and ru: missing/extra messages and
#           attributes, missing/extra variables and terms, plural arms
#           missing for the target locale's CLDR categories, values and
#           attributes identical to the source, parser diagnostics
#   diff    the curated old/new FTL catalog pairs: added/removed
#           entries, changed values and attributes, variable, term and
#           plural-arm changes
#   pseudo  pseudo_localize inputs (ASCII letters mapped, everything
#           else unchanged)
#
#   ruby tools/workflow_oracle.rb            # regenerate testsuite/fuzz/catalog-workflow-oracle.json
#   ruby tools/workflow_oracle.rb --check    # replay the committed oracle (CI)
#   ruby tools/workflow_oracle.rb [OUT]      # regenerate to OUT

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
require_relative "stable_json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

DEFAULT_OUT = File.expand_path("../testsuite/fuzz/catalog-workflow-oracle.json", __dir__)

PLURAL_SELECT = <<~FTL
  items = { NUMBER($count) ->
      [one] One item
     *[other] { $count } items
  }
FTL

QA_CASES = [
  {
    "name" => "clean",
    "source_locale" => "en", "target_locale" => "en",
    "source" => "greet = Hello { $name }\n",
    "target" => "greet = Bonjour { $name }\n"
  },
  {
    "name" => "missing-and-extra-message",
    "source_locale" => "en", "target_locale" => "en",
    "source" => "greet = Hello\ngoodbye = Bye\n",
    "target" => "greet = Bonjour\nhello = Salut\n"
  },
  {
    "name" => "attributes",
    "source_locale" => "en", "target_locale" => "en",
    "source" => "greet = Hello\n    .alt = Hi there\n    .long = A longer greeting\n",
    "target" => "greet = Bonjour\n    .alt = Salut\n    .old = Ancien\n"
  },
  {
    "name" => "variables",
    "source_locale" => "en", "target_locale" => "en",
    "source" => "greet = Hello { $name }, you have { $count }\n",
    "target" => "greet = Bonjour { $name }, vous avez { $total }\n"
  },
  {
    "name" => "terms",
    "source_locale" => "en", "target_locale" => "en",
    "source" => "-brand = Acme\nuse = Welcome to { -brand }\n",
    "target" => "use = Bienvenue chez { -marque }\n"
  },
  {
    "name" => "identical-value-and-attribute",
    "source_locale" => "en", "target_locale" => "en",
    "source" => "brand = Rhoella\nok = OK\n    .short = OK\n",
    "target" => "brand = Rhoella\nok = D'accord\n    .short = OK\n"
  },
  {
    "name" => "plural-arms-en-complete",
    "source_locale" => "en", "target_locale" => "en",
    "source" => PLURAL_SELECT,
    "target" => <<~FTL
      items = { NUMBER($count) ->
          [one] A single item
         *[other] { $count } things
      }
    FTL
  },
  {
    "name" => "plural-arms-pl",
    "source_locale" => "en", "target_locale" => "pl",
    "source" => PLURAL_SELECT,
    "target" => <<~FTL
      items = { NUMBER($count) ->
          [one] Jeden element
         *[other] { $count } elementów
      }
    FTL
  },
  {
    "name" => "plural-arms-ar",
    "source_locale" => "en", "target_locale" => "ar",
    "source" => PLURAL_SELECT,
    "target" => <<~FTL
      items = { NUMBER($count) ->
          [zero] لا عناصر
          [one] عنصر واحد
          [two] عنصران
         *[many] { $count } عنصرًا
      }
    FTL
  },
  {
    "name" => "plural-arms-ru",
    "source_locale" => "en", "target_locale" => "ru",
    "source" => PLURAL_SELECT,
    "target" => <<~FTL
      items = { NUMBER($count) ->
          [one] один элемент
          [few] { $count } элемента
          [many] { $count } элементов
         *[other] { $count } элемента
      }
    FTL
  },
  {
    "name" => "plural-arms-multiple-selects",
    "source_locale" => "en", "target_locale" => "pl",
    "source" => <<~FTL,
      a = { NUMBER($n) ->
          [one] one
         *[other] { $n }
      }
      b = Items: { NUMBER($n) ->
          [one] one item
         *[other] { $n } items
      }
    FTL
    "target" => <<~FTL
      a = { NUMBER($n) ->
          [one] jeden
         *[other] { $n }
      }
      b = Elementy: { NUMBER($n) ->
         *[other] { $n } elementów
      }
    FTL
  },
  {
    "name" => "plural-arms-unknown-locale",
    "source_locale" => "en", "target_locale" => "xx",
    "source" => PLURAL_SELECT,
    "target" => "items = { NUMBER($count) ->\n    [one] one\n   *[other] { $count }\n}\n"
  },
  {
    "name" => "parse-errors",
    "source_locale" => "en", "target_locale" => "en",
    "source" => "ok = fine\n???\nbroken = { $x -> }\n",
    "target" => "ok = bien\nbad = { }\n"
  },
  {
    "name" => "term-entry-and-references",
    "source_locale" => "en", "target_locale" => "en",
    "source" => "-brand = Acme\n    .title = Acme Corp\nuse = { -brand.title } and { -brand }\n",
    "target" => "-brand = Acme\n    .title = Acme SARL\nuse = { -brand.title } and { -brand }\n"
  }
].freeze

DIFF_CASES = [
  {
    "name" => "unchanged",
    "old" => "greet = Hello { $name }\n",
    "new" => "greet = Hello { $name }\n"
  },
  {
    "name" => "added-and-removed",
    "old" => "greet = Hello\nbye = Bye\n",
    "new" => "greet = Hello\nwelcome = Welcome\n"
  },
  {
    "name" => "changed-value-and-attributes",
    "old" => "greet = Hello\n    .alt = Hi\n    .old = Old\n",
    "new" => "greet = Hello there\n    .alt = Hi\n    .newattr = New\n"
  },
  {
    "name" => "variables-and-terms",
    "old" => "greet = Hello { $name } from { -brand }\n",
    "new" => "greet = Hello { $name } { $title } from { -brand } and { -maker }\n"
  },
  {
    "name" => "plural-arms",
    "old" => PLURAL_SELECT,
    "new" => <<~FTL
      items = { NUMBER($count) ->
          [one] One item
          [few] { $count } items
         *[other] { $count } items
      }
    FTL
  },
  {
    "name" => "terms-and-messages",
    "old" => "-brand = Acme\nuse = { -brand }\n",
    "new" => "use = { -brand }\n-brand = Acme Corp\n"
  }
].freeze

PSEUDO_CASES = [
  "Hello, world!",
  "a=one $name { $count } -term",
  "ABC xyz 123",
  "¡Hola, señor! 日本語 😀",
  ""
].freeze

def build_oracle
  qa = QA_CASES.map do |c|
    findings = Rhoella.qa_catalog(
      c["source"], c["target"],
      source_locale: c["source_locale"], target_locale: c["target_locale"]
    )
    {
      "name" => c["name"],
      "source_locale" => c["source_locale"],
      "target_locale" => c["target_locale"],
      "source" => c["source"],
      "target" => c["target"],
      "findings" => findings.map do |f|
        { "code" => f["code"], "entry" => f["entry"], "attribute" => f["attribute"],
          "detail" => f["detail"], "side" => f["side"] }
      end
    }
  end
  diff = DIFF_CASES.map do |c|
    changes = Rhoella.diff_catalog(c["old"], c["new"])
    {
      "name" => c["name"],
      "old" => c["old"],
      "new" => c["new"],
      "changes" => changes.map do |ch|
        { "code" => ch["code"], "entry" => ch["entry"], "attribute" => ch["attribute"],
          "detail" => ch["detail"] }
      end
    }
  end
  pseudo = PSEUDO_CASES.map do |input|
    { "input" => input, "output" => Rhoella.pseudo_localize(input) }
  end
  {
    "generator" => "tools/workflow_oracle.rb",
    "cldr_release" => Rhoella::Cldr.release,
    "note" => "qa_catalog findings (code, entry, attribute, detail, side) and diff_catalog changes " \
              "(code, entry, attribute, detail) in their deterministic order; pseudo_localize input " \
              "and output text",
    "qa" => qa,
    "diff" => diff,
    "pseudo" => pseudo
  }
end

def check(file)
  problems = []
  data = JSON.parse(File.read(file))
  data["qa"].each do |row|
    got = Rhoella.qa_catalog(row["source"], row["target"],
                             source_locale: row["source_locale"], target_locale: row["target_locale"])
    got = got.map do |f|
      { "code" => f["code"], "entry" => f["entry"], "attribute" => f["attribute"],
        "detail" => f["detail"], "side" => f["side"] }
    end
    next if got == row["findings"]

    problems << "qa #{row['name']}: #{got.inspect} != committed #{row['findings'].inspect}"
  end
  data["diff"].each do |row|
    got = Rhoella.diff_catalog(row["old"], row["new"]).map do |ch|
      { "code" => ch["code"], "entry" => ch["entry"], "attribute" => ch["attribute"],
        "detail" => ch["detail"] }
    end
    next if got == row["changes"]

    problems << "diff #{row['name']}: #{got.inspect} != committed #{row['changes'].inspect}"
  end
  data["pseudo"].each_with_index do |row, index|
    got = Rhoella.pseudo_localize(row["input"])
    problems << "pseudo #{index}: #{got.inspect} != committed #{row['output'].inspect}" if got != row["output"]
  end

  regenerated = build_oracle
  if "#{StableJson.pretty(regenerated)}\n" != File.read(file)
    problems << "committed oracle differs from a fresh regeneration"
  end

  problems.first(12).each { |problem| warn "workflow oracle: #{problem}" }
  if problems.empty?
    puts "workflow oracle: #{data['qa'].length} qa, #{data['diff'].length} diff, " \
         "#{data['pseudo'].length} pseudo cases replay against the reference and regenerate byte-identically (#{file})"
    0
  else
    1
  end
end

if __FILE__ == $PROGRAM_NAME
  Rhoella::Cldr.data_path = ENV["RHOELLA_CLDR_DATA"] || File.expand_path("../vendor/cldr", __dir__)

  if ARGV.include?("--check")
    file = ARGV.find { |arg| !arg.start_with?("--") } || DEFAULT_OUT
    exit check(file)
  else
    out = ARGV.find { |arg| !arg.start_with?("--") } || DEFAULT_OUT
    oracle = build_oracle
    File.write(out, "#{StableJson.pretty(oracle)}\n")
    warn "workflow oracle: #{oracle['qa'].length} qa, #{oracle['diff'].length} diff, " \
         "#{oracle['pseudo'].length} pseudo cases -> #{out}"
  end
end
