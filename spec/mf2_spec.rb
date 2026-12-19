# frozen_string_literal: true

require "json"
require "spec_helper"

# MessageFormat 2 — the v1 core subset (rhoella/rhoella#269): the oracle
# cases from tools/mf2_oracle.rb must be reproduced exactly — simple
# patterns, escapes, placeholders, the mapped function registry, the
# `.input`/`.local` declarations, the fallbacks and the syntax errors.
RSpec.describe Rhoella::MF2 do
  let(:oracle) do
    JSON.parse(File.read(File.expand_path("../testsuite/fuzz/mf2-oracle.json", __dir__)))
  end

  it "reproduces the oracle cases" do
    oracle["cases"].each do |c|
      if c["error"] == "syntax"
        expect { Rhoella.mf2_format(c["source"], c["params"], locale: c["locale"]) }
          .to raise_error(Rhoella::MF2::SyntaxError), c["name"]
      else
        expect(Rhoella.mf2_format(c["source"], c["params"], locale: c["locale"]))
          .to eq(c["want"]), c["name"]
      end
    end
    expect(oracle["cases"].length).to be >= 60
  end

  it "keeps the Fluent engine untouched" do
    bundle = Rhoella::Bundle.new.add_resource("hello = Hello, { $name }!")
    expect(bundle.format("hello", { "name" => "X" })).to eq("Hello, X!")
  end

  it "accepts a host registry" do
    registry = { "upper" => ->(value, **_options) { value.upcase } }
    expect(Rhoella.mf2_format("{ $x :upper }", { "x" => "abc" }, functions: registry)).to eq("ABC")
  end
end
