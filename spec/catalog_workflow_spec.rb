# frozen_string_literal: true

require "json"
require "spec_helper"

# The localization workflow toolkit (rhoella/rhoella#495, rhoella/rhoella#497):
# Rhoella.qa_catalog, Rhoella.diff_catalog and Rhoella.pseudo_localize.
RSpec.describe "Catalog QA, diff and pseudo-localization" do
  let(:oracle) do
    JSON.parse(File.read(File.expand_path("../testsuite/fuzz/catalog-workflow-oracle.json", __dir__)))
  end

  def plain_findings(findings)
    findings.map do |finding|
      { "code" => finding["code"], "entry" => finding["entry"],
        "attribute" => finding["attribute"], "detail" => finding["detail"],
        "side" => finding["side"] }
    end
  end

  def plain_changes(changes)
    changes.map do |change|
      { "code" => change["code"], "entry" => change["entry"],
        "attribute" => change["attribute"], "detail" => change["detail"] }
    end
  end

  it "replays the catalog-workflow oracle (qa, diff, pseudo)" do
    expect(oracle["qa"].length).to eq(14)
    oracle["qa"].each do |row|
      got = Rhoella.qa_catalog(row["source"], row["target"],
                               source_locale: row["source_locale"], target_locale: row["target_locale"])
      expect(plain_findings(got)).to eq(row["findings"]), "qa #{row['name']}"
    end

    expect(oracle["diff"].length).to eq(6)
    oracle["diff"].each do |row|
      got = Rhoella.diff_catalog(row["old"], row["new"])
      expect(plain_changes(got)).to eq(row["changes"]), "diff #{row['name']}"
    end

    expect(oracle["pseudo"].length).to eq(5)
    oracle["pseudo"].each do |row|
      expect(Rhoella.pseudo_localize(row["input"])).to eq(row["output"])
    end
  end

  describe "Rhoella.qa_catalog" do
    it "reports missing and extra messages, attributes, variables and terms in order" do
      findings = Rhoella.qa_catalog(
        "greet = Hello { $name }\n    .alt = Hi\n-brand = Acme\nuse = { -brand }\n",
        "greet = Bonjour { $name } { $total }\n    .old = Vieux\nuse = { -marque }\n",
        source_locale: "en", target_locale: "en"
      )
      expect(plain_findings(findings)).to eq([
        { "code" => "missing-attribute", "entry" => "greet", "attribute" => "alt", "detail" => "", "side" => nil },
        { "code" => "extra-attribute", "entry" => "greet", "attribute" => "old", "detail" => "", "side" => nil },
        { "code" => "extra-variable", "entry" => "greet", "attribute" => nil, "detail" => "total", "side" => nil },
        { "code" => "missing-message", "entry" => "-brand", "attribute" => nil, "detail" => "", "side" => nil },
        { "code" => "missing-term", "entry" => "use", "attribute" => nil, "detail" => "-brand", "side" => nil },
        { "code" => "extra-term", "entry" => "use", "attribute" => nil, "detail" => "-marque", "side" => nil }
      ])
      expect(findings.first.code).to eq("missing-attribute")
    end

    it "checks plural-arm coverage against the target locale's CLDR categories" do
      source = "items = { NUMBER($count) ->\n    [one] One item\n   *[other] { $count } items\n}\n"
      target = "items = { NUMBER($count) ->\n    [one] One thing\n   *[other] { $count } things\n}\n"
      expect(Rhoella.qa_catalog(source, target, source_locale: "en", target_locale: "en")).to be_empty

      pl = Rhoella.qa_catalog(source, target, source_locale: "en", target_locale: "pl")
      expect(plain_findings(pl).map { |f| [f["code"], f["detail"]] })
        .to eq([["missing-plural-arm", "few"], ["missing-plural-arm", "many"]])

      ar = Rhoella.qa_catalog(source, target, source_locale: "en", target_locale: "ar")
      expect(ar.map { |f| f["detail"] }).to eq(%w[few many two zero])

      # A locale the package carries no plural rules for skips the check.
      expect(Rhoella.qa_catalog(source, target, source_locale: "en", target_locale: "xx")).to be_empty
    end

    it "flags values and attributes identical to the source" do
      findings = Rhoella.qa_catalog(
        "brand = Rhoella\nok = OK\n    .short = OK\n",
        "brand = Rhoella\nok = D'accord\n    .short = OK\n",
        source_locale: "en", target_locale: "en"
      )
      expect(plain_findings(findings)).to eq([
        { "code" => "identical-to-source", "entry" => "brand", "attribute" => nil, "detail" => "", "side" => nil },
        { "code" => "identical-to-source", "entry" => "ok", "attribute" => "short", "detail" => "", "side" => nil }
      ])
    end

    it "reports the parser diagnostics of both sides as parse-error findings" do
      findings = Rhoella.qa_catalog("ok = fine\n???\n", "ok = bien\nbad = { }\n",
                                    source_locale: "en", target_locale: "en")
      expect(plain_findings(findings)).to eq([
        { "code" => "parse-error", "entry" => nil, "attribute" => nil, "detail" => 'junk line "???"', "side" => "source" },
        { "code" => "parse-error", "entry" => nil, "attribute" => nil, "detail" => "broken value on bad", "side" => "target" }
      ])
    end
  end

  describe "Rhoella.diff_catalog" do
    it "reports added and removed entries and the per-entry changes" do
      changes = Rhoella.diff_catalog(
        "greet = Hello { $name }\n    .alt = Hi\n    .old = Old\nbye = Bye\n",
        "greet = Hello { $name } { $title }\n    .alt = Hi\n    .newattr = New\nwelcome = Welcome\n"
      )
      expect(plain_changes(changes)).to eq([
        { "code" => "changed-value", "entry" => "greet", "attribute" => nil, "detail" => "" },
        { "code" => "variable-added", "entry" => "greet", "attribute" => nil, "detail" => "title" },
        { "code" => "added-attribute", "entry" => "greet", "attribute" => "newattr", "detail" => "" },
        { "code" => "removed-attribute", "entry" => "greet", "attribute" => "old", "detail" => "" },
        { "code" => "removed", "entry" => "bye", "attribute" => nil, "detail" => "" },
        { "code" => "added", "entry" => "welcome", "attribute" => nil, "detail" => "" }
      ])
      expect(Rhoella.diff_catalog("a = same\n", "a = same\n")).to be_empty
    end

    it "reports plural-arm and attribute changes" do
      changes = Rhoella.diff_catalog(
        "items = { NUMBER($count) ->\n    [one] One\n   *[other] { $count }\n}\n",
        "items = { NUMBER($count) ->\n    [one] One\n    [few] Many\n   *[other] { $count }\n}\n"
      )
      expect(plain_changes(changes)).to eq([
        { "code" => "changed-value", "entry" => "items", "attribute" => nil, "detail" => "" },
        { "code" => "arm-added", "entry" => "items", "attribute" => nil, "detail" => "few" }
      ])
    end
  end

  describe "Rhoella.pseudo_localize" do
    it "maps ASCII letters to their accented counterparts and leaves the rest alone" do
      expect(Rhoella.pseudo_localize("Hello, world!")).to eq("Ĥéļļó, ŵóŕļď!")
      expect(Rhoella.pseudo_localize("ABC xyz 123")).to eq("ÁɃÇ ẋýź 123")
      expect(Rhoella.pseudo_localize("a=one $name { $count }")).to eq("á=óñé $ñáḿé { $çóúñť }")
      expect(Rhoella.pseudo_localize("日本語 😀")).to eq("日本語 😀")
      expect(Rhoella.pseudo_localize("")).to eq("")
    end
  end
end
