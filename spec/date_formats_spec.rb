# frozen_string_literal: true

require "spec_helper"

# The date/time format patterns: the reference reads the sealed
# date-formats/<locale>.json artifacts (rhoella-cldr v0.2.9) — the
# twelve standard patterns (date/time/datetime × full/long/medium/
# short) and the availableFormats skeleton map. Rhoella owns the
# PATTERNS: a datetime pattern composes date and time through {1}/{0},
# which stay the host's to fill (the number-boundary law's sibling).
RSpec.describe "the date/time format patterns" do
  it "carries the twelve standard patterns" do
    expect(Rhoella::Cldr.date_pattern).to eq("MMMM d, y")
    expect(Rhoella::Cldr.date_pattern(kind: "date", format: "full")).to eq("EEEE, MMMM d, y")
    # CLDR renders the pre-meridiem space as U+202F (narrow no-break).
    expect(Rhoella::Cldr.date_pattern(kind: "time", format: "short")).to eq("h:mm\u202fa")
    expect(Rhoella::Cldr.date_pattern("fr", kind: "time", format: "short")).to eq("HH:mm")
    expect(Rhoella::Cldr.date_pattern("fr", kind: "date", format: "long")).to eq("d MMMM y")
    expect(Rhoella::Cldr.date_pattern("ja", kind: "date", format: "medium")).to eq("y/MM/dd")
    expect(Rhoella::Cldr.date_pattern("de", kind: "time", format: "short")).to eq("HH:mm")
  end

  it "composes datetime patterns through {1}/{0}" do
    # The placeholders stay the host's to fill: {1} is the date, {0} the
    # time — the pattern is composition INSTRUCTIONS, not a render.
    expect(Rhoella::Cldr.date_pattern(kind: "datetime", format: "full")).to eq("{1}, {0}")
    expect(Rhoella::Cldr.date_pattern("de", kind: "datetime", format: "full")).to eq("{1}, {0}")
    expect(Rhoella::Cldr.date_pattern("ja", kind: "datetime", format: "medium")).to eq("{1} {0}")
  end

  it "looks up skeletons" do
    expect(Rhoella::Cldr.date_skeleton("en", "yMd")).to eq("M/d/y")
    expect(Rhoella::Cldr.date_skeleton("fr", "yMd")).to eq("dd/MM/y")
    expect(Rhoella::Cldr.date_skeleton("ja", "yMMMMd")).to eq("y年M月d日")
    expect(Rhoella::Cldr.date_skeleton("ar", "yMMMMd")).to eq("d MMMM y")
  end

  it "treats a missing skeleton as a lookup miss, not an error" do
    expect(Rhoella::Cldr.date_skeleton("en", "no-such-skeleton")).to be_nil
  end

  it "resolves through the subtag ladder like the locale-function law" do
    # en-AU is IN the package (its own artifact); en-XX strips to en.
    expect(Rhoella::Cldr.date_pattern("en-AU")).to eq("d MMMM y")
    expect(Rhoella::Cldr.date_pattern("en-XX")).to eq(Rhoella::Cldr.date_pattern("en"))
    expect(Rhoella::Cldr.date_pattern("no")).to be_nil
    expect(Rhoella::Cldr.date_skeleton("xx", "yMd")).to be_nil
  end

  it "is loud for an unknown kind or width" do
    expect { Rhoella::Cldr.date_pattern(kind: "week") }
      .to raise_error(Rhoella::CldrError, /unknown date kind "week" \(date, time, datetime\)/)
    expect { Rhoella::Cldr.date_pattern(format: "tiny") }
      .to raise_error(Rhoella::CldrError, /unknown date format "tiny" \(full, long, medium, short\)/)
  end
end
