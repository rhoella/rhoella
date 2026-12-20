# frozen_string_literal: true

require "json"
require "spec_helper"

# The concrete syntax tree, the incremental parser and the span-carrying
# diagnostics (rhoella/rhoella#271): the oracle (testsuite/fuzz/cst-oracle.json)
# and the round-trip property over the upstream parser fixtures.
RSpec.describe Rhoella::CST do
  let(:oracle) do
    JSON.parse(File.read(File.expand_path("../testsuite/fuzz/cst-oracle.json", __dir__)))
  end

  def json_entries(document)
    JSON.parse(JSON.generate(document[:entries]))
  end

  it "parses the oracle fixtures with contiguous spans and round-trips the source" do
    oracle["fixtures"].each do |c|
      source = c["source"]
      document = Rhoella::CST.parse(source)
      expect(json_entries(document)).to eq(c["entries"]), c["name"]
      pos = 0
      document[:entries].each do |entry|
        expect(entry[:span][0]).to eq(pos), "#{c['name']}: gap before #{entry[:kind]}"
        pos = entry[:span][1]
      end
      expect(pos).to eq(source.length), "#{c['name']}: tail"
      expect(Rhoella::CST.print(document)).to eq(source), c["name"]
      expect(json_entries(Rhoella::CST.parse(Rhoella::CST.print(document)))).to eq(c["entries"])
    end
  end

  it "round-trips every upstream parser fixture" do
    Dir.glob(File.expand_path("../testsuite/upstream/fixtures/*.ftl", __dir__)).each do |path|
      source = File.read(path)
      document = Rhoella::CST.parse(source)
      expect(Rhoella::CST.print(document)).to eq(source), File.basename(path)
      expect(Rhoella::CST.parse(Rhoella::CST.print(document))).to eq(document), File.basename(path)
    end
  end

  it "streams chunked input identically to the whole-source parse" do
    oracle["stream"].each do |c|
      stream = Rhoella::CST::Stream.new
      emitted = []
      c["chunks"].each_with_index do |chunk, i|
        newly = stream.feed(chunk)
        expect(newly.length).to eq(c["counts"][i]), "#{c['name']}: chunk #{i}"
        emitted.concat(newly)
      end
      tail = stream.finish
      expect(tail.length).to eq(c["finish"]), "#{c['name']}: finish"
      emitted.concat(tail)
      expect(json_entries(entries: emitted)).to eq(json_entries(Rhoella::CST.parse(c["source"])))
    end
  end

  it "reports the parser's error records with line/column/span" do
    oracle["diagnostics"].each do |c|
      expect(JSON.parse(JSON.generate(Rhoella::CST.diagnostics(c["source"])))).to eq(c["want"]), c["name"]
    end
  end
end
