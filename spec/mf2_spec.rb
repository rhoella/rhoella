# frozen_string_literal: true

require "json"
require "spec_helper"

# MessageFormat 2 — the full contract (rhoella/rhoella#269, #405): the
# oracle cases from tools/mf2_oracle.rb must be reproduced exactly —
# patterns, literals, expressions, the default function registry,
# declarations, `.match` selection, markup, attributes, u: options, the
# Default Bidi Strategy, the fallbacks, the emitted errors, the
# structured parts and the data-model and syntax errors.
RSpec.describe Rhoella::MF2 do
  let(:oracle) do
    JSON.parse(File.read(File.expand_path("../testsuite/fuzz/mf2-oracle.json", __dir__)))
  end

  it "reproduces the oracle cases" do
    oracle["cases"].each do |c|
      isolation = (c["bidi_isolation"] || "none").to_sym
      if c["error"] == "syntax"
        expect do
          Rhoella.mf2_format(c["source"], c["params"], locale: c["locale"], bidi_isolation: isolation)
        end.to raise_error(Rhoella::MF2::SyntaxError), c["name"]
      elsif c["error"] == "data-model"
        raised = nil
        begin
          Rhoella.mf2_format(c["source"], c["params"], locale: c["locale"], bidi_isolation: isolation)
        rescue Rhoella::MF2::DataModelError => e
          raised = e
        end
        expect(raised).not_to be_nil, c["name"]
        expect(raised.type).to eq(c["error_type"]), c["name"]
      else
        errors = []
        out = Rhoella.mf2_format(c["source"], c["params"], locale: c["locale"], errors: errors,
                                                                        bidi_isolation: isolation)
        expect(out).to eq(c["want"]), c["name"]
        expect(errors.map(&:type)).to eq(c["errors"] || []), c["name"]
        if c["parts"]
          part_errors = []
          parts = Rhoella.mf2_format_parts(c["source"], c["params"], locale: c["locale"],
                                                                      errors: part_errors,
                                                                      bidi_isolation: isolation)
          expect(parts).to eq(c["parts"]), "#{c['name']} parts"
          expect(part_errors.map(&:type)).to eq(c["errors"] || []), "#{c['name']} part errors"
        end
      end
    end
    expect(oracle["cases"].length).to be >= 150
  end

  it "defaults to the Default Bidi Strategy" do
    expect(Rhoella.mf2_format("hello {world}")).to eq("hello \u2068world\u2069")
    expect(Rhoella.mf2_format("hello {world}", bidi_isolation: :none)).to eq("hello world")
    expect(Rhoella.mf2_format("{1 :number}", locale: "ar")).to eq("\u20661\u2069")
  end

  it "returns the structured parts" do
    parts = Rhoella.mf2_format_parts("hello {world :string u:dir=ltr u:id=foo}",
                                     bidi_isolation: :default)
    expect(parts).to eq([
                          { "type" => "text", "value" => "hello " },
                          { "type" => "bidiIsolation", "value" => "\u2066" },
                          { "type" => "string", "value" => "world", "locale" => "en-US", "dir" => "ltr",
                            "id" => "foo" },
                          { "type" => "bidiIsolation", "value" => "\u2069" }
                        ])
  end

  it "keeps the Fluent engine untouched" do
    bundle = Rhoella::Bundle.new.add_resource("hello = Hello, { $name }!")
    expect(bundle.format("hello", { "name" => "X" })).to eq("Hello, X!")
  end

  it "accepts a host registry" do
    registry = { "upper" => ->(value, **_options) { value.upcase } }
    expect(Rhoella.mf2_format("{ $x :upper }", { "x" => "abc" }, functions: registry,
                              bidi_isolation: :none)).to eq("ABC")
  end

  it "merges a host registry over the default functions" do
    registry = { "upper" => ->(value, **_options) { value.upcase } }
    expect(Rhoella.mf2_format("{ $x :upper } { $n :number }", { "x" => "a", "n" => "1234.5" },
                              functions: registry, bidi_isolation: :none)).to eq("A 1,234.5")
  end

  it "accepts a resolved-value handler object" do
    handler = Struct.new(:tag) do
      def resolve(operand, _options, ctx)
        Rhoella::MF2::StringValue.new("#{tag}:#{operand.value}", locale: ctx.locale)
      end
    end.new("X")
    expect(Rhoella.mf2_format("{ world :wrap }", {}, functions: { "wrap" => handler },
                              bidi_isolation: :none)).to eq("X:world")
  end

  it "selects a variant on a plural category" do
    msg = ".input {$n :number} .match $n one {{one}} few {{few}} * {{other}}"
    expect(Rhoella.mf2_format(msg, { "n" => 1 })).to eq("one")
    expect(Rhoella.mf2_format(msg, { "n" => 2 })).to eq("other")
    expect(Rhoella.mf2_format(msg, { "n" => 1.5 })).to eq("other")
  end

  it "reports the recoverable errors it emits" do
    errors = []
    expect(Rhoella.mf2_format("{$x :number}", {}, errors: errors, bidi_isolation: :none)).to eq("{$x}")
    expect(errors.map(&:type)).to eq(%w[unresolved-variable bad-operand])
  end

  it "raises DataModelError with its type for an invalid message" do
    expect { Rhoella.mf2_format(".input {$x :number} .match $x 1 {{a}}") }
      .to raise_error(Rhoella::MF2::DataModelError) { |e| expect(e.type).to eq("missing-fallback-variant") }
  end
end
