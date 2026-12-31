# frozen_string_literal: true

# The XLIFF 2.2 round-trip corpus (rhoella/rhoella#464):
#
#   ruby tools/xliff_oracle.rb            # regenerate testsuite/fuzz/xliff-corpus.json
#   ruby tools/xliff_oracle.rb --check    # verify the committed corpus (CI gate)
#   ruby tools/xliff_oracle.rb [OUT]
#
# Each case is a message source — Fluent (format "ftl", the message id
# `id`, an optional attribute, and optional pgs selector-kind hints) or
# MessageFormat 2 (format "mf2") — with sample parameters. The oracle
# checks the round trip: export to an XLIFF 2.2 document, import it
# back, and the imported source must format to the same strings as the
# original for every parameter set (`expect.outputs`, recorded from the
# reference here). `expect.losses` pins the export's loss categories
# (opaque selects etc.), `expect.pgs_switch` / `expect.pgs_cases` pin
# the Plural, Gender, and Select module mapping (null switch when the
# message has no pgs-mapped select; the case list in document order).
#
# Generated from the Ruby reference; the same fixture is replayed by
# spec/xliff_spec.rb.

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
require_relative "stable_json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

DEFAULT_OUT = File.expand_path("../testsuite/fuzz/xliff-corpus.json", __dir__)

def c(name, format, source, params: [{}], kinds: nil, id: "m", attribute: nil)
  spec = { "name" => name, "format" => format, "source" => source, "params" => params }
  if format == "ftl"
    spec["id"] = id
    spec["attribute"] = attribute if attribute
    spec["kinds"] = kinds if kinds
  end
  spec
end

