# frozen_string_literal: true

# Generates reference/ruby/rhoella/collation_nfd.rb from the UCD 18.0.0
# UnicodeData.txt: the canonical decomposition table
# (Rhoella::Collation::NFD_DECOMPOSITIONS) and the canonical combining
# class table (Rhoella::Collation::CANONICAL_COMBINING_CLASSES) the
# reference's Ractor-safe normalization (rhoella/rhoella#301, #470)
# reads. Pinned to the same UCD 18.0.0 source the sealed CLDR package's
# normalization.json artifact records (UnicodeData.txt, sha256
# 0736451d…): the tables are the authority for every Ractor and every
# Ruby runtime.
#
#   ruby tools/gen_collation_nfd.rb [--check]
#
# --check regenerates in memory and fails when the committed file
# differs (CI-friendly).
#
# The UCD file is fetched once from unicode.org (sha256-pinned) into
# the user cache (<~/.cache/rhoella>/ucd-18.0.0, UCD_CACHE overrides).

require "digest"
require "fileutils"
require "net/http"
require "uri"

ROOT = File.expand_path("..", __dir__)
OUT = File.join(ROOT, "reference", "ruby", "rhoella", "collation_nfd.rb")

UCD_VERSION = "18.0.0"
UCD_URL = "https://www.unicode.org/Public/#{UCD_VERSION}/ucd/UnicodeData.txt"
UNICODE_DATA_SHA256 = "0736451de439ae7baf1425136617da495e09ee5afbe6e394374db7009ea08950"
UCD_CACHE_HOME = ENV["UCD_CACHE"].to_s.empty? ? File.join(ENV["XDG_CACHE_HOME"] || File.join(Dir.home, ".cache"), "rhoella") : File.expand_path(ENV["UCD_CACHE"])
UCD_DIR = File.join(UCD_CACHE_HOME, "ucd-#{UCD_VERSION}")
UNICODE_DATA = File.join(UCD_DIR, "UnicodeData.txt")

def unicode_data_path
  unless File.file?(UNICODE_DATA)
    warn "gen_collation_nfd: fetching UnicodeData.txt from #{UCD_URL} into #{UCD_DIR}"
    FileUtils.mkdir_p(UCD_DIR)
    File.binwrite(UNICODE_DATA, Net::HTTP.get(URI(UCD_URL)))
  end
  actual = Digest::SHA256.file(UNICODE_DATA).hexdigest
  unless actual == UNICODE_DATA_SHA256
    abort "gen_collation_nfd: sha256 mismatch for #{UNICODE_DATA}: #{actual} " \
          "(pinned UCD #{UCD_VERSION}: #{UNICODE_DATA_SHA256})"
  end
  UNICODE_DATA
end

raw_canon = {}
ccc = {}
File.foreach(unicode_data_path) do |line|
  fields = line.chomp.split(";", -1)
  next if fields.length < 6

  cp = fields[0].to_i(16)
  klass = fields[3].to_i
  ccc[cp] = klass unless klass.zero?
  decomp = fields[5]
  next if decomp.empty?
  next if decomp.start_with?("<") # compatibility decomposition: normalization.json

  raw_canon[cp] = decomp.split(" ").map { |hex| hex.to_i(16) }
end

# Recursive canonical expansion (UnicodeData holds one-step mappings; the
# table is the full expansion, with Hangul algorithmic and not listed).
expanded = {}
expand = lambda do |cp, stack|
  return expanded[cp] if expanded.key?(cp)

  raw = raw_canon[cp]
  return nil unless raw

  if stack.include?(cp)
    abort "gen_collation_nfd: canonical decomposition cycle at U+%04X" % cp
  end

  out = []
  raw.each do |c|
    if (sub = expand.call(c, stack + [cp]))
      out.concat(sub)
    else
      out << c
    end
  end
  expanded[cp] = out
end
raw_canon.each_key { |cp| expand.call(cp, []) }

decompositions = expanded.sort.to_h
combining = ccc.sort.to_h
abort "gen_collation_nfd: unexpected decomposition count #{decompositions.size}" unless decompositions.size == 2081
abort "gen_collation_nfd: unexpected combining class count #{combining.size}" unless combining.size == 1002

def hex(cp)
  format("0x%04X", cp)
end

lines = []
lines << "# frozen_string_literal: true"
lines << ""
lines << "module Rhoella"
lines << "  module Collation"
lines << "    # The canonical decomposition table (NFD's expansion half, no"
lines << "    # reordering): every code point whose full canonical decomposition"
lines << "    # differs from itself, mapped to the decomposed code points — the"
lines << "    # reference comparator's Ractor-safe substitute for"
lines << "    # String#unicode_normalize (whose pure-Ruby cache is not readable"
lines << "    # from a non-main Ractor, rhoella/rhoella#301). Hangul syllables"
lines << "    # (AC00..D7A3) decompose algorithmically and are not listed (see"
lines << "    # Collation.decompose_codepoint). Generated from the UCD #{UCD_VERSION}"
lines << "    # UnicodeData.txt by tools/gen_collation_nfd.rb (rhoella/rhoella#470)"
lines << "    # — the same UCD #{UCD_VERSION} authority the sealed normalization.json"
lines << "    # artifact pins."
lines << "    NFD_DECOMPOSITIONS = Ractor.make_shareable({"
decompositions.each_slice(3).with_index do |slice, i|
  body = slice.map { |cp, d| "#{hex(cp)} => [#{d.map { |c| hex(c) }.join(', ')}]" }.join(", ")
  lines << "      #{body}#{i == (decompositions.size - 1) / 3 ? '' : ','}"
end
lines << "      })"
lines << ""
lines << "    # The canonical combining classes (UAX #44 ccc) of every code point"
lines << "    # that has one (ccc != 0): the piece String#unicode_normalize uses for"
lines << "    # canonical ordering and the reason it is not Ractor-safe (the pure"
lines << "    # Ruby fallback keeps its cache in a non-shareable constant). Paired"
lines << "    # with NFD_DECOMPOSITIONS above it lets any worker Ractor compute a"
lines << "    # canonical (NFD/NFKD) form — every combining class of UCD #{UCD_VERSION}"
lines << "    # (the earlier Ruby-derived table lacked #{1002 - 968} entries, e.g. U+05C8,"
lines << "    # U+1ADE; rhoella/rhoella#470). Generated from the UCD #{UCD_VERSION}"
lines << "    # UnicodeData.txt by tools/gen_collation_nfd.rb."
lines << "    CANONICAL_COMBINING_CLASSES = Ractor.make_shareable({"
combining.each_slice(8).with_index do |slice, i|
  body = slice.map { |cp, cls| "#{hex(cp)} => #{cls}" }.join(", ")
  lines << "      #{body}#{i == (combining.size - 1) / 8 ? '' : ','}"
end
lines << "    })"
lines << "  end"
lines << "end"
lines << ""
generated = lines.join("\n")

if ARGV.include?("--check")
  current = File.read(OUT)
  if current == generated
    puts "gen_collation_nfd: ok (#{decompositions.size} decompositions, #{combining.size} combining classes)"
  else
    warn "gen_collation_nfd: #{OUT} differs from the regenerated UCD #{UCD_VERSION} tables — run ruby tools/gen_collation_nfd.rb"
    exit 1
  end
else
  File.write(OUT, generated)
  puts "gen_collation_nfd: wrote #{OUT} (#{decompositions.size} decompositions, #{combining.size} combining classes)"
end
