# frozen_string_literal: true

# Differential fuzzing across the four legs (rhoella/rhoella#264).
#
#   ruby tools/fuzz_parity.rb                     # the PR budget: seeds 1..3, 8 docs each
#   ruby tools/fuzz_parity.rb --seed 42 --count 20
#   ruby tools/fuzz_parity.rb --seeds 1-40 --count 25   # the larger scheduled run
#   ruby tools/fuzz_parity.rb --seed 20261219 --count 30 --emit testsuite/fuzz/corpus.json
#   ruby tools/fuzz_parity.rb --replay testsuite/fuzz/corpus.json
#
# The generator is seed-driven and deterministic (SplitMix64): the same
# seed always yields the same FTL documents. Each document mixes
# messages, terms, attributes, multiline patterns, placeables, select
# expressions, references and cycles, isolation characters, unicode and
# surrogate escapes, comments, junk lines and malformed tails.
#
# Every document is parsed and resolved by the RUBY REFERENCE engine
# (the arbiter); the case records the reference's Bundle construction
# errors (type + desc, the multiset contract), the has_message answers
# and the format results — a string, the null value, or an error class
# and message. `--emit` writes that corpus fixture; the Rust, TypeScript
# and Python legs replay it (tests/fuzz_corpus.rs, test_fuzz_corpus.ts,
# test_fuzz_corpus.py) and `--replay` re-checks it against the reference.
#
# The native differential runs wherever the magnus extension is built:
# random raw patterns (the parse-errors surface: pattern + vars +
# messages) are formatted by the Ruby reference and by the Rust core
# (RHOELLA_ENGINE=rust) and the two outcomes — value or error class and
# message — must agree. A mismatch is shrunk (line deletion, then
# character deletion) and the seed, the pair of outcomes and the minimal
# input are printed.

$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"
require "json"
require_relative "stable_json"

Rhoella::Cldr.data_path = File.expand_path("../vendor/cldr", __dir__)

