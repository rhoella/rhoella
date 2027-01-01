# frozen_string_literal: true

require "json"
require "spec_helper"
require "timeout"

# Locale-aware Unicode 18.0.0 case mapping (rhoella/rhoella#495,
# rhoella/rhoella#496): Rhoella.case_map over the sealed casing.json
# tables (simple mappings, unconditional and conditional SpecialCasing
# entries, full case folding + Turkic) and the sealed Unicode
# properties (Cased, Case_Ignorable, Soft_Dotted, combining classes).
# The oracle (tools/case_oracle.rb) is replayed here; the ports replay
# the same fixture.
RSpec.describe "Rhoella.case_map" do
  let(:oracle) do
    JSON.parse(File.read(File.expand_path("../testsuite/fuzz/case-oracle.json", __dir__)))
  end

  it "replays the case oracle over the baked Unicode 18.0.0 tables" do
    expect(oracle["unicode_version"]).to eq("18.0.0")
    expect(oracle["cases"].length).to eq(8737)

    oracle["cases"].each_with_index do |row, index|
      locale = row["locale"] == "und" ? nil : row["locale"]
      got = Rhoella.case_map(row["input"].pack("U*"), row["type"], locale: locale).codepoints
      expect(got).to eq(row["output"]),
                       "case #{index} (#{row['locale']} #{row['type']} #{row['input'].inspect})"
    end
  end

  it "maps the full Unicode expansions and the titlecase digraphs" do
    expect(Rhoella.case_map("straße", "upper")).to eq("STRASSE")
    expect(Rhoella.case_map("ß", "title")).to eq("Ss")
    expect(Rhoella.case_map("ﬃle", "title")).to eq("Ffile")
    expect(Rhoella.case_map("ǆungla", "title")).to eq("ǅungla")
    expect(Rhoella.case_map("ǄUNGLA", "title")).to eq("ǅungla")
    expect(Rhoella.case_map("İ", "lower")).to eq("i\u0307")
  end

  it "applies the Greek Final_Sigma rule in its contexts" do
    expect(Rhoella.case_map("ΟΔΟΣ", "lower")).to eq("οδος")
    expect(Rhoella.case_map("Σ", "lower")).to eq("σ")
    expect(Rhoella.case_map("ΑΣΑ", "lower")).to eq("ασα")
    expect(Rhoella.case_map("ΑΣ\u0301Α", "lower")).to eq("ασ\u0301α")
    expect(Rhoella.case_map("ΑΣ\u0301", "lower")).to eq("ας\u0301")
    expect(Rhoella.case_map("ΑΣ", "title")).to eq("Ας")
  end

  it "honours the Turkic and Lithuanian entries through the locale" do
    expect(Rhoella.case_map("İstanbul", "lower", locale: "tr")).to eq("istanbul")
    expect(Rhoella.case_map("istanbul", "upper", locale: "tr")).to eq("İSTANBUL")
    expect(Rhoella.case_map("I", "lower", locale: "az")).to eq("ı")
    expect(Rhoella.case_map("I", "lower", locale: "en")).to eq("i")
    expect(Rhoella.case_map("I\u0307", "lower", locale: "tr")).to eq("i")
    expect(Rhoella.case_map("I\u0300", "lower", locale: "lt")).to eq("i\u0307\u0300")
    expect(Rhoella.case_map("Ì", "lower", locale: "lt")).to eq("i\u0307\u0300")
    expect(Rhoella.case_map("i\u0307", "upper", locale: "lt")).to eq("I")
    expect(Rhoella.case_map("i\u0307\u0300", "upper", locale: "lt")).to eq("I\u0300")
    expect(Rhoella.case_map("I\u0307", "lower", locale: "tr-TR")).to eq("i")
  end

  it "folds with the full case folding and the Turkic override" do
    expect(Rhoella.case_map("Straße", "fold")).to eq("strasse")
    expect(Rhoella.case_map("ẞ", "fold")).to eq("ss")
    expect(Rhoella.case_map("İ", "fold")).to eq("i\u0307")
    expect(Rhoella.case_map("İ", "fold", locale: "tr")).to eq("i")
    expect(Rhoella.case_map("I", "fold")).to eq("i")
    expect(Rhoella.case_map("I", "fold", locale: "tr")).to eq("ı")
  end

  it "titlecases word by word over the engine's word boundaries" do
    expect(Rhoella.case_map("hello world", "title")).to eq("Hello World")
    expect(Rhoella.case_map("HELLO WORLD", "title")).to eq("Hello World")
    expect(Rhoella.case_map("don't STOP", "title")).to eq("Don't Stop")
    expect(Rhoella.case_map("hello world. can't stop", "title")).to eq("Hello World. Can't Stop")
    expect(Rhoella.case_map("3rd of MAY", "title")).to eq("3Rd Of May")
  end

  it "accepts symbols for the type and rejects an unknown type" do
    expect(Rhoella.case_map("abc", :upper)).to eq("ABC")
    expect(Rhoella.case_map("", "upper")).to eq("")
    expect { Rhoella.case_map("x", "swapcase") }.to raise_error(ArgumentError, /unknown case_map type/)
  end

  it "reads the casing tables from the sealed package (Cldr.casing)" do
    expect(Rhoella::Cldr.casing["unicode_version"]).to eq("18.0.0")
    expect(Rhoella::Cldr.casing.dig("simple", "upper", "U+0061")).to eq("U+0041")
  end

  it "runs in a worker Ractor over the shared tables" do
    skip "worker Ractors need Ruby >= 3.1" if RUBY_VERSION < "3.1"

    Rhoella.publish_ractor_state!
    ractor = Ractor.new do
      [Rhoella.case_map("straße", "upper"),
       Rhoella.case_map("İstanbul", "lower", locale: "tr"),
       Rhoella.case_map("hello world", "title")]
    end
    got = Timeout.timeout(60) { defined?(Ractor::Port) ? ractor.value : ractor.take }
    expect(got).to eq(["STRASSE", "istanbul", "Hello World"])
  end
end
