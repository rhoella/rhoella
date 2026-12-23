# frozen_string_literal: true

# The CST / streaming oracle (rhoella/rhoella#271): the concrete syntax
# tree of the 39 upstream parser fixtures (entries with spans, the ids
# and attribute spans of message nodes), the chunked streaming runs
# (feed counts per chunk — the concatenated feeds equal CST.parse), and
# the diagnostics (line/column/span) of the error records. Generated
# from the Ruby reference; the ports replay it.
#
#   ruby tools/cst_oracle.rb [OUT | testsuite/fuzz/cst-oracle.json]

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"
require_relative "stable_json"
$LOAD_PATH.unshift(File.expand_path("../reference/ruby", __dir__))
require "rhoella"

FIXTURE_DIR = File.expand_path("../testsuite/upstream/fixtures", __dir__)

def entry_json(entry)
  hash = { "kind" => entry.kind, "span" => entry.span, "line" => entry.line,
           "text" => entry.text }
  return hash unless entry.message?

  hash["id"] = entry.id
  hash["id_span"] = entry.id_span
  hash["attributes"] = entry.attributes.map do |attribute|
    { "name" => attribute.name, "name_span" => attribute.name_span, "span" => attribute.span }
  end
  hash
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

fixtures = Dir.glob(File.join(FIXTURE_DIR, "*.ftl")).sort.map do |path|
  source = File.read(path)
  {
    "name" => File.basename(path),
    "source" => source,
    "entries" => document_json(Rhoella::CST.parse(source))
  }
end

STREAM_CASES = [
  ["stream-any_char-step-1", "any_char.ftl", 1],
  ["stream-astral-step-2", "astral.ftl", 2],
  ["stream-select_indent-step-5", "select_indent.ftl", 5],
  ["stream-terms-step-3", "terms.ftl", 3],
  ["stream-whitespace_in_value-step-7", "whitespace_in_value.ftl", 7]
].freeze

def strip_local(s)
  s
end

stream = STREAM_CASES.map do |name, fixture, step|
  source = File.read(File.join(FIXTURE_DIR, fixture))
  chunks = []
  i = 0
  while i < source.length
    chunks << source[i, step]
    i += step
  end
  stream_parser = Rhoella::CST::Stream.new
  counts = chunks.map { |chunk| stream_parser.feed(chunk).length }
  finish_count = stream_parser.finish.length
  whole = Rhoella::CST.parse(source).entries.length
  abort "#{name}: stream counts #{counts.sum + finish_count} != #{whole}" unless counts.sum + finish_count == whole

  { "name" => name, "source" => source, "chunks" => chunks,
    "counts" => counts, "finish" => finish_count }
end

# Synthetic chunked inputs: junk crossing chunk boundaries, a message
# split mid-line, a blank line that turns interior once the next chunk
# lands, a comment split at the leading '#'.
SYNTHETIC_STREAMS = [
  ["stream-junk-across-chunks", "ok = 1\n??\nnext = 2\n", 3],
  ["stream-message-split-mid-line", "greeting = Hello { $name }!\nbye = Bye\n", 5],
  ["stream-interior-blank-late", "a = 1\n\n    cont\nb = 2\n", 2],
  ["stream-comment-split", "## note\nx = 1\n# tail", 4],
  ["stream-partial-id", "key", 1],
  ["stream-no-trailing-newline", "only = one", 3]
].freeze

stream += SYNTHETIC_STREAMS.map do |name, source, step|
  chunks = []
  i = 0
  while i < source.length
    chunks << source[i, step]
    i += step
  end
  stream_parser = Rhoella::CST::Stream.new
  counts = chunks.map { |chunk| stream_parser.feed(chunk).length }
  finish_count = stream_parser.finish.length
  whole = Rhoella::CST.parse(source).entries.length
  abort "#{name}: stream counts != whole" unless counts.sum + finish_count == whole

  { "name" => name, "source" => source, "chunks" => chunks,
    "counts" => counts, "finish" => finish_count }
end

DIAGNOSTIC_SOURCES = [
  ["diag-junk-and-broken", "hello = ok\n???\nbroken = { }\n"],
  ["diag-junk-plain", "x = 1\nyy!\n"],
  ["diag-broken-only", "terms-ok = fine\nbad = { $x -> }\n"],
  ["diag-clean", "ok = fine\n  .attr = too\n"]
].freeze

diagnostics = DIAGNOSTIC_SOURCES.map do |name, source|
  { "name" => name, "source" => source, "want" => diagnostics_json(Rhoella::CST.diagnostics(source)) }
end

out = ARGV[0] || File.expand_path("../testsuite/fuzz/cst-oracle.json", __dir__)
File.write(out, StableJson.pretty(
  {
    "generator" => "tools/cst_oracle.rb",
    "fixtures" => fixtures,
    "stream" => stream,
    "diagnostics" => diagnostics
  }
) + "\n")
warn "cst oracle: #{fixtures.length} fixtures, #{stream.length} stream cases, " \
     "#{diagnostics.length} diagnostics -> #{out}"
