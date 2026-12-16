# frozen_string_literal: true

require "spec_helper"

# The supplemental calendar vocabulary (rhoella/rhoella#196): the
# territory's ordered calendar preference list and the hour-cycle
# preference record, resolved through the locale ladder.
RSpec.describe "the supplemental calendar vocabulary" do
  describe "calendar_preference" do
    it "resolves the territory's ordered calendar list" do
      expect(Rhoella.calendar_preference("en")).to eq(["gregorian"])
      expect(Rhoella.calendar_preference("ja")).to eq(%w[gregorian japanese])
      expect(Rhoella.calendar_preference("th")).to eq(%w[buddhist gregorian])
      expect(Rhoella.calendar_preference("zh")).to eq(%w[gregorian chinese])
      expect(Rhoella.calendar_preference("zh-Hant")).to eq(%w[gregorian roc chinese])
      expect(Rhoella.calendar_preference("ar"))
        .to eq(%w[gregorian coptic islamic islamic-civil islamic-tbla])
      expect(Rhoella.calendar_preference("he"))
        .to eq(%w[gregorian hebrew islamic islamic-civil islamic-tbla])
      expect(Rhoella.calendar_preference("fa"))
        .to eq(%w[persian gregorian islamic islamic-civil islamic-tbla])
      expect(Rhoella.calendar_preference("hi")).to eq(%w[gregorian indian])
      expect(Rhoella.calendar_preference("en-150")).to eq(["gregorian"])
    end

    it "resolves a subtag locale through the ladder and misses unknown locales" do
      expect(Rhoella.calendar_preference("ja-JP")).to eq(%w[gregorian japanese])
      expect(Rhoella.calendar_preference("zh-Hant-TW")).to eq(%w[gregorian roc chinese])
      expect(Rhoella.calendar_preference("th-TH")).to eq(%w[buddhist gregorian])
      expect(Rhoella.calendar_preference("xx")).to be_nil
    end
  end

  describe "time_data" do
    it "resolves the hour-cycle preference record" do
      expect(Rhoella.time_data("en")).to eq(
        "preferred" => "h", "allowed" => %w[h hb H hB]
      )
      expect(Rhoella.time_data("en-GB")).to eq(
        "preferred" => "H", "allowed" => %w[H h hb hB]
      )
      expect(Rhoella.time_data("ja")).to eq(
        "preferred" => "H", "allowed" => %w[H K h]
      )
      expect(Rhoella.time_data("fr")).to eq(
        "preferred" => "H", "allowed" => %w[H hB]
      )
      expect(Rhoella.time_data("fr-CA")).to eq(
        "preferred" => "H", "allowed" => %w[H h hB]
      )
      expect(Rhoella.time_data("es")).to eq(
        "preferred" => "H", "allowed" => %w[H h hB hb]
      )
      expect(Rhoella.time_data("es-419")).to eq(
        "preferred" => "h", "allowed" => %w[h H hB hb]
      )
      expect(Rhoella.time_data("hi")).to eq(
        "preferred" => "h", "allowed" => %w[hB h H]
      )
      expect(Rhoella.time_data("en-001")).to eq(
        "preferred" => "h", "allowed" => %w[h hb H hB]
      )
      expect(Rhoella.time_data("en-150")).to eq(
        "preferred" => "H", "allowed" => %w[H h]
      )
    end

    it "resolves a subtag locale through the ladder and misses unknown locales" do
      expect(Rhoella.time_data("fr-FR")).to eq(Rhoella.time_data("fr"))
      expect(Rhoella.time_data("it-IT")).to eq(Rhoella.time_data("it"))
      expect(Rhoella.time_data("hi-IN")).to eq(Rhoella.time_data("hi"))
      expect(Rhoella.time_data("xx")).to be_nil
    end
  end

  it "returns frozen data (the package is sealed)" do
    expect(Rhoella.calendar_preference("ja")).to be_frozen
    expect(Rhoella.time_data("en")).to be_frozen
    expect { Rhoella.time_data("en")["preferred"] = "H" }
      .to raise_error(FrozenError)
  end
end
