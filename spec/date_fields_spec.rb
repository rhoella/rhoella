# frozen_string_literal: true

require "spec_helper"

# The relative-date vocabulary: the reference reads the sealed
# date-fields/<locale>.json artifacts (rhoella-cldr v0.2.10) — field
# display names, the exact relatives, and the future/past relative-time
# patterns. Rhoella owns the PATTERNS: a relative-time pattern's {0}
# stays the host's to fill (the number-boundary law's sibling).
RSpec.describe "the relative-date vocabulary" do
  it "names the fields across locales" do
    expect(Rhoella::Cldr.date_field_name("day")).to eq("day")
    expect(Rhoella::Cldr.date_field_name("day", "fr")).to eq("jour")
    expect(Rhoella::Cldr.date_field_name("month", "ja")).to eq("月")
  end

  it "carries the exact relatives, locale-extensive" do
    expect(Rhoella::Cldr.relative_date("day", 0)).to eq("today")
    expect(Rhoella::Cldr.relative_date("day", -1)).to eq("yesterday")
    expect(Rhoella::Cldr.relative_date("day", 1)).to eq("tomorrow")
    # fr reaches ±2 where en stops at ±1.
    expect(Rhoella::Cldr.relative_date("day", -2, "fr")).to eq("avant-hier")
    expect(Rhoella::Cldr.relative_date("day", 2, "fr")).to eq("après-demain")
    expect(Rhoella::Cldr.relative_date("day", -2)).to be_nil
  end

  it "composes the relative-time pattern for a count through the locale's rules" do
    expect(Rhoella::Cldr.relative_time_pattern("day", count: 1)).to eq("in {0} day")
    expect(Rhoella::Cldr.relative_time_pattern("day", count: 2)).to eq("in {0} days")
    expect(Rhoella::Cldr.relative_time_pattern("day", count: 2, direction: :past))
      .to eq("{0} days ago")
    expect(Rhoella::Cldr.relative_time_pattern("day", count: 2, locale: "fr", direction: :past))
      .to eq("il y a {0} jours")
    expect(Rhoella::Cldr.relative_time_pattern("week", count: 1, locale: "ja"))
      .to eq("{0} 週間後")
  end

  it "resolves through the subtag ladder and treats misses as lookups" do
    expect(Rhoella::Cldr.date_field_name("day", "en-AU")).to eq(Rhoella::Cldr.date_field_name("day", "en"))
    expect(Rhoella::Cldr.date_field_name("day", "no")).to be_nil
    expect(Rhoella::Cldr.relative_date("day", 0, "no")).to be_nil
    expect(Rhoella::Cldr.relative_time_pattern("day", count: 1, locale: "xx")).to be_nil
  end

  it "is loud for an unknown field, category or direction" do
    expect { Rhoella::Cldr.date_field_name("decade") }
      .to raise_error(Rhoella::CldrError, /unknown date field "decade"/)
    expect { Rhoella::Cldr.relative_time_pattern("day", count: "many-ish") }
      .to raise_error(Rhoella::CldrError, /unknown plural category/)
    expect { Rhoella::Cldr.relative_time_pattern("day", count: 1, direction: :now) }
      .to raise_error(Rhoella::CldrError, /unknown relative direction "now" \(future, past\)/)
  end

  it "is loud for a field that carries no relative-time patterns at all" do
    # weekday is name-only in CLDR: the reference treats the missing
    # table as an empty lookup — one loud message, never silently nil.
    expect { Rhoella::Cldr.relative_time_pattern("weekday", count: 1) }
      .to raise_error(Rhoella::CldrError, /no "one" future pattern for field "weekday"/)
  end
end
