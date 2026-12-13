# frozen_string_literal: true

require "json"
require "spec_helper"

# The currency vocabulary: the reference reads the sealed
# currencies/<locale>.json artifacts (rhoella-cldr v0.2.8) — display
# names, the standard and narrow symbols, and the per-plural-category
# amount patterns composed as "{0} <name>". The number itself renders
# in plurimath (rhoella#36): a pattern's {0} is the host's to fill.
RSpec.describe "the currency vocabulary" do
  it "names currencies across locales" do
    expect(Rhoella::Cldr.currency_name("USD")).to eq("US Dollar")
    expect(Rhoella::Cldr.currency_name("USD", "fr")).to eq("dollar des États-Unis")
    expect(Rhoella::Cldr.currency_name("EUR", "de")).to eq("Euro")
    expect(Rhoella::Cldr.currency_name("USD", "ja")).to eq("米ドル")
  end

  it "carries the standard and narrow symbols" do
    expect(Rhoella::Cldr.currency_symbol("USD")).to eq("$")
    expect(Rhoella::Cldr.currency_symbol("USD", "fr")).to eq("$US")
    expect(Rhoella::Cldr.currency_symbol("USD", "fr", form: "narrow")).to eq("$")
    expect(Rhoella::Cldr.currency_symbol("EUR", "de", form: "narrow")).to eq("€")
  end

  it "applies CLDR's symbol fallback laws" do
    # A missing narrow symbol takes the standard one; a currency CLDR
    # ships no symbol for resolves to its ISO code, as ICU does.
    expect(Rhoella::Cldr.currency_symbol("TRY", "fr")).to eq("TRY")
    expect(Rhoella::Cldr.currency_symbol("RUB", "en")).to eq("RUB")
    expect(Rhoella::Cldr.currency_symbol("RUB", "de", form: "narrow")).to eq("₽")
  end

  it "composes the amount pattern for a count through the locale's rules" do
    expect(Rhoella::Cldr.currency_pattern("USD", count: 1)).to eq("{0} US dollar")
    expect(Rhoella::Cldr.currency_pattern("USD", count: 2)).to eq("{0} US dollars")
    expect(Rhoella::Cldr.currency_pattern("USD", count: 1, locale: "fr"))
      .to eq("{0} dollar des États-Unis")
    expect(Rhoella::Cldr.currency_pattern("USD", count: 1, locale: "ja")).to eq("{0} 米ドル")
    expect(Rhoella::Cldr.currency_pattern("USD", count: 0, locale: "ar")).to eq("{0} دولار أمريكي")
    expect(Rhoella::Cldr.currency_pattern("USD", count: :one, locale: "ru"))
      .to eq("{0} доллар США")
  end

  it "resolves through the subtag ladder like the locale-function law" do
    expect(Rhoella::Cldr.currency_name("USD", "en-AU")).to eq(Rhoella::Cldr.currency_name("USD", "en"))
    expect(Rhoella::Cldr.currency_name("USD", "no")).to be_nil
    expect(Rhoella::Cldr.currency_symbol("USD", "xx")).to be_nil
    expect(Rhoella::Cldr.currency_pattern("USD", count: 2, locale: "no")).to be_nil
  end

  it "is loud for an unknown form or category and a currency the package lacks" do
    expect { Rhoella::Cldr.currency_name("ZZZ") }
      .to raise_error(Rhoella::CldrError, /no currency "ZZZ" in the package/)
    expect { Rhoella::Cldr.currency_symbol("USD", form: "wide") }
      .to raise_error(Rhoella::CldrError, /unknown currency form "wide" \(standard, narrow\)/)
    expect { Rhoella::Cldr.currency_pattern("USD", count: "many-ish") }
      .to raise_error(Rhoella::CldrError, /unknown plural category/)
  end
end
