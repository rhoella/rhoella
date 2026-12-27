# frozen_string_literal: true

require "spec_helper"
require "timeout"
require "json"
require "digest"

# The engine from non-main Ractors: the main Ractor publishes the resolved
# data directories and seeds the native core; worker Ractors keep their own
# memo stores, the native extension declares itself Ractor-safe, and the
# reference collation comparator decomposes with a shareable table instead
# of String#unicode_normalize.
RSpec.describe "Rhoella from a non-main Ractor" do
  def ractor_value(probe)
    ractor = Ractor.new(&probe)
    Timeout.timeout(60) do
      defined?(Ractor::Port) ? ractor.value : ractor.take
    end
  end

  before { Rhoella.publish_ractor_state! }

  it "serves the CLDR surfaces in a worker Ractor" do
    probe = proc do
      begin
        symbols = Rhoella.calendar_symbols("en")
        [:ok,
         symbols.nil? ? nil : symbols.keys.first(3),
         Rhoella::Cldr.list(["a", "b"], locale: "en", conj: "and"),
         Rhoella.spellout(3, locale: "en")]
      rescue Exception => e
        [:err, e.class.name, e.message]
      end
    end
    got = ractor_value(probe)
    expect(got[0]).to eq(:ok), got.inspect
    expect(got[1]).to eq(["months", "days", "dayPeriods"])
    expect(got[2]).to eq("a and b")
    expect(got[3]).to eq("three")
  end

  it "serves punctuation, collation and formatting in a worker Ractor" do
    probe = proc do
      begin
        comparison = Rhoella::Native.active? ? Rhoella::Collation.compare("a", "b") : :reference
        [:ok,
         Rhoella::Punctuation.metadata("en")&.dig("scriptCode"),
         comparison,
         Rhoella::Functions::NUMBER.call("1234.5")]
      rescue Exception => e
        [:err, e.class.name, e.message]
      end
    end
    got = ractor_value(probe)
    expect(got[0]).to eq(:ok), got.inspect
    expect(got[1]).to eq("Latn")
    expect(got[2]).to eq(-1) unless got[2] == :reference
    expect(got[3]).to eq("1,234.5")
  end

  it "serves MessageFormat 2 in a worker Ractor (rhoella/rhoella#300)" do
    probe = proc do
      begin
        [:ok,
         Rhoella.mf2_format("Hello { $name }", { "name" => "x" }, locale: "en"),
         Rhoella.mf2_format("{ $n :number }", { "n" => "1234.5" }, locale: "en"),
         Rhoella.mf2_format("{ $name :string }", { "name" => "x" }, locale: "en")]
      rescue Exception => e
        [:err, e.class.name, e.message]
      end
    end
    got = ractor_value(probe)
    expect(got[0]).to eq(:ok), got.inspect
    expect(got[1]).to eq("Hello \u2068x\u2069")
    expect(got[2]).to eq("1,234.5")
    expect(got[3]).to eq("\u2068x\u2069")
  end

  it "serves the reference collation comparator in a worker Ractor (rhoella/rhoella#301)" do
    previous = ENV["RHOELLA_ENGINE"]
    ENV["RHOELLA_ENGINE"] = "ruby"
    expected = [
      Rhoella::Collation.compare("ä", "b", locale: "de"),
      Rhoella::Collation.sort_key("ä", locale: "de").bytesize,
      Rhoella::Collation.search("Strasse", "ss", locale: "de")
    ]
    probe = proc do
      begin
        [:ok,
         Rhoella::Collation.compare("ä", "b", locale: "de"),
         Rhoella::Collation.sort_key("ä", locale: "de").bytesize,
         Rhoella::Collation.search("Strasse", "ss", locale: "de")]
      rescue Exception => e
        [:err, e.class.name, e.message]
      end
    end
    got = ractor_value(probe)
    expect(got[0]).to eq(:ok), got.inspect
    expect(got[1..]).to eq(expected)
  ensure
    ENV["RHOELLA_ENGINE"] = previous
  end

  it "canonically decomposes without String#unicode_normalize (rhoella/rhoella#301)" do
    sample = [0x41, 0xC0, 0xC4, 0x1E69, 0x212B, 0xAC00, 0xAC01, 0xD7A3, 0xFB03, 0x2FA1D, 0xFFFE]
    sample.each do |cp|
      expected = [cp].pack("U").unicode_normalize(:nfd).each_codepoint.to_a
      expect(Rhoella::Collation.decompose_codepoint(cp)).to eq(expected), format("U+%04X", cp)
    end
    # Hangul syllables decompose algorithmically, surrogates to themselves
    expect(Rhoella::Collation.decompose_codepoint(0xAC00)).to eq([0x1100, 0x1161])
    expect(Rhoella::Collation.decompose_codepoint(0xD800)).to eq([0xD800])
    expect(Ractor.shareable?(Rhoella::Collation::NFD_DECOMPOSITIONS)).to be(true)

    probe = proc do
      begin
        [:ok, [0xC0, 0x1E69, 0xAC00, 0xD7A3].map { |cp| Rhoella::Collation.decompose_codepoint(cp) }]
      rescue Exception => e
        [:err, e.class.name, e.message]
      end
    end
    got = ractor_value(probe)
    expect(got[0]).to eq(:ok), got.inspect
    expect(got[1]).to eq([0xC0, 0x1E69, 0xAC00, 0xD7A3].map { |cp|
      [cp].pack("U").unicode_normalize(:nfd).each_codepoint.to_a
    })
  end

  it "matches the main Ractor on every public surface" do
    main = RactorSurfaceProbes.run
    expect(main.values.grep(/\AERR/)).to be_empty
    worker = ractor_value(proc { RactorSurfaceProbes.run })
    expect(worker).to eq(main)
  end

  # Parallel worker Ractors: CRuby 4.0 aborts when a shareable Proc
  # (lambda) is called concurrently (rhoella/rhoella#306, the ruby/ruby
  # #21200 class; Ruby 4.1's per-Ractor GC fixes it). The 0.3.70 workaround
  # — shareable Method builtins instead of shareable lambdas — lets the
  # concurrent example run on every supported Ruby.
  it "serves repeated worker Ractors sequentially" do
    main = RactorSurfaceProbes.run
    3.times do
      worker = ractor_value(proc { RactorSurfaceProbes.run })
      expect(worker).to eq(main)
    end
  end

  # rhoella/rhoella#336: the flake showed two shapes — a worker result
  # differing from main, and a worker result that was nil. The worker
  # also returns a digest of its own result computed INSIDE the Ractor:
  # a matching digest with a differing (or nil) transferred Hash means
  # the values were computed identically and the Ractor return-value
  # transfer changed them (a CRuby defect, not an engine race); a
  # mismatching digest means the worker genuinely computed something
  # different under contention.
  it "runs the surface concurrently in four worker Ractors" do
    main = RactorSurfaceProbes.run
    main_digest = Digest::SHA256.hexdigest(JSON.generate(main))
    workers = Array.new(4) do
      Ractor.new do
        out = RactorSurfaceProbes.run
        [Digest::SHA256.hexdigest(JSON.generate(out)), out]
      end
    end
    results = workers.map { |r| Timeout.timeout(180) { defined?(Ractor::Port) ? r.value : r.take } }
    differing = results.each_with_index.flat_map do |res, i|
      next ["worker #{i} returned #{res.inspect} (expected a [digest, Hash] pair)"] unless res.is_a?(Array) && res.size == 2

      digest, worker = res
      next ["worker #{i} computed a different result: digest #{digest} vs main #{main_digest}"] unless digest == main_digest

      next [] if worker == main
      next ["worker #{i} transfer defect: digest matches but the Hash arrived as #{worker.inspect[0, 200]}"] unless worker.is_a?(Hash)

      (worker.keys | main.keys).reject { |k| worker[k] == main[k] }.map do |k|
        "worker #{i} #{k}: #{worker[k].to_s[0, 300]} (main: #{main[k].to_s[0, 300]})"
      end
    end
    expect(differing).to eq([])
    expect(results.uniq.size).to eq(1)
  end
end
