# frozen_string_literal: true

require "json"
require "spec_helper"

# The RBNF discovery surface: the reference lists what a locale's baked
# rules carry — the public rulesets (the single-% entries of the baked
# groups, prefix stripped; the names spellout/ordinal accept) and the
# roles map (the bake's citation cardinal/ordinal per locale). Private
# %% rulesets stay out of the table. The 14,920-case oracle the ports
# consume is generated from this surface (tools/rbnf_oracle.rb).
RSpec.describe "the RBNF ruleset discovery surface" do
  it "lists the public rulesets in resolution order" do
    expect(Rhoella::Cldr.rbnf_rulesets("en")["rulesets"]).to eq(
      %w[digits-ordinal spellout-numbering-year spellout-numbering
         spellout-numbering-verbose spellout-cardinal spellout-cardinal-verbose
         spellout-ordinal spellout-ordinal-verbose]
    )
    expect(Rhoella::Cldr.rbnf_rulesets("de")["rulesets"].length).to eq(50)
    expect(Rhoella::Cldr.rbnf_rulesets("de")["rulesets"])
      .to include("spellout-cardinal-feminine", "spellout-cardinal-neuter",
                  "spellout-ordinal-feminine-accusative-definite")
  end

  it "keeps private %% rulesets out of the table" do
    # The resolution still reaches them by bare name (both prefixes
    # strip), but they are mid-word glue: direct entry renders nonsense
    # — advertising them as entry points would endorse that.
    expect(Rhoella::Cldr.rbnf_rulesets("en")["rulesets"]).not_to include("and", "commas", "2d-year")
    expect(Rhoella.spellout(42, ruleset: "and")).to eq("' and forty-two")
  end

  it "carries the roles map as bare names, null where CLDR has none" do
    expect(Rhoella::Cldr.rbnf_rulesets("de")["roles"]).to eq(
      "cardinal" => "spellout-cardinal-masculine", "ordinal" => "spellout-ordinal"
    )
    expect(Rhoella::Cldr.rbnf_rulesets("ru")["roles"]).to eq(
      "cardinal" => "spellout-cardinal-masculine", "ordinal" => "spellout-ordinal-masculine"
    )
    expect(Rhoella::Cldr.rbnf_rulesets("da")["roles"])
      .to eq("cardinal" => "spellout-cardinal-neuter", "ordinal" => nil)
  end

  it "resolves through the subtag ladder like the rbnf family" do
    expect(Rhoella::Cldr.rbnf_rulesets("de-AT")["roles"])
      .to eq(Rhoella::Cldr.rbnf_rulesets("de")["roles"])
  end

  it "renders every public ruleset the table lists" do
    # The evaluator's documented subset covers every public ruleset the
    # package carries — the oracle records no unsupported row.
    locales = JSON.parse(File.read(File.expand_path("../vendor/cldr/manifest.json", __dir__)))
                  .fetch("artifacts").keys
                  .grep(/\Arbnf\/(.+)\.json\z/) { Regexp.last_match(1) }
    count = 0
    locales.each do |locale|
      Rhoella::Cldr.rbnf_rulesets(locale)["rulesets"].each do |ruleset|
        number = ruleset.include?("ordinal") ? 3 : 42
        surface = ruleset.include?("ordinal") ? :ordinal : :spellout
        expect(Rhoella.public_send(surface, number, locale: locale, ruleset: ruleset))
          .to be_a(String), "#{surface} #{locale}/#{ruleset}"
        count += 1
      end
    end
    expect(count).to be > 1_300
  end

  it "is loud for a locale the package lacks" do
    expect { Rhoella::Cldr.rbnf_rulesets("xx") }
      .to raise_error(Rhoella::CldrError, /no baked rbnf data for locale "xx"/)
    expect { Rhoella.rbnf_rulesets("xx") }
      .to raise_error(Rhoella::CldrError, /no baked rbnf data for locale "xx"/)
  end

  it "spells fractions through the fraction rules (rhoella#170)" do
    expect(Rhoella.spellout(1.5)).to eq("one point five")
    expect(Rhoella.ordinal(1.5)).to eq("1.5")
    expect(Rhoella.spellout(0.5, locale: "uk")).to eq("пʼять десятих")
    expect(Rhoella.spellout(3.5, locale: "ja")).to eq("三・五")
    expect(Rhoella.spellout("123.456", locale: "en"))
      .to eq("one hundred twenty-three point four five six")
    expect { Rhoella.spellout(1.5, ruleset: "spellout-numbering") }
      .to raise_error(Rhoella::Rbnf::UnsupportedRuleError,
                      "no fraction rule for 1.5 in %spellout-numbering (x.x, 0.x or x.0)")
  end
end
