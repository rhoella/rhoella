# frozen_string_literal: true

require "spec_helper"
require "timeout"

# The engine from non-main Ractors: the main Ractor publishes the resolved
# data directories and seeds the native core; worker Ractors keep their own
# memo stores, and the native extension declares itself Ractor-safe.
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
        # The reference collation comparator leans on Ruby's pure-Ruby
        # unicode_normalize fallback, whose caches are not Ractor-safe;
        # the native comparator is the worker-safe engine.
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
    expect(got[1]).to eq("Hello x")
    expect(got[2]).to eq("1,234.5")
    expect(got[3]).to eq("x")
  end

  it "raises a named error for the reference collation comparator in a worker (rhoella/rhoella#301)" do
    previous = ENV["RHOELLA_ENGINE"]
    ENV["RHOELLA_ENGINE"] = "ruby"
    probe = proc do
      begin
        Rhoella::Collation.compare("a", "b", locale: "en")
        [:ok]
      rescue Rhoella::Collation::Error => e
        [:error, e.message]
      rescue Exception => e
        [:raised, e.class.name, e.message]
      end
    end
    got = ractor_value(probe)
    expect(got[0]).to eq(:error), got.inspect
    expect(got[1]).to include("non-main Ractor")
    expect(got[1]).to include("native comparator")
  ensure
    ENV["RHOELLA_ENGINE"] = previous
  end
end
