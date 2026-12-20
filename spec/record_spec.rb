# frozen_string_literal: true

require "json"
require "spec_helper"

# The locale-data surfaces return Rhoella::Record values (rhoella/rhoella#293):
# the structured data readable as attributes instead of hash key access,
# with the Hash interface and sealed frozen-ness kept.
RSpec.describe Rhoella::Record do
  it "exposes a locale record as attributes, nested records too" do
    record = Rhoella.number_format("hi")
    expect(record).to be_a(described_class)
    expect(record.locale).to eq("hi")
    expect(record.default_numbering_system).to eq("latn")
    expect(record.symbols.decimal).to eq(".")
    expect(record.patterns.decimal).to eq("#,##,##0.###")
    expect(record.grouping.primary).to eq(3)
    expect(record.grouping.secondary).to eq(2)
    expect(record.minimum_grouping_digits).to eq(1)
  end

  it "wraps records nested in arrays" do
    matching = Rhoella.language_matching
    expect(matching).to be_a(described_class)
    entry = matching.language_match.first
    expect(entry).to be_a(described_class)
    expect(entry.desired).to eq("nb")
    expect(entry.supported).to eq("no")
    expect(entry.distance).to eq(1)
  end

  it "keeps the Hash interface" do
    record = Rhoella.week_data("en")
    expect(record["region"]).to eq("US")
    expect(record.dig("region")).to eq("US")
    expect(record.keys).to include("region", "first_day", "week_of_preference")
    expect(record.to_h).to eq(record)
    expect(record.fetch("region")).to eq("US")
    expect(record.key?("region")).to be(true)
    expect(JSON.parse(record.to_json)["region"]).to eq("US")
    expect(record == Rhoella.week_data("en")).to be(true)
    expect(record.respond_to?(:region)).to be(true)
    expect(record.respond_to?(:nope)).to be(false)
    expect(record.week_of_preference).to eq(["weekOfDate", "weekOfMonth"])
  end

  it "keeps a sealed record frozen and leaves scalars and scalar arrays untouched" do
    record = Rhoella.week_data("en")
    expect(record).to be_frozen
    expect { record["region"] = "CA" }.to raise_error(FrozenError)
    expect(described_class.wrap("x")).to eq("x")
    expect(described_class.wrap(nil)).to be_nil
    expect(described_class.wrap([1, 2])).to eq([1, 2])
  end

  it "raises NoMethodError for an unknown attribute" do
    expect { Rhoella.week_data("en").nope }.to raise_error(NoMethodError)
  end

  it "keeps Hash-method-name keys reachable through []" do
    record = described_class.new({ "length" => 3, "a" => 1 })
    expect(record["length"]).to eq(3)
    expect(record.a).to eq(1)
    expect(record.length).to eq(2)
  end
end
