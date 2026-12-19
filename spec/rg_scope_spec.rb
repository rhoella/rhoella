# frozen_string_literal: true

require "spec_helper"

# The rgScope supplemental (rhoella/rhoella#261): the CLDR repository's
# supplemental rgScope.xml — an XML-only supplemental, not in cldr-json.
RSpec.describe "rg_scope" do
  it "returns the ordered rgPath declarations" do
    paths = Rhoella.rg_scope
    expect(paths.length).to eq(16)
    expect(paths.first).to eq(
      "//supplementalData/currencyData/fractions/info[@iso4217='#'][@digits='*']" \
      "[@rounding='*'][@cashDigits='*'][@cashRounding='*']"
    )
    expect(paths).to include("//supplementalData/weekData/firstDay[@day='*'][@territories='#']")
    expect(paths).to include(
      "//supplementalData/calendarPreferenceData/calendarPreference[@territories='#'][@ordering='*']"
    )
    expect(paths).to be_frozen
  end
end
