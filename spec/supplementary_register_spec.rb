# frozen_string_literal: true

require "json"
require "spec_helper"

# The CLDR supplementary register (rhoella/rhoella#495, rhoella/rhoella#498):
# script_metadata, territory_info, primary_zone, calendar_data,
# code_mappings, language_group and language_groups over the six sealed
# CLDR 49.1 supplement artifacts (rhoella-cldr 0.2.58). The oracle
# (tools/register_oracle.rb) is replayed here; the ports replay the same
# fixture.
RSpec.describe "CLDR supplementary register" do
  let(:oracle) do
    JSON.parse(File.read(File.expand_path("../testsuite/fuzz/supplementary-register-oracle.json", __dir__)))
  end

  def plain(value)
    value.nil? ? nil : JSON.parse(JSON.generate(value))
  end

  it "replays the supplementary-register oracle" do
    expect(oracle["cases"].length).to eq(1496)
    expect(oracle["cldr_release"]).to eq("49.1.0")

    oracle["cases"].each_with_index do |row, index|
      got = plain(Rhoella.public_send(row["surface"], row["arg"]))
      expect(got).to eq(row["want"]), "case #{index} (#{row['surface']} #{row['arg'].inspect})"
    end
  end

  it "reads the script metadata record (Latn, Arab) and nil for an unknown code" do
    latn = Rhoella.script_metadata("Latn")
    expect(latn).to be_a(Rhoella::Record)
    expect(latn.rtl).to eq("NO")
    expect(latn.has_case).to eq("YES")
    expect(latn.sample_char).to eq("L")
    expect(latn.shaping_req).to eq("MIN")
    expect(latn.rank).to eq(2)
    expect(latn.age).to eq("1.1")

    arab = Rhoella.script_metadata("Arab")
    expect(arab.rtl).to eq("YES")
    expect(arab.has_case).to eq("NO")
    expect(arab.shaping_req).to eq("YES")

    expect(Rhoella.script_metadata("Xxxx")).to be_nil
    expect(latn).to be_frozen
  end

  it "reads the territory info record and the primary zone" do
    de = Rhoella.territory_info("DE")
    expect(de.population).to eq(84_119_100)
    expect(de.literacy_percent).to eq(99.0)
    expect(de.languages.de.population_percent).to eq(91.0)
    expect(de.languages.de.official_status).to eq("official")
    expect(de.languages.en.population_percent).to eq(64.0)

    expect(Rhoella.territory_info("ZZ").languages).to eq({})
    expect(Rhoella.territory_info("ZZZ")).to be_nil

    expect(Rhoella.primary_zone("DE")).to eq("Europe/Berlin")
    expect(Rhoella.primary_zone("CL")).to eq("America/Santiago")
    expect(Rhoella.primary_zone("US")).to be_nil
    expect(Rhoella.primary_zone("Zzz")).to be_nil
  end

  it "reads the calendar data records and the code mappings" do
    gregorian = Rhoella.calendar_data("gregorian")
    expect(gregorian.calendar_system).to eq("solar")
    expect(gregorian.eras.first.code).to eq("bce")
    expect(gregorian.eras.first.aliases).to eq(["bc"])
    expect(gregorian.eras.last.code).to eq("ce")

    japanese = Rhoella.calendar_data("japanese")
    expect(japanese.inherit_eras.calendar).to eq("gregorian")
    expect(japanese.eras.map(&:code)).to eq(%w[meiji taisho showa heisei reiwa])
    expect(Rhoella.calendar_data("nope")).to be_nil

    ad = Rhoella.code_mappings("AD")
    expect(ad.alpha3).to eq("AND")
    expect(ad.numeric).to eq("020")
    expect(ad.fips10).to eq("AN")
    expect(Rhoella.code_mappings("ALL")).to eq({ "numeric" => "8" })
    expect(Rhoella.code_mappings("ZZZ")).to be_nil
  end

  it "reads the language groups both ways" do
    expect(Rhoella.language_group("gem")).to eq(%w[gme gmq gmw])
    expect(Rhoella.language_group("aav")).to include("kuf")
    expect(Rhoella.language_group("nope")).to be_nil
    expect(Rhoella.language_groups("en")).to eq(["gmw"])
    expect(Rhoella.language_groups("de")).to include("gmw")
    expect(Rhoella.language_groups("zz")).to be_nil
  end

  it "reads the artifacts through the CLDR layer accessors" do
    expect(Rhoella::Cldr.script_metadata("Latn")["rtl"]).to eq("NO")
    expect(Rhoella::Cldr.territory_info("DE")["population"]).to eq(84_119_100)
    expect(Rhoella::Cldr.primary_zone("DE")).to eq("Europe/Berlin")
    expect(Rhoella::Cldr.calendar_data("gregorian")["calendar_system"]).to eq("solar")
    expect(Rhoella::Cldr.code_mappings("AD")["alpha3"]).to eq("AND")
    expect(Rhoella::Cldr.language_group("gem")).to eq(%w[gme gmq gmw])
    expect(Rhoella::Cldr.language_groups("en")).to eq(["gmw"])
  end
end
