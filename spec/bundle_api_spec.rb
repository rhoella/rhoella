# frozen_string_literal: true

require "rhoella"

# The bundle API surface the context behavior suite exercises
# (fluent-rs's has_message + the construction-error list): public
# messages only, partial messages counted, first definition winning
# with an Overriding record, and parser junk/degenerate shapes
# recorded — never silently accepted.
RSpec.describe Rhoella::Bundle do
  def bundle_with(source)
    described_class.new.add_resource(source)
  end

  describe "#has_message?" do
    it "is true for a message with a value and for attributes-only" do
      bundle = bundle_with("foo = Foo\nbar =\n    .attr = Bar Attr")
      expect(bundle.has_message?("foo")).to be(true)
      expect(bundle.has_message?("bar")).to be(true)
    end

    it "is false for terms and unknown ids" do
      bundle = bundle_with("foo = Foo\n-term = Term")
      expect(bundle.has_message?("-term")).to be(false)
      expect(bundle.has_message?("missing")).to be(false)
      expect(bundle.has_message?("-missing")).to be(false)
    end

    it "is false for junk and the degenerate no-value shapes" do
      bundle = bundle_with(<<~FTL)
        err1 =
        err2 = {}
        err3 =
            .attr =
      FTL
      expect(bundle.has_message?("err1")).to be(false)
      expect(bundle.has_message?("err2")).to be(false)
      expect(bundle.has_message?("err3")).to be(false)
    end

    it "counts a partial message whose broken attribute was dropped" do
      bundle = bundle_with(<<~FTL)
        err4 =
            .attr1 = Attr
            .attr2 = {}
      FTL
      expect(bundle.has_message?("err4")).to be(true)
      expect(bundle.format("err4", {}, "attr1")).to eq("Attr")
    end
  end

  describe "#errors" do
    it "stays empty for a clean resource" do
      expect(bundle_with("foo = Foo").errors).to be_empty
    end

    it "records Overriding and keeps the first definition on a duplicate id" do
      bundle = described_class.new.add_resource("key = Foo").add_resource("key = Bar")
      expect(bundle.format("key")).to eq("Foo")
      expect(bundle.errors.map(&:type)).to eq(["Overriding"])
    end

    it "records Overriding and keeps the first registration" do
      bundle = described_class.new
      bundle.register("SUM", ->(*args) { args.join("+") })
      bundle.register("SUM", ->(*args) { args.join("-") })
      bundle.add_resource("total = { SUM(1, 2) }")
      expect(bundle.format("total")).to eq("1+2")
      expect(bundle.errors.map(&:type)).to eq(["Overriding"])
    end

    it "records Parser errors for junk and degenerate entries" do
      bundle = bundle_with(<<~FTL)
        err1 =
        err2 = {}
        err3 =
            .attr =
        err4 =
            .attr1 = Attr
            .attr2 = {}
      FTL
      expect(bundle.errors.map(&:type)).to eq(["Parser"] * 4)
    end

    it "keeps direct Parser.parse calls error-free by default" do
      expect(Rhoella::Parser.parse("junk without an id line")).to be_empty
    end
  end
end
