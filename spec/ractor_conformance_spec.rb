# frozen_string_literal: true

require "spec_helper"
require "timeout"
require "rbconfig"
require "json"
require "open3"

# rhoella/rhoella#362 — the Context architecture conformance:
#   * the public API runs inside Ractor.new with NO setup or publish
#     step (the library publishes its read-only Data at load and at
#     every data_path=), in a fresh process;
#   * main-Ractor context state does not leak into workers;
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

  def ractor_value(probe)
    ractor = Ractor.new(&probe)
    Timeout.timeout(60) { defined?(Ractor::Port) ? ractor.value : ractor.take }
  end

  it "runs the public API inside Ractor.new in a fresh process with no setup or publish step" do
    script = <<~'RUBY'
      require "json"
      require "rhoella"

      # The host only points the loader at its data package. No
      # publish_ractor_state! call anywhere.
      cldr = ARGV[0]
      Rhoella::Cldr.data_path = cldr
      Rhoella::Collation.data_path = cldr

      # The main Ractor compiles its own context state first.
      main = Rhoella.spellout(3, locale: "ja")

      worker = Ractor.new do
        untouched = Rhoella::Context.current.peek([:cldr, :groups]).nil?
        [untouched,
         Rhoella.spellout(3, locale: "ja"),
         Rhoella.display_name("de", locale: "en"),
         Rhoella::Collation.compare("ä", "b", locale: "de"),
         Rhoella::Punctuation.metadata("en")["scriptCode"],
         Rhoella.format("Hi { $name }!", { "name" => "x" }, {})]
      end
      got = defined?(Ractor::Port) ? worker.value : worker.take
      puts JSON.generate("main" => main, "worker" => got)
    RUBY
    env = {
      "RHOELLA_ENGINE" => "ruby",
      "RUBYOPT" => nil, "RUBYLIB" => nil,
      "BUNDLE_GEMFILE" => nil, "BUNDLE_BIN_PATH" => nil,
    }
    out, err, status = Open3.capture3(env, RbConfig.ruby, "-I", reference_dir,
                                      "-e", script, "--", vendor_cldr, chdir: root_dir)
    expect(status.success?).to be(true), err
    got = JSON.parse(out)
    expect(got["main"]).to eq("三")
    expect(got["worker"]).to eq([
      true, "三", "German", -1, "Latn", "Hi x!",
    ])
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
