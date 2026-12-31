# frozen_string_literal: true

require "spec_helper"

# The UnicodeSet notation subset of the segmentation/transform rule
# interpreter, against the UTS #61 draft notes (rhoella/rhoella#468).
# UTS #61 (Unicode Technical Standard #61: Unicode Set Notation,
# Version 1 draft 4, 2026-03-06 — https://unicode.org/reports/tr61/tr61-1.html)
# specifies ranges, string elements, POSIX-style property queries and
# more; the rule interpreter implements a deliberately small code-point
# subset (what the baked CLDR rule chains use) whose deviations are
# pinned here and documented in docs/segmentation.md ("The UnicodeSet
# subset and UTS #61").
RSpec.describe "the UnicodeSet subset (UTS #61 notes)" do
  def properties
    Rhoella::UnicodeProperties.new(Rhoella::Cldr.unicode_properties)
  end

  def parse(text, resolver: nil)
    parser = Rhoella::Segmentation::Parser.new(properties, [],
                                               resolver || ->(_name) { nil })
    parser.parse(text)
  end

  # The resulting set of a single set expression.
  def set_of(text, resolver: nil)
    node = parse(text, resolver: resolver)
    node = node.children.first if node.is_a?(Rhoella::Segmentation::Seq) && node.children.length == 1
    node.set
  end

  def ranges_of(text, **opts)
    set_of(text, **opts).ranges
  end

  it "is a code-point set: union by juxtaposition, white space ignored" do
    expect(ranges_of("[abc]")).to eq([[97, 99]])
    expect(ranges_of("[a b c]")).to eq([[97, 99]])
    expect(ranges_of("[]")).to eq([])
  end

  it "has & intersection and - difference, equal precedence, left to right" do
    expect(ranges_of("[a & a]")).to eq([[97, 97]])
    expect(ranges_of("[a & b]")).to eq([])
    expect(ranges_of("[ab & b]")).to eq([[98, 98]])
    expect(ranges_of("[ab - a]")).to eq([[98, 98]])
    expect(ranges_of("[a - b]")).to eq([[97, 97]])
    # UTS #61: "& and - have equal precedence and are left-associative"
    expect(ranges_of("[ab - a & b]")).to eq([[98, 98]])
    expect(ranges_of("[ab & b - b]")).to eq([])
  end

  it "implements complement with a leading ^ (within [ ^ ... ])" do
    expect(ranges_of("[^a]")).to eq([[0, 96], [98, 0x10FFFF]])
    expect(ranges_of("[^ab]")).to eq([[0, 96], [99, 0x10FFFF]])
    expect(ranges_of("[^a & b]")).to eq([[0, 0x10FFFF]]) # complement of (a & b)
  end

  it "supports nested sets and escaped literal characters" do
    expect(ranges_of("[[a]b]")).to eq([[97, 98]])
    expect(ranges_of("[a\\-z]")).to eq([[45, 45], [97, 97], [122, 122]])
  end

  it "does NOT implement lo-hi ranges: - is difference, so [a-z] is {a}" do
    # The deliberate deviation from UTS #61 (a range). The baked CLDR
    # rule chains use no ranges: a hyphen is the difference operator and
    # a literal hyphen is escaped (\-).
    expect(ranges_of("[a-z]")).to eq([[97, 97]])
    expect(ranges_of("[a-c]")).to eq([[97, 97]])
    expect(ranges_of("[\\u0041-\\u005A]")).to eq([[65, 65]])
  end

  it "resolves \\p{...} / \\P{...} property queries against the sealed tables" do
    latin = set_of("\\p{Script=Latin}")
    expect(latin.member?(0x41)).to be(true)    # A
    expect(latin.member?(0x03B1)).to be(false) # α
    expect(set_of("\\p{sc=Latn}").ranges).to eq(latin.ranges)
    expect(set_of("\\P{Script=Latin}").member?(0x41)).to be(false)
    expect(set_of("\\p{Extended_Pictographic}").member?(0x1F600)).to be(true)
    # bare names: a General_Category value, then a Script value
    expect(set_of("\\p{Nd}").member?(0x31)).to be(true) # digit one
    expect(set_of("\\p{Latin}").ranges).to eq(latin.ranges)
    # aliases: gc / General_Category value alias
    expect(set_of("\\p{gc=Lu}").member?(0x41)).to be(true)
    expect(set_of("\\p{General_Category=Uppercase_Letter}").member?(0x41)).to be(true)
  end

  it "raises a CldrError for a property or value outside the baked tables" do
    expect { parse("\\p{NoSuch_Property=Yes}") }
      .to raise_error(Rhoella::CldrError, /unknown Unicode property/)
    expect { parse("\\p{Script=NoSuchScript}") }.to raise_error(Rhoella::CldrError, /unknown value/)
  end

  it "supports the \\uXXXX, \\u{...} and \\x{...} escapes (UTS #61 digit floors)" do
    expect(ranges_of("[\\u0041]")).to eq([[65, 65]])
    expect(ranges_of("[\\u{1F600}]")).to eq([[0x1F600, 0x1F600]])
    expect(ranges_of("[\\x{41}]")).to eq([[65, 65]])
    # \u{...} needs at least four hex digits; \x{...} at least two
    expect { parse("[\\u{61}]") }.to raise_error(Rhoella::CldrError, /rule syntax error.*out of range/)
    expect { parse("[\\x{4}]") }.to raise_error(Rhoella::CldrError, /rule syntax error.*out of range/)
  end

  it "resolves $name variables through the supplied resolver (an undefined variable is empty)" do
    letter_a = Rhoella::Segmentation::CharClass.new(Rhoella::UnicodeSet.new([[97, 97]]))
    resolver = ->(name) { name == "A" ? letter_a : nil }
    expect(ranges_of("[$A]", resolver: resolver)).to eq([[97, 97]])
    expect(ranges_of("[$A b]", resolver: resolver)).to eq([[97, 98]])
    expect(ranges_of("[$MISSING]", resolver: resolver)).to eq([])
  end

  it "does NOT implement the other UTS #61 constructs — they parse as literal characters" do
    # string elements: {string} inside a set is literal characters
    expect(ranges_of("[{a} b]")).to eq([[97, 98], [123, 123], [125, 125]]) # a b { }
    # POSIX-style property queries: [:alpha:] is literal characters
    expect(ranges_of("[[:alpha:]]")).to eq([[58, 58], [97, 97], [104, 104], [108, 108], [112, 112]])
    # \N{...} named characters: an escaped literal N and the name's letters
    expect(ranges_of("[\\N{AB}]")).to eq([[65, 66], [78, 78], [123, 123], [125, 125]])
    # \U escapes: an escaped literal U and the hex digits as letters/digits
    expect(ranges_of("[\\U0001F6]")).to eq([[48, 49], [54, 54], [70, 70], [85, 85]])
    # no \p{L} shorthand without braces
    expect { parse("\\pL") }.to raise_error(Rhoella::CldrError, /rule syntax error.*expected "\{"/)
  end
end
