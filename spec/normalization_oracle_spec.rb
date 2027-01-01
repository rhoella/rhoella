# frozen_string_literal: true

require "json"
require "spec_helper"

# The Unicode normalization oracle (rhoella/rhoella#470): the cases from
# tools/normalization_oracle.rb — curated specials (UCD 18.0.0-new
# compatibility entries and combining classes, composition exclusions,
# Hangul, reorderings, compatibility strings) plus a slice of the UCD
# 18.0.0 NormalizationTest.txt — replayed through the reference's
# predefined NFC/NFD/NFKC/NFKD operations, which evaluate the baked
# UCD 18.0.0 tables on every Ractor. The TypeScript and Python legs
# replay the same fixture.
RSpec.describe "Unicode normalization oracle" do
  let(:oracle) do
    JSON.parse(File.read(File.expand_path("../testsuite/fuzz/normalization-oracle.json", __dir__)))
  end

  it "reproduces every case over the baked UCD 18.0.0 tables" do
    expect(oracle["unicode_version"]).to eq("18.0.0")
    expect(oracle["source"]["sha256"]).to eq("25a50d816764b04abfb4a646d3eb2b2a803284c3873d9a06757b94fe4513dde3")
    expect(oracle["cases"].length).to eq(1259)

    oracle["cases"].each_with_index do |row, index|
      input = row["input"].pack("U*")
      %w[nfc nfd nfkc nfkd].each do |key|
        got = Rhoella.transliterate(input, key.upcase).codepoints
        expect(got).to eq(row[key]), "case #{index} (#{row['input'].inspect}) #{key}"
      end
    end
  end

  it "pins the UCD 18.0.0-new compatibility entries and composition exclusions" do
    # U+0558 (new compatibility entry) expands under NFKC/NFKD.
    expect(Rhoella.transliterate("\u0558", "NFKD").codepoints).not_to eq([0x0558])
    # U+0958 (Full_Composition_Exclusion) stays decomposed under NFC.
    expect(Rhoella.transliterate("\u0958", "NFC")).to eq("\u0915\u093C")
    expect(Rhoella.transliterate("\u0915\u093C", "NFC")).to eq("\u0915\u093C")
    # U+212B and U+00C5 both decompose to 0041 030A; only U+00C5 composes.
    expect(Rhoella.transliterate("\u212B", "NFC")).to eq("\u00C5")
    expect(Rhoella.transliterate("A\u030A", "NFC")).to eq("\u00C5")
    expect(Rhoella.transliterate("\u00C5", "NFD")).to eq("A\u030A")
  end
end
