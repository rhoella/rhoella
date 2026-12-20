# frozen_string_literal: true

require "json"
require "spec_helper"

# Runtime collation options and collation search (rhoella/rhoella#270):
# the ICU-gated oracle replayed on the active engine (the Ruby
# reference, or the native binding under RHOELLA_ENGINE=rust).
RSpec.describe "the collation runtime options" do
  let(:oracle) do
    JSON.parse(File.read(File.expand_path("../testsuite/fuzz/collation-options-oracle.json", __dir__)))
  end

  def options_for(json)
    out = {}
    out[:strength] = json["strength"].to_sym if json["strength"]
    out[:case_first] = json["case_first"] if json["case_first"]
    out[:case_level] = json["case_level"] if json.key?("case_level")
    out[:numeric] = json["numeric"] if json.key?("numeric")
    out[:ignore_punctuation] = json["ignore_punctuation"] if json.key?("ignore_punctuation")
    out
  end

  def sign(value)
    value.negative? ? "-" : value.positive? ? "+" : "0"
  end

  it "reproduces the oracle signs and the optioned sort-key order" do
    locale = oracle["locale"]
    strings = oracle["strings"]
    n = strings.length
    oracle["cases"].each do |c|
      opts = options_for(c["options"])
      signs = c["signs"]
      idx = 0
      (0...n).each do |i|
        ((i + 1)...n).each do |j|
          want = signs[idx]
          got = Rhoella::Collation.compare(strings[i], strings[j], locale: locale, **opts)
          expect(sign(got)).to eq(want), "#{c['name']}: #{strings[i].inspect} vs #{strings[j].inspect}"
          ka = Rhoella::Collation.sort_key(strings[i], locale: locale, **opts)
          kb = Rhoella::Collation.sort_key(strings[j], locale: locale, **opts)
          expect(sign(ka <=> kb)).to eq(want),
                                     "#{c['name']}: key order #{strings[i].inspect} vs #{strings[j].inspect}"
          idx += 1
        end
      end
    end
  end

  it "reproduces the search vectors" do
    oracle["search"].each do |c|
      got = Rhoella::Collation.search(c["haystack"], c["needle"], locale: oracle["locale"],
                                                                  **options_for(c["options"]))
      expect(got).to eq(c["want"]), c["name"]
    end
  end

  it "rejects unknown options" do
    expect { Rhoella::Collation.compare("a", "b", locale: "en", strength: :bogus) }
      .to raise_error(Rhoella::Collation::Error)
    expect { Rhoella::Collation.compare("a", "b", locale: "en", bogus: true) }
      .to raise_error(Rhoella::Collation::Error)
    expect { Rhoella::Collation.compare("a", "b", locale: "en", case_first: "sideways") }
      .to raise_error(Rhoella::Collation::Error)
  end
end
