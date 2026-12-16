# frozen_string_literal: true

require "spec_helper"

# The currency fraction metadata (rhoella/rhoella#193): the resolved
# per-currency fraction record — digits, rounding, cash_digits,
# cash_rounding — with TR35's defaults applied.
RSpec.describe "the currency fraction metadata" do
  describe "currency_fraction" do
    it "resolves the listed codes' fraction records" do
      expect(Rhoella.currency_fraction("JPY")).to eq(
        "digits" => 0, "rounding" => 0, "cash_digits" => 0, "cash_rounding" => 0
      )
      expect(Rhoella.currency_fraction("BHD")).to eq(
        "digits" => 3, "rounding" => 0, "cash_digits" => 3, "cash_rounding" => 0
      )
      expect(Rhoella.currency_fraction("CLF")).to eq(
        "digits" => 4, "rounding" => 0, "cash_digits" => 4, "cash_rounding" => 0
      )
      expect(Rhoella.currency_fraction("CAD")).to eq(
        "digits" => 2, "rounding" => 0, "cash_digits" => 2, "cash_rounding" => 5
      )
      expect(Rhoella.currency_fraction("DKK")).to eq(
        "digits" => 2, "rounding" => 0, "cash_digits" => 2, "cash_rounding" => 50
      )
      expect(Rhoella.currency_fraction("MRU")).to eq(
        "digits" => 2, "rounding" => 0, "cash_digits" => 2, "cash_rounding" => 20
      )
      expect(Rhoella.currency_fraction("HUF")).to eq(
        "digits" => 0, "rounding" => 0, "cash_digits" => 0, "cash_rounding" => 5
      )
      expect(Rhoella.currency_fraction("AMD")).to eq(
        "digits" => 2, "rounding" => 0, "cash_digits" => 0, "cash_rounding" => 0
      )
    end

    it "falls to the default record for codes the table does not list" do
      default = {
        "digits" => 2, "rounding" => 0, "cash_digits" => 2, "cash_rounding" => 0
      }
      %w[USD EUR GBP USN ZZZ DEFAULT usd].each do |code|
        expect(Rhoella.currency_fraction(code)).to eq(default), code
      end
    end

    it "returns frozen data (the package is sealed)" do
      expect(Rhoella.currency_fraction("JPY")).to be_frozen
      expect { Rhoella.currency_fraction("JPY")["digits"] = 2 }
        .to raise_error(FrozenError)
    end
  end
end
