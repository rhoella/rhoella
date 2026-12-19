# frozen_string_literal: true

require "spec_helper"

# The numbers families (rhoella/rhoella#254, #260, #262): the compact
# decimal patterns, the currency spacing rules and the per-numbering-
# system symbol records.
RSpec.describe "the numbers families" do
  describe "compact_decimal_formats / compact_decimal_pattern" do
    it "returns the short/long magnitude maps and looks up one pattern" do
      formats = Rhoella.compact_decimal_formats("en")
      expect(formats["short"]["1000"]).to include("one" => "0K", "other" => "0K")
      expect(formats["long"]["1000"]["other"]).to eq("0 thousand")
      expect(Rhoella.compact_decimal_pattern("en", 1000)).to eq("0K")
      expect(Rhoella.compact_decimal_pattern("en", "1000000", count: "other", style: "long"))
        .to eq("0 million")
      expect(Rhoella.compact_decimal_pattern("en", "1000", count: "one")).to eq("0K")
      expect(Rhoella.compact_decimal_pattern("en", "1000", count: "few")).to eq("0K")
      expect(Rhoella.compact_decimal_pattern("fr", "1000", count: "1", style: "long"))
        .to eq("mille")
      expect(Rhoella.compact_decimal_pattern("fr", "1000", count: "one", style: "long"))
        .to eq("0 millier")
      expect(Rhoella.compact_decimal_pattern("en", "1000", style: "medium")).to be_nil
      expect(Rhoella.compact_decimal_pattern("en", "100", style: "short")).to be_nil
      expect(Rhoella.compact_decimal_pattern("xx", "1000")).to be_nil
      expect(Rhoella.compact_decimal_formats("xx")).to be_nil
      expect(Rhoella.compact_decimal_formats("fr-FR")).to eq(Rhoella.compact_decimal_formats("fr"))
    end
  end

  describe "currency_spacing" do
    it "returns the per-locale currencySpacing record" do
      spacing = Rhoella.currency_spacing("en")
      expect(spacing["before_currency"]).to include(
        "currency_match" => "[[:^S:]&[:^Z:]]",
        "surrounding_match" => "[:digit:]",
        "insert_between" => " "
      )
      expect(spacing.keys).to include("before_currency", "after_currency")
      expect(Rhoella.currency_spacing("fr-FR")).to eq(Rhoella.currency_spacing("fr"))
      expect(Rhoella.currency_spacing("xx")).to be_nil
    end
  end

  describe "number_symbols_for" do
    it "returns the per-numbering-system symbol record" do
      latn = Rhoella.number_symbols_for("en")
      expect(latn["symbols"]).to eq("decimal" => ".", "group" => ",", "plusSign" => "+",
                                     "minusSign" => "-", "percentSign" => "%")
      expect(latn["decimal_pattern"]).to eq("#,##0.###")
      expect(latn["percent_pattern"]).to eq("#,##0%")
      expect(latn["currency_pattern"]).to eq("¤#,##0.00")
      expect(Rhoella.number_symbols_for("ar", "arab")["symbols"]["decimal"]).to eq("٫")
      expect(Rhoella.number_symbols_for("ar", "latn")["symbols"]["decimal"]).to eq(".")
      expect(Rhoella.number_symbols_for("hi", "deva")["decimal_pattern"]).to eq("#,##,##0.###")
      expect(Rhoella.number_symbols_for("zh", "hanidec")).not_to be_nil
      expect(Rhoella.number_symbols_for("en", "arab")).to be_nil
      expect(Rhoella.number_symbols_for("xx")).to be_nil
    end
  end

  it "returns frozen data (the package is sealed)" do
    expect(Rhoella.compact_decimal_formats("en")).to be_frozen
    expect(Rhoella.currency_spacing("en")).to be_frozen
  end
end
