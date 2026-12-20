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

  def entry_json(entry)
    hash = { "kind" => entry.kind, "span" => entry.span, "line" => entry.line,
             "text" => entry.text }
    return hash unless entry.message?

    hash.merge(
      "id" => entry.id,
      "id_span" => entry.id_span,
      "attributes" => entry.attributes.map do |attribute|
        { "name" => attribute.name, "name_span" => attribute.name_span, "span" => attribute.span }
      end
    )
  end

  def document_json(document)
    document.entries.map { |entry| entry_json(entry) }
  end

  def diagnostics_json(diagnostics)
    diagnostics.map do |diagnostic|
      { "type" => diagnostic.type, "message" => diagnostic.message,
        "line" => diagnostic.line, "column" => diagnostic.column, "span" => diagnostic.span }
    end
  end

  it "parses the oracle fixtures with contiguous spans and round-trips the source" do
    oracle["fixtures"].each do |c|
      source = c["source"]
      document = Rhoella::CST.parse(source)
      expect(document_json(document)).to eq(c["entries"]), c["name"]
      pos = 0
      document.entries.each do |entry|
        expect(entry.span[0]).to eq(pos), "#{c['name']}: gap before #{entry.kind}"
        pos = entry.span[1]
      end
      expect(pos).to eq(source.length), "#{c['name']}: tail"
      expect(Rhoella::CST.print(document)).to eq(source), c["name"]
      expect(document_json(Rhoella::CST.parse(Rhoella::CST.print(document)))).to eq(c["entries"])
    end
  end

  it "returns Document, Entry, Attribute and Diagnostic objects" do
    document = Rhoella::CST.parse("hello = Hi\n  .short = Hi\n")
    expect(document).to be_a(Rhoella::CST::Document)
    entry = document.entries.first
    expect(entry).to be_a(Rhoella::CST::Entry)
    expect(entry.message?).to be(true)
    expect(entry.kind).to eq("message")
    expect(entry.id).to eq("hello")
    expect(entry.id_span).to eq([0, 5])
    expect(entry.span).to eq([0, 25])
    expect(entry.line).to eq(1)
    expect(entry.text).to eq("hello = Hi\n  .short = Hi\n")
    attribute = entry.attributes.first
    expect(attribute).to be_a(Rhoella::CST::Attribute)
    expect(attribute.name).to eq("short")
    expect(attribute.name_span).to eq([14, 19])
    expect(attribute.span).to eq([11, 25])

    diagnostic = Rhoella::CST.diagnostics("???\n").first
    expect(diagnostic).to be_a(Rhoella::CST::Diagnostic)
    expect(diagnostic.type).to eq("Parser")
    expect(diagnostic.line).to eq(1)
    expect(diagnostic.column).to eq(1)
    expect(diagnostic.span).to eq([0, 4])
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
      expect(emitted.map { |entry| entry_json(entry) })
        .to eq(document_json(Rhoella::CST.parse(c["source"])))
    end
  end

  it "reports the parser's error records with line/column/span" do
    oracle["diagnostics"].each do |c|
      expect(diagnostics_json(Rhoella::CST.diagnostics(c["source"]))).to eq(c["want"]), c["name"]
    end
  end
end
