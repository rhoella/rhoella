# frozen_string_literal: true

require "spec_helper"

# The numbering systems (rhoella/rhoella#218): the 97-system registry
# (numeric digits, algorithmic RBNF rules), the per-locale default
# numbering system and the other-numbering-systems map (native /
# traditional / finance).
RSpec.describe "the numbering systems" do
  describe "numbering_system" do
    it "returns the numeric registry record with its ten digits" do
      expect(Rhoella.numbering_system("latn"))
        .to eq("type" => "numeric", "digits" => "0123456789")
      expect(Rhoella.numbering_system("arab"))
        .to eq("type" => "numeric", "digits" => "٠١٢٣٤٥٦٧٨٩")
      expect(Rhoella.numbering_system("deva"))
        .to eq("type" => "numeric", "digits" => "०१२३४५६७८९")
    end

    it "returns the algorithmic registry record with its RBNF rules reference" do
      expect(Rhoella.numbering_system("roman"))
        .to eq("type" => "algorithmic", "rules" => "roman-upper")
      expect(Rhoella.numbering_system("hans"))
        .to eq("type" => "algorithmic", "rules" => "zh/SpelloutRules/spellout-cardinal")
      expect(Rhoella.numbering_system("armn"))
        .to eq("type" => "algorithmic", "rules" => "armenian-upper")
    end

    it "returns nil for an unknown code" do
      expect(Rhoella.numbering_system("nope")).to be_nil
      expect(Rhoella.numbering_system("LATN")).to be_nil
    end
  end

  describe "numbering_systems" do
    it "returns the whole registry — 97 systems (78 numeric, 19 algorithmic)" do
      systems = Rhoella.numbering_systems
      expect(systems.size).to eq(97)
      expect(systems.count { |_code, record| record["type"] == "numeric" }).to eq(78)
      expect(systems.count { |_code, record| record["type"] == "algorithmic" }).to eq(19)
      expect(systems.keys).to include("latn", "arab", "deva", "roman", "hans")
    end
  end

  describe "default_numbering_system" do
    it "returns the locale's default numbering system id" do
      expect(Rhoella.default_numbering_system("en")).to eq("latn")
      expect(Rhoella.default_numbering_system("ar")).to eq("latn")
      expect(Rhoella.default_numbering_system("bn")).to eq("beng")
      expect(Rhoella.default_numbering_system("fa")).to eq("arabext")
      expect(Rhoella.default_numbering_system("mr")).to eq("deva")
      expect(Rhoella.default_numbering_system("my")).to eq("mymr")
    end

    it "resolves a subtag locale through the ladder and misses unknown locales" do
      expect(Rhoella.default_numbering_system("fr-FR")).to eq("latn")
      expect(Rhoella.default_numbering_system("en-US")).to eq("latn")
      expect(Rhoella.default_numbering_system("zh-Hant-TW")).to eq("latn")
      expect(Rhoella.default_numbering_system("xx")).to be_nil
    end
  end

  describe "other_numbering_systems" do
    it "returns the native/traditional/finance map" do
      expect(Rhoella.other_numbering_systems("en")).to eq("native" => "latn")
      expect(Rhoella.other_numbering_systems("ar")).to eq("native" => "arab")
      expect(Rhoella.other_numbering_systems("zh"))
        .to eq("native" => "hanidec", "traditional" => "hans", "finance" => "hansfin")
      expect(Rhoella.other_numbering_systems("ja"))
        .to eq("native" => "latn", "traditional" => "jpan", "finance" => "jpanfin")
      expect(Rhoella.other_numbering_systems("zh-Hant"))
        .to eq("native" => "hanidec", "traditional" => "hant", "finance" => "hantfin")
      expect(Rhoella.other_numbering_systems("he"))
        .to eq("native" => "latn", "traditional" => "hebr")
    end

    it "resolves a subtag locale through the ladder and misses unknown locales" do
      expect(Rhoella.other_numbering_systems("zh-Hant-TW"))
        .to eq(Rhoella.other_numbering_systems("zh-Hant"))
      expect(Rhoella.other_numbering_systems("xx")).to be_nil
    end
  end

  it "returns frozen data (the package is sealed)" do
    expect(Rhoella.numbering_system("latn")).to be_frozen
    expect(Rhoella.numbering_systems).to be_frozen
    expect(Rhoella.other_numbering_systems("zh")).to be_frozen
    expect { Rhoella.numbering_system("latn")["digits"] = "x" }
      .to raise_error(FrozenError)
  end
end
