# frozen_string_literal: true

require "json"
require "spec_helper"

# The CLDR all-locales sweep (rhoella/rhoella#264): testsuite/fuzz/sweep.json
# is the Ruby reference's full records for 31 locale surfaces x the 96
# baked locales. Under RHOELLA_ENGINE=rust the same calls route through
# the native binding, so this is the reference-vs-core sweep.
RSpec.describe "the CLDR sweep fixture" do
  let(:sweep) do
    JSON.parse(File.read(File.expand_path("../testsuite/fuzz/sweep.json", __dir__)))
  end

  it "is reproduced by the active engine for every surface and locale" do
    sweep["cases"].each do |c|
      expect(Rhoella.public_send(c["surface"], c["locale"])).to eq(c["want"]),
                                                                "#{c['surface']}(#{c['locale']})"
    end
    expect(sweep["cases"].length).to eq(sweep["surfaces"].length * 96)
  end
end