CASES = [
  # ---- Fluent: plain patterns and placeables ---------------------------
  c("ftl/plain", "ftl",
    "m = Hello, { $who }! { NUMBER($n, minimumFractionDigits: 2) } items, " \
    "see { other.attr } and { -brand }.\nother = O\n    .attr = A\n-brand = B\n",
    params: [{ "who" => "Ann", "n" => "3" }]),
  c("ftl/escapes", "ftl",
    "m = Brace {\"{\"}x{\"}\"} and quote \"q\" ok\n",
    params: [{}]),
  c("ftl/literal-newline", "ftl",
    "m = line one{\"\\u000A\"}line two\n",
    params: [{}]),
  c("ftl/terms", "ftl",
    "m = Brand { -brand }, { -brand.tagline }\n-brand = Metanorma\n    .tagline = the standard\n",
    params: [{}]),
  c("ftl/attribute", "ftl",
    "m = Base { $who }\n    .title = Title { $who }\n",
    id: "m", attribute: "title", params: [{ "who" => "Ann" }]),

  # ---- Fluent: selects → pgs:1.0 ---------------------------------------
  c("ftl/plural", "ftl",
    "m = { $count ->\n    [one] One item\n   *[other] { $count } items\n}\n",
    params: [{ "count" => "1" }, { "count" => "5" }]),
  c("ftl/plural-full", "ftl",
    "m = { $n ->\n    [zero] none\n    [one] one\n    [two] two\n    [few] few\n" \
    "    [many] many\n   *[other] other\n}\n",
    params: [{ "n" => "0" }, { "n" => "1" }, { "n" => "2" }, { "n" => "9" }]),
  c("ftl/select-plus-text", "ftl",
    "m = You have { $n ->\n    [one] one file\n   *[other] { $n } files\n} in { $dir }.\n",
    params: [{ "n" => "1", "dir" => "src" }, { "n" => "2", "dir" => "src" }]),
  c("ftl/gender", "ftl",
    "m = { $g ->\n    [feminine] She replied\n    [masculine] He replied\n   *[other] They replied\n}\n",
    params: [{ "g" => "feminine" }, { "g" => "masculine" }, { "g" => "other" }]),
  c("ftl/select", "ftl",
    "m = { $kind ->\n    [alpha] First\n    [beta] Second\n   *[other] Default\n}\n",
    params: [{ "kind" => "alpha" }, { "kind" => "beta" }, { "kind" => "zzz" }]),
  c("ftl/ordinal-hint", "ftl",
    "m = { $place ->\n    [one] 1st\n    [two] 2nd\n    [few] 3rd\n   *[other] th\n}\n",
    kinds: { "place" => "ordinal" },
    params: [{ "place" => "1" }, { "place" => "2" }, { "place" => "3" }, { "place" => "4" }]),
  c("ftl/numeric-keys", "ftl",
    "m = { $n ->\n    [0] none\n    [1] one\n   *[other] some\n}\n",
    params: [{ "n" => "0" }, { "n" => "1" }, { "n" => "7" }]),
  c("ftl/nested-select", "ftl",
    "m = { $g ->\n    [male] He has { $n ->\n        [one] one thing\n       *[other] { $n } things\n    }\n" \
    "   *[other] They have { $n ->\n        [one] one thing\n       *[other] { $n } things\n    }\n}\n",
    params: [{ "g" => "male", "n" => "one" }, { "g" => "male", "n" => "3" },
             { "g" => "x", "n" => "one" }, { "g" => "x", "n" => "3" }]),
  c("ftl/default-key-other", "ftl",
    "m = { $n ->\n    [one] 1\n   *[fallback] rest\n}\n",
    params: [{ "n" => "1" }, { "n" => "9" }]),
  c("ftl/opaque-selector", "ftl",
    "m = { other ->\n    [a] A\n   *[b] B\n}\nother = M\n",
    params: [{ "other" => "a" }, { "other" => "b" }, { "other" => "zz" }]),
  c("ftl/opaque-key-space", "ftl",
    "m = { $k ->\n    [a b] X\n   *[other] Y\n}\n",
    params: [{ "k" => "a b" }, { "k" => "other" }]),
  c("ftl/opaque-default-collision", "ftl",
    "m = { $k ->\n    [other] O\n   *[z] Z\n}\n",
    params: [{ "k" => "other" }, { "k" => "z" }, { "k" => "q" }]),
  c("ftl/opaque-term-attr", "ftl",
    "m = { -brand.kind ->\n    [std] standard label\n   *[alt] other label\n}\n-brand = B\n    .kind = std\n",
    params: [{}]),

  # ---- MessageFormat 2 --------------------------------------------------
  c("mf2/simple", "mf2",
    "Hello { $who }, you have { $n :number } items and {#b}bold{/b} {|lit|}!",
    params: [{ "who" => "Ann", "n" => 3 }]),
  c("mf2/plural", "mf2",
    ".input {$count :number}\n.match $count\none {{You have one item}}\n* {{You have {$count} items}}\n",
    params: [{ "count" => 1 }, { "count" => 5 }]),
  c("mf2/ordinal", "mf2",
    ".input {$place :number select=ordinal}\n.match $place\none {{You won {$place}st}}\n" \
    "two {{You won {$place}nd}}\nfew {{You won {$place}rd}}\n* {{You won {$place}th}}\n",
    params: [{ "place" => 1 }, { "place" => 2 }, { "place" => 3 }, { "place" => 4 }]),
  c("mf2/string-select", "mf2",
    ".input {$g :string}\n.match $g\n|feminine| {{She replied}}\n|masculine| {{He replied}}\n* {{They replied}}\n",
    params: [{ "g" => "feminine" }, { "g" => "masculine" }, { "g" => "x" }]),
  c("mf2/multi-selector", "mf2",
    ".input {$count :number}\n.input {$g :string}\n.match $count $g\n" \
    "one |feminine| {{she has one}}\none * {{one thing}}\n* |feminine| {{she has {$count}}}\n" \
    "* * {{they have {$count}}}\n",
    params: [{ "count" => 1, "g" => "feminine" }, { "count" => 1, "g" => "x" },
             { "count" => 5, "g" => "feminine" }, { "count" => 5, "g" => "x" }]),
  c("mf2/markup-options", "mf2",
    "Hello {#a title=hi opt=|two words|}x{/a} {#br /}",
    params: [{}]),
  c("mf2/quoted-message", "mf2",
    "{{Hello { $who}!}}",
    params: [{ "who" => "Ann" }]),
  c("mf2/escapes", "mf2",
    "{{A \\{ brace and \\} brace and \\\\ slash}}",
    params: [{}])
].freeze

def format_ftl(source, id, attribute, params)
  bundle = Rhoella::Bundle.new(locales: ["en-US"])
  bundle.add_resource(source)
  vars = params.transform_values(&:to_s)
  out = attribute ? bundle.format(id, vars, attribute) : bundle.format(id, vars)
  [out, bundle.errors]
end

def format_mf2(source, params)
  errors = []
  out = Rhoella.mf2_format(source, params, bidi_isolation: :none, errors: errors)
  [out, errors]
end

def outputs_for(corpus_case, source)
  corpus_case["params"].map do |params|
    out, errors = if corpus_case["format"] == "ftl"
      format_ftl(source, corpus_case["id"], corpus_case["attribute"], params)
    else
      format_mf2(source, params)
    end
    raise "#{corpus_case['name']}: formatter errors #{errors.inspect}" unless errors.empty?

    out
  end
end

