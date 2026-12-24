# frozen_string_literal: true

require "spec_helper"
require "timeout"
require "rbconfig"
require "json"
require "open3"

# rhoella/rhoella#362 — the Context architecture conformance, and the
# fresh-process lazy-load contract (rhoella/rhoella#371, #372, #373):
#   * the public API runs inside Ractor.new with NO setup or publish
#     step, in a FRESH process whose main Ractor never calls a surface —
#     so every constant, digest and data file a worker touches must have
#     been materialized by the load-time publish (Ruby < 3.4 forbids an
#     autoload or require from a non-main Ractor);
#   * the full public-surface probe sweep in that worker equals a main
#     Ractor's run of the same sweep;
#   * main-Ractor context state does not leak into workers;
#   * host configuration (data_path=, Native.set_data_dir) is main-only;
#   * every public operation accepts an explicit `context:` and runs
#     under it without disturbing Context.current.
RSpec.describe "Ractor conformance (rhoella#362)" do
  def root_dir
    File.expand_path("..", __dir__)
  end

  def reference_dir
    File.expand_path("../reference/ruby", __dir__)
  end

  def vendor_cldr
    File.expand_path("../vendor/cldr", __dir__)
  end

  def probes_file
    File.expand_path("support/ractor_probes.rb", __dir__)
  end

  def ractor_value(probe)
    ractor = Ractor.new(&probe)
    Timeout.timeout(60) { defined?(Ractor::Port) ? ractor.value : ractor.take }
  end

  # A fresh process in the pure reference engine: the host only points the
  # loader at its data package. In "worker" mode the main Ractor never
  # calls a surface — a worker runs the full probe sweep; in "main" mode
  # the sweep runs in the main Ractor (the parity baseline).
  def fresh_sweep_script
    <<~'RUBY'
    require "json"
    require "rhoella"

    mode, cldr, probes = ARGV
    Rhoella::Cldr.data_path = cldr
    Rhoella::Collation.data_path = cldr
    require probes

    out = if mode == "worker"
      worker = Ractor.new { RactorSurfaceProbes.run }
      defined?(Ractor::Port) ? worker.value : worker.take
    else
      RactorSurfaceProbes.run
    end
    puts JSON.generate(out)
    RUBY
  end

  def fresh_sweep(mode)
    env = {
      "RHOELLA_ENGINE" => "ruby",
      "RUBYOPT" => nil, "RUBYLIB" => nil,
      "BUNDLE_GEMFILE" => nil, "BUNDLE_BIN_PATH" => nil,
    }
    out, err, status = Open3.capture3(env, RbConfig.ruby, "-I", reference_dir,
                                      "-e", fresh_sweep_script, "--", mode, vendor_cldr, probes_file,
                                      chdir: root_dir)
    expect(status.success?).to be(true), "#{mode} sweep failed: #{err}"
    JSON.parse(out)
  end

  it "runs the full public-surface sweep in a worker of a fresh process whose main Ractor never called a surface" do
    skip "worker Ractors need Ruby >= 3.1 (class/module ivar and ENV access from non-main Ractors)" if RUBY_VERSION < "3.1"

    main = fresh_sweep("main")
    worker = fresh_sweep("worker")

    expect(main.size).to be > 100
    expect(main.values.grep(/\AERR/)).to be_empty
    expect(worker).to eq(main)
  end

  it "the load-time publish materializes every public-API constant (only the CLI stays lazy)" do
    pending = Rhoella.constants.filter_map { |name| Rhoella.autoload?(name) }
    expect(pending - ["rhoella/cli"]).to eq([])
    expect(Rhoella::Collation.autoload?(:NFD_DECOMPOSITIONS)).to be_nil
    expect(defined?(Digest::SHA256)).to be_truthy
    expect(Rhoella::RACTOR_EAGER_CONSTANTS).to include(:Rbnf, :PluralRules, :MF2, :CST, :Record)
  end

  it "refuses host configuration from a worker Ractor and keeps the main Ractor working (rhoella/rhoella#372)" do
    before = Rhoella.spellout(3, locale: "ja")
    core_before = Rhoella::Data.dir(:core)

    got = ractor_value(proc do
      attempt = lambda do |name, call|
        begin
          call.call
          [name, "no error"]
        rescue Ractor::IsolationError => e
          [name, e.message]
        end
      end
      [
        attempt.call(:cldr_data_path, lambda { Rhoella::Cldr.data_path = "/tmp/not-a-package" }),
        attempt.call(:collation_data_path, lambda { Rhoella::Collation.data_path = "/tmp/not-a-package" }),
        attempt.call(:punctuation_data_path, lambda { Rhoella::Punctuation.data_path = "/tmp/not-a-package" }),
        attempt.call(:native_set_data_dir, lambda { Rhoella::Native.set_data_dir("/tmp/not-a-package") }),
      ]
    end)
    got.each { |name, result| expect(result).to match(/main-Ractor configuration/), name.to_s }

    expect(Rhoella::Data.dir(:core)).to eq(core_before)
    expect(Rhoella.spellout(3, locale: "ja")).to eq(before)
  end

  it "runs every public operation under an explicit context, leaving Context.current untouched" do
    previous = ENV["RHOELLA_ENGINE"]
    ENV["RHOELLA_ENGINE"] = "ruby"
    main = Rhoella::Context.current
    before_groups = main.peek([:cldr, :groups])&.keys&.dup
    before_comparators = main.peek([:collation, :comparators])&.keys&.dup
    ctx = Rhoella::Context.new

    expect(Rhoella.spellout(3, locale: "ja", context: ctx)).to eq("三")
    expect(ctx.peek([:cldr, :groups])).to have_key(["ja", "SpelloutRules"])
    expect(Rhoella::Collation.compare("ä", "b", locale: "de", context: ctx)).to eq(-1)
    expect(ctx.peek([:collation, :comparators])).to have_key("de")
    expect(Rhoella::Collation.sort_key("ä", locale: "de", context: ctx)).to be_a(String)
    expect(Rhoella::Collation.search("Strasse", "ss", locale: "de", context: ctx)).to eq([4, 6])
    expect(Rhoella::Collation.for_locale("de", context: ctx)).to be_a(Rhoella::Collation::Comparator)

    expect(Rhoella::Punctuation.metadata("en", context: ctx)["scriptCode"]).to eq("Latn")
    expect(Rhoella::Punctuation.resolve("de", context: ctx)).to eq("deu-Latn")
    expect(Rhoella::Punctuation.variants("de", context: ctx)).to be_an(Array)
    expect(Rhoella::Punctuation.locales(context: ctx)).to include("deu-Latn")
    expect(Rhoella::Punctuation.profile("de", context: ctx)).to be_a(Hash)

    expect(Rhoella::Context.current).to equal(main)
    expect(main.peek([:cldr, :groups])&.keys).to eq(before_groups)
    expect(main.peek([:collation, :comparators])&.keys).to eq(before_comparators)
  ensure
    ENV["RHOELLA_ENGINE"] = previous
  end

  it "Context.with swaps the current context for the block and restores it afterwards" do
    main = Rhoella::Context.current
    ctx = Rhoella::Context.new

    inside = Rhoella::Context.with(ctx) { Rhoella::Context.current }
    expect(inside).to equal(ctx)
    expect(Rhoella::Context.current).to equal(main)

    # nil is a no-op
    expect(Rhoella::Context.with(nil) { Rhoella::Context.current }).to equal(main)

    # a non-local return from the block still restores the previous context
    def self.returning_from_with(ctx)
      Rhoella::Context.with(ctx) { return Rhoella::Context.current }
    end
    expect(returning_from_with(ctx)).to equal(ctx)
    expect(Rhoella::Context.current).to equal(main)

    # nested: the inner context wins inside, the outer one is restored
    other = Rhoella::Context.new
    nested = Rhoella::Context.with(ctx) do
      Rhoella::Context.with(other) { Rhoella::Context.current }
    end
    expect(nested).to equal(other)
    expect(Rhoella::Context.current).to equal(main)
  end

  it "a worker Ractor's default context is its own, even when the main has warmed its context" do
    previous = ENV["RHOELLA_ENGINE"]
    ENV["RHOELLA_ENGINE"] = "ruby"
    ctx = Rhoella::Context.new
    Rhoella.spellout(3, locale: "ja", context: ctx)

    got = ractor_value(proc do
      before = Rhoella::Context.current.peek([:cldr, :groups])&.keys
      Rhoella.spellout(3, locale: "ja")
      [before, Rhoella::Context.current.peek([:cldr, :groups]).keys]
    end)
    expect(got).to eq([nil, [["ja", "SpelloutRules"]]])
  ensure
    ENV["RHOELLA_ENGINE"] = previous
  end
end
