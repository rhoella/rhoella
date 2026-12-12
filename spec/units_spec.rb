# frozen_string_literal: true

require "spec_helper"

# The unit vocabulary (the units-domain model): the reference reads the
# sealed units/<locale>.json artifacts — display names, per-count
# patterns (the count derives the plural category through the package's
# rules) and the compound patterns. The number itself renders in
# plurimath (rhoella#36): a pattern's {0} is the host's to fill.
RSpec.describe "the unit vocabulary" do
  it "names units across locales and forms" do
    expect(Rhoella::Cldr.unit_name("length-kilometer")).to eq("kilometers")
    expect(Rhoella::Cldr.unit_name("length-kilometer", form: "short")).to eq("km")
    expect(Rhoella::Cldr.unit_name("length-kilometer", "fr", form: "short")).to eq("km")
    expect(Rhoella::Cldr.unit_name("length-kilometer", "de")).to eq("Kilometer")
    expect(Rhoella::Cldr.unit_name("length-kilometer", "be")).to eq("кіламетры")
  end

  it "renders the pattern for a count through the locale's rules" do
    expect(Rhoella::Cldr.unit_pattern("length-kilometer", count: "1")).to eq("{0} kilometer")
    expect(Rhoella::Cldr.unit_pattern("length-kilometer", count: "2")).to eq("{0} kilometers")
    expect(Rhoella::Cldr.unit_pattern("length-kilometer", count: 2.5)).to eq("{0} kilometers")
    expect(Rhoella::Cldr.unit_pattern("length-kilometer", count: "21", locale: "be"))
      .to eq("{0} кіламетр")
    expect(Rhoella::Cldr.unit_pattern("length-kilometer", count: :many, locale: "be"))
      .to eq("{0} кіламетраў")
    expect(Rhoella::Cldr.unit_pattern("length-kilometer", count: "1", locale: "ja"))
      .to eq("{0} キロメートル")
  end

  it "renders the compound patterns" do
    expect(Rhoella::Cldr.unit_compound_pattern(:per)).to eq("{0} per {1}")
    expect(Rhoella::Cldr.unit_compound_pattern(:per, locale: "fr")).to eq("{0} par {1}")
    expect(Rhoella::Cldr.unit_compound_pattern("times", form: "short")).to eq("{0}⋅{1}")
    expect(Rhoella::Cldr.unit_compound_pattern("power2", count: "1")).to eq("square {0}")
    expect(Rhoella::Cldr.unit_compound_pattern("power3", form: "short")).to eq("{0}³")
    expect(Rhoella::Cldr.unit_compound_pattern("power2", count: "1", form: "short")).to eq("{0}²")
  end

  it "falls back through the subtag ladder for locales" do
    expect(Rhoella::Cldr.unit_name("length-kilometer", "xx")).to be_nil
    expect(Rhoella::Cldr.unit_pattern("length-kilometer", count: "1", locale: "xx")).to be_nil
    expect(Rhoella::Cldr.unit_compound_pattern(:per, locale: "xx")).to be_nil
    # The package carries nb; `no` resolves to nothing (the nil law).
    expect(Rhoella::Cldr.unit_name("length-kilometer", "no")).to be_nil
  end

  it "raises loudly for unknown units, forms, compounds and categories" do
    expect { Rhoella::Cldr.unit_name("no-such-unit") }
      .to raise_error(Rhoella::CldrError, /no unit "no-such-unit"/)
    expect { Rhoella::Cldr.unit_name("length-kilometer", form: "wide") }
      .to raise_error(Rhoella::CldrError, /unknown unit form "wide"/)
    expect { Rhoella::Cldr.unit_compound_pattern(:acre) }
      .to raise_error(Rhoella::CldrError, /unknown unit compound :acre/)
    expect { Rhoella::Cldr.unit_pattern("length-kilometer", count: :manyish) }
      .to raise_error(Rhoella::CldrError, /unknown plural category :manyish/)
    expect { Rhoella::Cldr.unit_compound_pattern(:per, count: "1") }
      .to raise_error(Rhoella::CldrError, /takes no count/)
  end
end