def run_case(corpus_case)
  source = corpus_case["source"]
  fmt = corpus_case["format"].to_sym
  exported = Rhoella::Xliff.export(source, format: fmt, kinds: corpus_case["kinds"])
  imported = Rhoella::Xliff.import(exported.text, format: fmt)
  original_outputs = outputs_for(corpus_case, source)
  imported_outputs = outputs_for(corpus_case, imported.text)
  {
    outputs: original_outputs,
    imported_outputs: imported_outputs,
    export_losses: exported.losses.map(&:category),
    import_losses: imported.losses.map(&:category),
    pgs_switch: exported.text[/pgs:switch="([^"]*)"/, 1],
    pgs_cases: exported.text.scan(/pgs:case="([^"]*)"/).flatten
  }
end

def build_corpus
  cases = CASES.map do |corpus_case|
    run = run_case(corpus_case)
    unless run[:outputs] == run[:imported_outputs]
      raise "#{corpus_case['name']}: round trip changed the formatted output " \
            "(#{run[:outputs].inspect} vs #{run[:imported_outputs].inspect})"
    end
    raise "#{corpus_case['name']}: import reported losses #{run[:import_losses].inspect}" unless run[:import_losses].empty?

    entry = {
      "name" => corpus_case["name"],
      "format" => corpus_case["format"],
      "source" => corpus_case["source"]
    }
    entry["id"] = corpus_case["id"] if corpus_case["id"]
    entry["attribute"] = corpus_case["attribute"] if corpus_case["attribute"]
    entry["kinds"] = corpus_case["kinds"] if corpus_case["kinds"]
    entry["params"] = corpus_case["params"]
    entry["expect"] = {
      "outputs" => run[:outputs],
      "losses" => run[:export_losses],
      "pgs_switch" => run[:pgs_switch],
      "pgs_cases" => run[:pgs_cases]
    }
    entry
  end
  {
    "generator" => "tools/xliff_oracle.rb",
    "version" => 1,
    "note" => "XLIFF 2.2 round-trip corpus (rhoella/rhoella#464): export -> import -> format; " \
              "expect.outputs are the formatted strings of the original source (the imported source must " \
              "reproduce them); expect.losses pins the export loss categories; expect.pgs_switch / " \
              "expect.pgs_cases pin the Plural, Gender, and Select module mapping.",
    "cases" => cases
  }
end

def verify_corpus(path)
  corpus = JSON.parse(File.read(path))
  problems = []
  corpus["cases"].each do |entry|
    corpus_case = {
      "name" => entry["name"], "format" => entry["format"], "source" => entry["source"],
      "id" => entry["id"], "attribute" => entry["attribute"], "kinds" => entry["kinds"],
      "params" => entry["params"]
    }
    begin
      run = run_case(corpus_case)
    rescue StandardError => e
      problems << "#{entry['name']}: #{e.class}: #{e.message}"
      next
    end
    problems << "#{entry['name']}: round trip changed the formatted output" unless run[:outputs] == run[:imported_outputs]
    problems << "#{entry['name']}: import losses #{run[:import_losses].inspect}" unless run[:import_losses].empty?
    expect = entry["expect"] || {}
    if run[:outputs] != expect["outputs"]
      problems << "#{entry['name']}: outputs #{run[:outputs].inspect} != committed #{expect['outputs'].inspect}"
    end
    if run[:export_losses] != (expect["losses"] || [])
      problems << "#{entry['name']}: losses #{run[:export_losses].inspect} != committed #{(expect['losses'] || []).inspect}"
    end
    if run[:pgs_switch] != expect["pgs_switch"]
      problems << "#{entry['name']}: pgs:switch #{run[:pgs_switch].inspect} != committed #{expect['pgs_switch'].inspect}"
    end
    if run[:pgs_cases] != (expect["pgs_cases"] || [])
      problems << "#{entry['name']}: pgs:case list #{run[:pgs_cases].inspect} != committed #{(expect['pgs_cases'] || []).inspect}"
    end
  end
  problems.each { |p| warn "xliff corpus: #{p}" }
  if problems.empty?
    puts "xliff corpus: #{corpus['cases'].length} cases round-trip (#{path})"
    0
  else
    1
  end
end

if __FILE__ == $PROGRAM_NAME
  if ARGV.include?("--check")
    file = ARGV.find { |a| !a.start_with?("--") } || DEFAULT_OUT
    exit verify_corpus(file)
  else
    out = ARGV.find { |a| !a.start_with?("--") } || DEFAULT_OUT
    corpus = build_corpus
    File.write(out, StableJson.pretty(corpus) + "\n")
    warn "xliff corpus: #{corpus['cases'].length} cases -> #{out}"
  end
end