module FuzzParity
  MASK = 0xFFFFFFFFFFFFFFFF

  USAGE = <<~TEXT
    Usage: ruby tools/fuzz_parity.rb [options]

      --seed N          generate from this seed
      --seeds A-B       iterate the seed range A..B
      --count N         documents per seed (default 8)
      --emit PATH       write the generated corpus fixture (one seed only)
      --replay PATH     re-check a corpus fixture against the Ruby reference
      --no-native       skip the native raw-pattern differential even when available
      --help            this text
  TEXT

  # SplitMix64 — deterministic across Ruby versions (pure masked integer ops).
  class Rng
    def initialize(seed)
      @state = seed & MASK
    end

    def next_u64
      @state = (@state + 0x9E3779B97F4A7C15) & MASK
      z = @state
      z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & MASK
      z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & MASK
      z ^ (z >> 31)
    end

    def int(n)
      next_u64 % n
    end

    def pick(list)
      list[int(list.length)]
    end

    def chance(num, den)
      int(den) < num
    end
  end

  IDS = %w[alpha beta gamma delta msg-a msg-b].freeze
  TERMS = %w[-brand -unit -title].freeze
  ATTRS = %w[note tag hint].freeze
  VARS = %w[name count n x].freeze
  WORDS = ["hello", "world", "lorem", "ipsum", "ruby", "fluent", "text",
           "日本語", "naïve", "é"].freeze

  STRING_PLACEABLES = [
    '{ "plain" }',
    '{ "quote \\" and \\\\ backslash" }',
    '{ "\\u0041\\u00e9" }',
    '{ "\\uD83D\\uDE02" }',
    '{ "\\U01F602" }',
    '{ "\\u2028 sep" }',
    '{ "" }'
  ].freeze

  VAR_SETS = [
    {},
    { "name" => "N" },
    { "count" => "one" },
    { "count" => "3" },
    { "count" => "2" },
    { "n" => "2" },
    { "n" => "1.5" },
    { "x" => "a" },
    { "name" => "N", "count" => "one", "n" => "1", "x" => "a" }
  ].freeze

  JUNK_LINES = ["???", "] stray", "{ no id", "= missing", "   .dangling = x", "-- --"].freeze

  MALFORMED = [
    'broken-a = { $x ',
    'broken-b = { $x -> [one] only without default }',
    'broken-c = { "bad \\q escape" }',
    'broken-d = { lowercase() }',
    'broken-e = { $x.attr }',
    'broken-f = { 1 2 }',
    'broken-g = { }',
    'broken-h = { $x -> [one] A }',
    'broken-i = { NUMBER }'
  ].freeze

  # Minimized inputs crystallized from fuzz findings: every emitted
  # corpus carries them (rhoella/rhoella#264 — "every discovered
  # mismatch becomes a regression test").
  REGRESSIONS = [
    # The reference crashed (TypeError) on an empty string literal
    # beside text: `merge_adjacent_text` span arithmetic over a
    # zero-length literal span.
    { "id" => "regression-empty-string-literal", "source" => "m = a { \"\" }\n" }
  ].freeze

  # The messages table the raw-pattern differential formats against.
  RAW_MESSAGES = {
    "alpha" => "A { $name }",
    "beta" => "B { alpha }",
    "-brand" => "Brand { $x }",
    "num" => "{ NUMBER($n) }"
  }.freeze

  # The seed-driven document generator.
  class Generator
    def initialize(seed)
      @rng = Rng.new(seed)
      @seed = seed
    end

    def documents(count)
      docs = (0...count).map do |i|
        { "id" => "seed-#{@seed}-#{format('%03d', i)}", "source" => document }
      end
      docs + REGRESSIONS
    end

    def document
      n = 2 + @rng.int(5)
      "#{(0...n).map { entry }.join("\n")}\n"
    end

    def entry
      case @rng.int(15)
      when 0 then simple_message
      when 1 then message_with_attrs
      when 2 then attrs_only
      when 3 then multiline
      when 4 then select_message
      when 5 then term
      when 6 then reference_message
      when 7 then cycle_pair
      when 8 then dup_message
      when 9 then @rng.pick(JUNK_LINES)
      when 10 then @rng.pick(MALFORMED)
      when 11 then unicode_message
      when 12 then comment_line
      when 13 then empty_message
      else simple_message
      end
    end

    def simple_message
      "#{@rng.pick(IDS)} = #{text_with_placeable}"
    end

    def text_with_placeable
      parts = [@rng.pick(WORDS), @rng.pick(WORDS)]
      parts.insert(@rng.int(parts.length + 1), placeable) if @rng.chance(2, 3)
      parts.join(" ")
    end

    def placeable
      case @rng.int(10)
      when 0 then "{ $#{@rng.pick(VARS)} }"
      when 1 then "{ #{@rng.pick(IDS)} }"
      when 2 then "{ #{@rng.pick(IDS)}.#{@rng.pick(ATTRS)} }"
      when 3 then "{ #{@rng.pick(TERMS)}.#{@rng.pick(ATTRS)} }"
      when 4 then "{ #{@rng.pick(TERMS)} }"
      when 5 then @rng.pick(STRING_PLACEABLES)
      when 6 then "{ #{@rng.int(1000)} }"
      when 7 then "{ NUMBER($#{@rng.pick(VARS)}) }"
      when 8 then "{ UNKNOWN_FN($#{@rng.pick(VARS)}) }"
      else "{ $#{@rng.pick(VARS)} }"
      end
    end

    def message_with_attrs
      [
        "#{@rng.pick(IDS)} = #{text_with_placeable}",
        "    .#{@rng.pick(ATTRS)} = #{@rng.pick(WORDS)}",
        "    .#{@rng.pick(ATTRS)} = { $#{@rng.pick(VARS)} }"
      ].join("\n")
    end

    def attrs_only
      "#{@rng.pick(IDS)} =\n    .#{@rng.pick(ATTRS)} = only the attribute"
    end

    def multiline
      lines = ["#{@rng.pick(IDS)} =",
               "    line one { $#{@rng.pick(VARS)} }",
               "    line two #{@rng.pick(WORDS)}"]
      lines.insert(2, "") if @rng.chance(1, 4)
      lines.join("\n")
    end

    def select_message
      id = @rng.pick(IDS)
      var = @rng.pick(VARS)
      if @rng.chance(1, 2)
        "#{id} = { $#{var} ->\n    [one] one item\n    [3] three\n   *[other] other { $#{var} }\n}"
      else
        "#{id} = { $#{var} ->\n    [a] arm A\n   *[other] arm other\n}"
      end
    end

    def term
      "#{@rng.pick(TERMS)} = #{@rng.pick(WORDS)} { $#{@rng.pick(VARS)} }\n" \
        "    .#{@rng.pick(ATTRS)} = #{@rng.pick(WORDS)}"
    end

    def reference_message
      "#{@rng.pick(IDS)} = see { #{@rng.pick(IDS)} } and { #{@rng.pick(IDS)}.#{@rng.pick(ATTRS)} }"
    end

    def cycle_pair
      "cyc-a = point to { cyc-b }\ncyc-b = back to { cyc-a }"
    end

    def dup_message
      id = @rng.pick(IDS)
      "#{id} = first #{@rng.pick(WORDS)}\n#{id} = second #{@rng.pick(WORDS)}\n"
    end

    def unicode_message
      text = @rng.pick(["hello 😀", "iso ⁨mark⁩ text", "日本語 text",
                        "combining é text"])
      "#{@rng.pick(IDS)} = #{text} { $#{@rng.pick(VARS)} }"
    end

    def comment_line
      "## #{@rng.pick(WORDS)} #{@rng.int(100)}"
    end

    def empty_message
      "#{@rng.pick(IDS)} ="
    end

    # A raw pattern for the native differential: valid fragments, select
    # expressions and the malformed tails (the parse-error surface).
    def raw_pattern
      case @rng.int(8)
      when 0 then "#{@rng.pick(WORDS)} #{placeable} #{@rng.pick(WORDS)}"
      when 1 then select_pattern
      when 2 then @rng.pick(MALFORMED).sub(/\A[^=]+= /, "")
      when 3 then "{ $#{@rng.pick(VARS)} } { #{@rng.pick(IDS)} }"
      when 4 then "#{@rng.pick(STRING_PLACEABLES)} tail"
      when 5 then "{ NUMBER($n) } and { $n }"
      when 6 then "{ $#{@rng.pick(VARS)} -> [a] A *[other] B }"
      else "#{@rng.pick(WORDS)} { $#{@rng.pick(VARS)} }"
      end
    end

    def raw_case
      { "pattern" => raw_pattern, "vars" => @rng.pick(VAR_SETS) }
    end

    def select_pattern
      var = @rng.pick(VARS)
      if @rng.chance(1, 2)
        "{ $#{var} ->\n    [one] one\n   *[other] other { $#{var} } }"
      else
        "{ $#{var} -> [a] A *[other] B }"
      end
    end
  end

  module_function

  def with_engine(engine)
    previous = ENV["RHOELLA_ENGINE"]
    ENV["RHOELLA_ENGINE"] = engine
    yield
  ensure
    if previous.nil?
      ENV.delete("RHOELLA_ENGINE")
    else
      ENV["RHOELLA_ENGINE"] = previous
    end
  end

  def native_available?
    defined?(Rhoella::Native) && Rhoella::Native.available?
  end

  # Capture one document's reference expectations: the construction
  # errors as a type+desc multiset, the has_message probes and a bounded
  # set of format cases (value, null or error class + message).
  def capture(source, rng)
    bundle = with_engine("ruby") do
      b = Rhoella::Bundle.new
      b.add_resource(source)
      b
    end

    errors = bundle.errors.map { |e| { "type" => e.type, "desc" => e.desc } }
    probes = (IDS + TERMS + %w[cyc-a cyc-b absent-id]).uniq
    has_message = probes.to_h { |probe| [probe, bundle.has_message?(probe)] }

    pool = bundle.messages.keys.reject { |id| id.start_with?("-") }.sort
    chosen = []
    3.times do
      break if pool.empty?

      chosen << pool.delete_at(rng.int(pool.size))
    end

    format_cases = []
    chosen.each do |id|
      vars = rng.pick(VAR_SETS)
      format_cases << format_case(bundle, id, vars, nil)
      attrs = bundle.messages[id].attributes
      next if attrs.empty? || !rng.chance(1, 2)

      format_cases << format_case(bundle, id, vars, rng.pick(attrs.keys))
    end
    format_cases << format_case(bundle, "absent-id", {}, nil)
    first_with_attrs = chosen.find { |id| !bundle.messages[id].attributes.empty? }
    if first_with_attrs
      format_cases << format_case(bundle, first_with_attrs, {}, "absent-attr")
    end

    {
      "source" => source,
      "errors" => errors,
      "has_message" => has_message,
      "format" => format_cases
    }
  end

  def format_case(bundle, id, vars, attribute)
    c = { "id" => id, "vars" => vars }
    c["attribute"] = attribute if attribute
    begin
      value = with_engine("ruby") { bundle.format(id, vars, attribute) }
      c["expected"] = value
    rescue Rhoella::Error => e
      c["error"] = e.class.name.split("::").last
      c["error_message"] = e.message
    end
    c
  end

  # Re-check one corpus case against the Ruby reference. Returns a list
  # of human-readable mismatches (empty = clean).
  def check_case(record)
    source = record["source"]
    failures = []
    bundle = with_engine("ruby") do
      b = Rhoella::Bundle.new
      b.add_resource(source)
      b
    end

    want = (record["errors"] || []).map { |e| [e["type"], e["desc"]] }.sort
    got = bundle.errors.map { |e| [e.type, e.desc] }.sort
    failures << "errors: want #{want.inspect}, got #{got.inspect}" unless got == want

    (record["has_message"] || {}).each do |id, expected|
      actual = bundle.has_message?(id)
      failures << "has_message #{id.inspect}: want #{expected}, got #{actual}" unless actual == expected
    end

    (record["format"] || []).each do |fc|
      id = fc["id"]
      vars = fc["vars"] || {}
      attribute = fc["attribute"]
      begin
        value = with_engine("ruby") { bundle.format(id, vars, attribute) }
        if fc.key?("error")
          failures << "format #{id.inspect} #{vars.inspect}: want error #{fc['error']}, got #{value.inspect}"
        elsif fc["expected"] != value
          failures << "format #{id.inspect} #{vars.inspect}: want #{fc['expected'].inspect}, got #{value.inspect}"
        end
      rescue Rhoella::Error => e
        klass = e.class.name.split("::").last
        if !fc.key?("error")
          failures << "format #{id.inspect} #{vars.inspect}: want #{fc['expected'].inspect}, got #{klass}: #{e.message}"
        elsif fc["error"] != klass || fc["error_message"] != e.message
          failures << "format #{id.inspect} #{vars.inspect}: want #{fc['error']}: #{fc['error_message']}, got #{klass}: #{e.message}"
        end
      end
    end
    failures.map { |f| "#{record['id'] || 'case'}: #{f}" }
  end

  # A raw-format outcome: ["ok", value] or ["error", class, message].
  def outcome(engine, pattern, vars, messages)
    value = with_engine(engine) { Rhoella.format(pattern, vars, messages) }
    ["ok", value]
  rescue Rhoella::Error => e
    ["error", e.class.name.split("::").last, e.message]
  end

  # Greedy shrinker: line deletion first, then character deletion —
  # stops when no single deletion keeps the predicate true.
  def shrink(input)
    current = input
    loop do
      reduced = false
      lines = current.split("\n", -1)
      if lines.length > 1
        lines.each_index do |i|
          candidate = (lines[0...i] + lines[(i + 1)..]).join("\n")
          next if candidate.empty? || !yield(candidate)

          current = candidate
          reduced = true
          break
        end
        next if reduced
      end
      (0...current.length).each do |i|
        candidate = current[0...i] + current[(i + 1)..]
        next if candidate.empty? || !yield(candidate)

        current = candidate
        reduced = true
        break
      end
      break unless reduced
    end
    current
  end

  # The raw-pattern Ruby-vs-Rust differential for one seed. Returns
  # [failures, compared_count].
  def native_differential(seed, count)
    gen = Generator.new(seed ^ 0x5DEECE66D)
    failures = []
    compared = 0
    count.times do
      rc = gen.raw_case
      pattern = rc["pattern"]
      vars = rc["vars"]
      reference = outcome("ruby", pattern, vars, RAW_MESSAGES)
      native = outcome("rust", pattern, vars, RAW_MESSAGES)
      compared += 1
      next if reference == native

      minimal = shrink(pattern) do |candidate|
        outcome("ruby", candidate, vars, RAW_MESSAGES) != outcome("rust", candidate, vars, RAW_MESSAGES)
      end
      failures << <<~MISMATCH
        seed=#{seed} raw-pattern mismatch
          pattern:   #{pattern.inspect}
          reference: #{reference.inspect}
          native:    #{native.inspect}
          minimal:   #{minimal.inspect}
      MISMATCH
    end
    [failures, compared]
  end

  def parse_args(argv)
    opts = { seeds: nil, seed: nil, count: 8, emit: nil, replay: nil, native: true }
    args = argv.dup
    while (arg = args.shift)
      case arg
      when "--seed" then opts[:seed] = Integer(args.shift)
      when "--seeds"
        range = args.shift
        a, b = range.split("-", 2)
        opts[:seeds] = (Integer(a)..Integer(b || a)).to_a
      when "--count" then opts[:count] = Integer(args.shift)
      when "--emit" then opts[:emit] = args.shift
      when "--replay" then opts[:replay] = args.shift
      when "--no-native" then opts[:native] = false
      when "--help", "-h" then opts[:help] = true
      else
        warn "fuzz_parity: unknown option #{arg.inspect}"
        return nil
      end
    end
    opts
  end

  def replay_file(path)
    corpus = JSON.parse(File.read(path))
    failures = []
    corpus.fetch("cases").each { |record| failures.concat(check_case(record)) }
    if failures.empty?
      warn "fuzz replay: #{corpus['cases'].length} cases from #{path} match the reference " \
           "(seed #{corpus['seed']})"
      0
    else
      failures.first(50).each { |f| warn "  #{f}" }
      warn "fuzz replay FAILED — #{failures.length} problem(s)"
      1
    end
  end

  def run(argv)
    opts = parse_args(argv)
    return 2 if opts.nil?
    if opts[:help]
      puts USAGE
      return 0
    end
    return replay_file(opts[:replay]) if opts[:replay]

    seeds = opts[:seeds] || (opts[:seed] ? [opts[:seed]] : [1, 2, 3])
    if opts[:emit]
      if seeds.length != 1
        warn "fuzz_parity: --emit needs a single seed (--seed N)"
        return 2
      end
      rng = Rng.new(seeds.first)
      gen = Generator.new(seeds.first)
      records = gen.documents(opts[:count]).map do |doc|
        capture(doc["source"], rng).merge("id" => doc["id"])
      end
      corpus = {
        "schema" => 1,
        "generator" => "tools/fuzz_parity.rb",
        "seed" => seeds.first,
        "count" => opts[:count],
        "cases" => records
      }
      File.write(opts[:emit], StableJson.pretty(corpus) + "\n")
      warn "fuzz emit: #{records.length} cases (seed #{seeds.first}) -> #{opts[:emit]}"
      return 0
    end

    failures = []
    total_docs = 0
    total_cases = 0
    seeds.each do |seed|
      rng = Rng.new(seed)
      gen = Generator.new(seed)
      gen.documents(opts[:count]).each do |doc|
        record = capture(doc["source"], rng).merge("id" => doc["id"])
        failures.concat(check_case(record))
        total_docs += 1
        total_cases += record["format"].length
      end
    end

    warn "fuzz parity: seeds #{seeds.first}..#{seeds.last} — #{total_docs} documents, " \
         "#{total_cases} format cases, #{failures.length} mismatch(es)"

    native_note = "native differential: skipped (the magnus extension is not built)"
    if opts[:native] && native_available?
      native_failures = []
      compared = 0
      seeds.each do |seed|
        f, n = native_differential(seed, opts[:count] * 4)
        native_failures.concat(f)
        compared += n
      end
      failures.concat(native_failures)
      native_note = "native differential: #{compared} raw patterns, " \
                    "#{native_failures.length} mismatch(es)"
    end
    warn native_note

    if failures.empty?
      0
    else
      failures.first(30).each { |f| warn f }
      warn "fuzz parity FAILED — #{failures.length} problem(s)"
      1
    end
  end
end

exit FuzzParity.run(ARGV) if $PROGRAM_NAME == __FILE__
