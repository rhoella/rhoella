# frozen_string_literal: true

require "json"
require "spec_helper"

# The XLIFF 2.2 round-trip (rhoella/rhoella#464): the OASIS XLIFF Core
# 2.2 document with the Plural, Gender, and Select module pgs:1.0 —
# export from FTL / MessageFormat 2, import back to message source, the
# loss report, the committed corpus replay (testsuite/fuzz/xliff-corpus.json)
# and the vendored FTL corpus sweep.
RSpec.describe "Rhoella::Xliff (XLIFF 2.2 round-trip)" do
  corpus = JSON.parse(File.read(File.expand_path("../testsuite/fuzz/xliff-corpus.json", __dir__)))

  def export(source, **opts)
    Rhoella::Xliff.export(source, **opts)
  end

  def import(xml, **opts)
    Rhoella::Xliff.import(xml, **opts)
  end

  def format_ftl(source, id, params, attribute: nil)
    bundle = Rhoella::Bundle.new(locales: ["en-US"])
    bundle.add_resource(source)
    vars = params.transform_values(&:to_s)
    attribute ? bundle.format(id, vars, attribute) : bundle.format(id, vars)
  end

  def format_mf2(source, params)
    Rhoella::MF2.format(source, params, bidi_isolation: :none)
  end

  def pgs_switch(xml)
    xml[/pgs:switch="([^"]*)"/, 1]
  end

  def pgs_cases(xml)
    xml.scan(/pgs:case="([^"]*)"/).flatten
  end

  describe "the exported document" do
    it "is an XLIFF 2.2 Core document with the pgs:1.0 module namespace" do
      xml = export("greeting = Hello, { $who }!\n", format: :ftl).text
      expect(xml).to start_with(%(<?xml version="1.0" encoding="UTF-8"?>\n))
      expect(xml).to include(
        %(<xliff xmlns="urn:oasis:names:tc:xliff:document:2.2" xmlns:pgs="urn:oasis:names:tc:xliff:pgs:1.0" )
      )
      expect(xml).to include(%(version="2.2" srcLang="en">))
      expect(xml).to include(%(<file id="f1">))
      expect(xml).to include(%(<unit id="greeting" rh:format="ftl">))
      expect(xml).to include(%(<segment id="greeting-1">))
      expect(xml).to include(%(<source>Hello, <ph id="1" disp="$who"/>!</source>))
    end

    it "takes the file id, original, source and target languages from the options" do
      xml = export("a = Hi\n", format: :ftl, id: "doc", source_language: "fr", target_language: "de",
                                    original: "catalog.ftl").text
      expect(xml).to include(%(srcLang="fr" trgLang="de"))
      expect(xml).to include(%(<file id="doc" original="catalog.ftl">))
    end
    it "uses the id option as the unit id for an MF2 message (default m)" do
      expect(export("Hello {$who}", format: :mf2).text).to include(%(<unit id="m" rh:format="mf2">))
      expect(export("Hello {$who}", format: :mf2, id: "hello").text).to include(%(<unit id="hello" rh:format="mf2">))
    end

    it "writes one unit per message value, per attribute (msg.attr) and per term (-term)" do
      xml = export("msg = Value\n    .title = Title\n    .alt = Alt\n-term = Term\n", format: :ftl).text
      expect(xml.scan(/<unit id="([^"]*)"/).flatten).to eq(["msg", "msg.title", "msg.alt", "-term"])
    end

    it "exports an attribute-only message as attribute units" do
      xml = export("attr-only =\n    .title = T\n", format: :ftl).text
      expect(xml.scan(/<unit id="([^"]*)"/).flatten).to eq(["attr-only.title"])
      expect(import(xml, format: :ftl).text).to eq("attr-only =\n    .title = T\n")
    end

    it "turns the doc comments directly above an entry into a note" do
      xml = export("# Greeting shown on the home page\n# Second line\ngreeting = Hello\n", format: :ftl).text
      expect(xml).to include(
        %(      <notes>\n        <note appliesTo="source">Greeting shown on the home page\nSecond line</note>\n      </notes>\n)
      )
    end

    it "reports a comment not attached to a message as a note loss" do
      result = export("# orphan header\n\ngreeting = Hello\n", format: :ftl)
      expect(result.losses.map(&:category)).to eq(["comment-dropped"])
      expect(result.losses.first.severity).to eq(:note)
    end

    it "numbers the inline <ph> codes per unit and carries the expression source in disp" do
      xml = export("m = A { $a } B { NUMBER($n, minimumFractionDigits: 2) } C { -term } D { other.attr }\n",
                   format: :ftl).text
      expect(xml.scan(/<ph id="(\d+)" disp="([^"]*)"\/>/)).to eq(
        [["1", "$a"], ["2", "NUMBER($n, minimumFractionDigits: 2)"], ["3", "-term"], ["4", "other.attr"]]
      )
      xml2 = export("m = X { $a }\nm2 = Y { $b }\n", format: :ftl).text
      expect(xml2.scan(/<ph id="(\d+)"/).flatten).to eq(%w[1 1])
    end

    it "escapes XML markup in text and attribute values (including attribute newlines)" do
      xml = export("m = a < b & c > d { $q } \"quoted\"\n", format: :ftl).text
      expect(xml).to include("a &lt; b &amp; c &gt; d <ph id=\"1\" disp=\"$q\"/> \"quoted\"")
      opaque = "m = { msg ->\n    [a] A\n   *[b] B\n}\nmsg = M\n"
      xml2 = export(opaque, format: :ftl).text
      expect(xml2).to include("disp=\"{ msg -&gt; [a] A *[other] B }\"")
      expect(Rhoella::Xliff::Writer.attr_escape("a\nb\tc\"d&e")).to eq("a&#10;b&#9;c&quot;d&amp;e")
      expect(Rhoella::Xliff::Writer.text_escape("a\rb<c>&")).to eq("a&#13;b&lt;c&gt;&amp;")
    end

    it "refuses control characters XML 1.0 cannot represent, loudly" do
      expect { export("m = abc\u000Bdef\n", format: :ftl) }.to raise_error(Rhoella::Xliff::UnsupportedError, /control character/)
    end

    it "refuses a duplicate message id (XLIFF unit ids must be unique)" do
      expect { export("m = one\nm = two\n", format: :ftl) }.to raise_error(Rhoella::Xliff::UnsupportedError, /duplicate message id/)
    end

    it "returns a Result shaped like Rhoella::Migrate::Result" do
      result = export("m = Hi\n", format: :ftl)
      expect(result.format).to eq(:xliff)
      expect(result.id).to eq("f1")
      expect(result.losses?).to be(false)
      expect(result.to_h.keys).to eq(%w[format id text arguments losses])
    end
  end

  describe "the Plural, Gender, and Select module mapping" do
    it "maps a plural select to pgs:switch and pgs:case segments" do
      xml = export("m = { $count ->\n    [one] One item\n   *[other] { $count } items\n}\n", format: :ftl).text
      expect(pgs_switch(xml)).to eq("plural:count")
      expect(pgs_cases(xml)).to eq(%w[one other])
      expect(xml).to include(%(pgs:switch="plural:count"))
      expect(xml).to include(%(pgs:case="one"))
    end

    it "duplicates surrounding text into each arm's segment" do
      xml = export("m = You have { $n ->\n    [one] one file\n   *[other] { $n } files\n} in { $dir }.\n",
                   format: :ftl).text
      expect(pgs_switch(xml)).to eq("plural:n")
      # the same placeholder keeps the same id across segments
      expect(xml).to include("<source>You have one file in <ph id=\"1\" disp=\"$dir\"/>.</source>")
      expect(xml).to include("<source>You have <ph id=\"2\" disp=\"$n\"/> files in <ph id=\"1\" disp=\"$dir\"/>.</source>")
    end

    it "classifies the selector kind from the keys (plural, gender, select) with a kinds hint override" do
      gender = export("m = { $g ->\n    [feminine] She\n    [masculine] He\n   *[other] They\n}\n", format: :ftl).text
      expect(pgs_switch(gender)).to eq("gender:g")
      generic = export("m = { $k ->\n    [alpha] A\n   *[other] B\n}\n", format: :ftl).text
      expect(pgs_switch(generic)).to eq("select:k")
      ordinal = export("m = { $p ->\n    [one] 1st\n   *[other] th\n}\n", format: :ftl,
                       kinds: { "p" => :ordinal }).text
      expect(pgs_switch(ordinal)).to eq("ordinal:p")
      numeric = export("m = { $n ->\n    [0] none\n    [1] one\n   *[other] some\n}\n", format: :ftl).text
      expect(pgs_switch(numeric)).to eq("plural:n")
      expect(pgs_cases(numeric)).to eq(%w[0 1 other])
    end

    it "expands nested selects into the module's multi-selector tuple form" do
      src = "m = { $g ->\n    [male] He has { $n ->\n        [one] one thing\n       *[other] { $n } things\n    }\n" \
            "   *[other] They have { $n ->\n        [one] one thing\n       *[other] { $n } things\n    }\n}\n"
      xml = export(src, format: :ftl).text
      expect(pgs_switch(xml)).to eq("select:g plural:n")
      expect(pgs_cases(xml)).to eq(["male one", "male other", "other one", "other other"])
      imported = import(xml, format: :ftl).text
      [%w[male one], %w[male 3], ["x", "one"], %w[x 3]].each do |(g, n)|
        vars = { "g" => g, "n" => n }
        expect(format_ftl(imported, "m", vars)).to eq(format_ftl(src, "m", vars))
      end
    end

    it "maps a default arm whose literal key is not other to pgs:case other" do
      xml = export("m = { $n ->\n    [one] 1\n   *[fallback] rest\n}\n", format: :ftl).text
      expect(pgs_cases(xml)).to eq(%w[one other])
      imported = import(xml, format: :ftl).text
      expect(format_ftl(imported, "m", { "n" => "9" })).to eq("rest")
    end

    it "maps MF2 single and multi-selector .match to pgs switches" do
      plural = ".input {$count :number}\n.match $count\none {{one}}\n* {{many}}\n"
      xml = export(plural, format: :mf2).text
      expect(pgs_switch(xml)).to eq("plural:count")
      expect(pgs_cases(xml)).to eq(%w[one other])

      ordinal = ".input {$place :number select=ordinal}\n.match $place\none {{1st}}\n* {{th}}\n"
      expect(pgs_switch(export(ordinal, format: :mf2).text)).to eq("ordinal:place")

      string = ".input {$g :string}\n.match $g\n|feminine| {{She}}\n* {{They}}\n"
      expect(pgs_switch(export(string, format: :mf2).text)).to eq("select:g")

      multi = ".input {$c :number}\n.input {$g :string}\n.match $c $g\n" \
              "one |feminine| {{a}}\none * {{b}}\n* |feminine| {{c}}\n* * {{d}}\n"
      multi_xml = export(multi, format: :mf2).text
      expect(pgs_switch(multi_xml)).to eq("plural:c select:g")
      expect(pgs_cases(multi_xml)).to eq(["one feminine", "one other", "other feminine", "other other"])
      imported = import(multi_xml, format: :mf2).text
      [{ "c" => 1, "g" => "feminine" }, { "c" => 1, "g" => "x" },
       { "c" => 5, "g" => "feminine" }, { "c" => 5, "g" => "x" }].each do |v|
        expect(format_mf2(imported, v)).to eq(format_mf2(multi, v))
      end
    end

    it "keeps a select that pgs:1.0 cannot express as an opaque <ph> and records select-not-pgs" do
      # selector is a member reference, not a plain variable
      src = "m = { cfg.kind ->\n    [std] standard\n   *[alt] other\n}\ncfg = C\n    .kind = std\n"
      result = export(src, format: :ftl)
      expect(result.losses.map(&:category)).to eq(["select-not-pgs"])
      expect(pgs_switch(result.text)).to be_nil
      expect(result.text).to include(%(disp="{ cfg.kind -&gt; [std] standard *[other] other }"))
      imported = import(result.text, format: :ftl)
      expect(imported.losses).to eq([])
      expect(format_ftl(imported.text, "m", {})).to eq("standard")

      # a key with a space is not a pgs:case value
      spaced = export("m = { $k ->\n    [a b] X\n   *[other] Y\n}\n", format: :ftl)
      expect(spaced.losses.map(&:category)).to eq(["select-not-pgs"])
      expect(pgs_switch(spaced.text)).to be_nil

      # a term-attribute selector is not a variable
      term = export("m = { -brand.kind ->\n    [std] s\n   *[alt] a\n}\n-brand = B\n    .kind = std\n", format: :ftl)
      expect(term.losses.map(&:category)).to eq(["select-not-pgs"])
      expect(format_ftl(import(term.text, format: :ftl).text, "m", {})).to eq("s")
    end

    it "keeps a select whose default arm collides with an explicit other arm opaque" do
      result = export("m = { $k ->\n    [other] O\n   *[z] Z\n}\n", format: :ftl)
      expect(result.losses.map(&:category)).to eq(["select-not-pgs"])
      imported = import(result.text, format: :ftl).text
      expect(format_ftl(imported, "m", { "k" => "other" })).to eq("O")
      expect(format_ftl(imported, "m", { "k" => "z" })).to eq("Z")
    end

    it "keeps an expansion beyond the segment cap opaque with pgs-expansion-cap" do
      inner = (0..9).map { |j| "[k#{j}] #{j}" }.join(" ") + " *[other] o"
      src = "m = { $a -> " + (0..9).map { |i| "[v#{i}] { $b -> #{inner} }" }.join(" ") + " *[other] z }\n"
      result = export(src, format: :ftl)
      expect(result.losses.map(&:category)).to eq(["pgs-expansion-cap"])
      expect(pgs_switch(result.text)).to be_nil
      imported = import(result.text, format: :ftl).text
      to_ftl = Rhoella::Bundle.new(locales: ["en-US"])
      to_ftl.add_resource(imported)
      expect(to_ftl.format("m", { "a" => "v1", "b" => "k2" })).to eq("2")
    end

    it "keeps a nested select repeating the same variable opaque with select-repeated-variable" do
      src = "m = { $a ->\n    [x] { $a ->\n        [p] P\n       *[q] Q\n    }\n" \
            "   *[y] { $a ->\n        [p] R\n       *[q] S\n    }\n}\n"
      result = export(src, format: :ftl)
      expect(result.losses.map(&:category)).to eq(["select-repeated-variable"])
      expect(pgs_switch(result.text)).to be_nil
    end

    it "keeps a nested select whose tuple arity differs between arms opaque with select-tuple-mismatch" do
      src = "m = { $a ->\n    [x] { $b ->\n        [p] P\n       *[q] Q\n    }\n   *[y] Y\n}\n"
      result = export(src, format: :ftl)
      expect(result.losses.map(&:category)).to eq(["select-tuple-mismatch"])
      expect(pgs_switch(result.text)).to be_nil
      imported = import(result.text, format: :ftl).text
      expect(format_ftl(imported, "m", { "a" => "x", "b" => "p" })).to eq("P")
      expect(format_ftl(imported, "m", { "a" => "y" })).to eq("Y")
    end
  end

  describe "import" do
    it "rebuilds the select expression from pgs:switch and pgs:case" do
      xml = export("m = { $n ->\n    [one] one\n   *[other] many\n}\n", format: :ftl).text
      imported = import(xml, format: :ftl)
      expect(imported.format).to eq(:ftl)
      expect(imported.losses).to eq([])
      expect(imported.text).to eq("m = { $n -> [one] one *[other] many }\n")
    end

    it "prefers <target> when present and falls back to <source>; translation: :source reads the source" do
      xml = export("m = Hello { $who }\n", format: :ftl, target_language: "fr").text
      translated = xml.sub("</source>", "</source><target>Bonjour { $who }</target>")
      expect(import(translated, format: :ftl).text).to include("Bonjour")
      expect(import(translated, format: :ftl, translation: :source).text).to eq("m = Hello { $who }\n")
    end

    it "keeps a <ph> in a translated <target> as a placeable" do
      xml = export("m = Hello { $who }\n", format: :ftl).text
      translated = xml.sub(
        %(<source>Hello <ph id="1" disp="$who"/></source>),
        %(<source>Hello <ph id="1" disp="$who"/></source><target>Bonjour <ph id="1" disp="$who"/></target>)
      )
      imported = import(translated, format: :ftl).text
      expect(imported).to eq("m = Bonjour { $who }\n")
    end

    it "reads foreign shapes: originalData/dataRefStart, <ph>code</ph>, groups, other namespaces, CDATA" do
      xml = export("m = Hi { $who }\n", format: :ftl).text
      data_ref = xml.sub(
        %(<ph id="1" disp="$who"/>),
        %(<ph id="1" dataRefStart="d1"/>)
      ).sub(
        "      <segment",
        "      <originalData>\n        <data id=\"d1\">$who</data>\n      </originalData>\n      <segment"
      )
      expect(import(data_ref, format: :ftl).text).to eq("m = Hi { $who }\n")

      ph_text = xml.sub(%(<ph id="1" disp="$who"/>), %(<ph id="1">$who</ph>))
      expect(import(ph_text, format: :ftl).text).to eq("m = Hi { $who }\n")

      grouped = xml.sub(
        "    <unit id=\"m\"",
        "    <group id=\"g1\">\n    <unit id=\"m\""
      ).sub("    </unit>\n  </file>", "    </unit>\n    </group>\n  </file>")
      expect(import(grouped, format: :ftl).text).to eq("m = Hi { $who }\n")

      foreign = xml.sub(
        %(      <segment id="m-1">),
        %(      <mda:metadata xmlns:mda="urn:oasis:names:tc:xliff:metadata:2.0">\n        <mda:metaGroup/>\n      </mda:metadata>\n      <segment id="m-1">)
      )
      expect(import(foreign, format: :ftl).text).to eq("m = Hi { $who }\n")

      cdata = xml.sub("<source>Hi <ph id=\"1\" disp=\"$who\"/></source>",
                      "<source><![CDATA[Hi <there>]]> <ph id=\"1\" disp=\"$who\"/></source>")
      expect(import(cdata, format: :ftl).text).to include("Hi <there>")
    end

    it "accepts XLIFF versions 2.0 and 2.1" do
      xml = export("m = Hi\n", format: :ftl).text
      expect(import(xml.sub(%(version="2.2"), %(version="2.0")), format: :ftl).text).to eq("m = Hi\n")
      expect(import(xml.sub(%(version="2.2"), %(version="2.1")), format: :ftl).text).to eq("m = Hi\n")
    end

    it "returns an empty source for a document with no units (an empty or comment-only FTL file)" do
      expect(import(export("", format: :ftl).text, format: :ftl).text).to eq("")
      expect(import(export("# just a comment\n", format: :ftl).text, format: :ftl).text).to eq("")
    end

    it "round-trips a doc comment back into a comment above the message" do
      xml = export("# Greeting\nm = Hello\n", format: :ftl).text
      expect(import(xml, format: :ftl).text).to eq("# Greeting\nm = Hello\n")
    end

    it "refuses a document exported from the other format" do
      ftl_xml = export("m = Hi\n", format: :ftl).text
      expect { import(ftl_xml, format: :mf2) }.to raise_error(Rhoella::Xliff::UnsupportedError, /cross-format/)
      mf2_xml = export("Hi", format: :mf2).text
      expect { import(mf2_xml, format: :ftl) }.to raise_error(Rhoella::Xliff::UnsupportedError, /cross-format/)
    end

    it "requires exactly one unit for an MF2 import" do
      xml = export("Hi", format: :mf2).text
      two_units = xml.sub("</unit>", "</unit>\n    <unit id=\"m2\"><segment><source>X</source></segment></unit>")
      expect { import(two_units, format: :mf2) }.to raise_error(Rhoella::Xliff::UnsupportedError, /exactly one/)
    end
  end

  describe "errors" do
    it "raises ParseError for malformed XML and non-XLIFF-2.x roots" do
      expect { import("<xliff", format: :ftl) }.to raise_error(Rhoella::Xliff::ParseError)
      expect { import("<foo/>", format: :ftl) }.to raise_error(Rhoella::Xliff::ParseError, /not an XLIFF 2.x/)
      expect { import(%(<xliff xmlns="urn:x" version="2.2"/>), format: :ftl) }.to raise_error(Rhoella::Xliff::ParseError)
    end

    it "raises ParseError for structural violations" do
      xml = export("m = Hi\n", format: :ftl).text
      dup = xml.sub("</unit>", "</unit>\n    <unit id=\"m\"><segment><source>X</source></segment></unit>")
      expect { import(dup, format: :ftl) }.to raise_error(Rhoella::Xliff::ParseError, /duplicate unit id/)
      no_source = xml.sub(%(<source>Hi</source>), "")
      expect { import(no_source, format: :ftl) }.to raise_error(Rhoella::Xliff::ParseError, /no <source>/)
      case_no_switch = xml.sub(%(<segment id="m-1">), %(<segment id="m-1" pgs:case="one">))
      expect { import(case_no_switch, format: :ftl) }.to raise_error(Rhoella::Xliff::ParseError, /no pgs:switch/)
      bad_switch = export("m = { $n ->\n    [one] a\n   *[other] b\n}\n", format: :ftl).text
                      .sub(%(pgs:switch="plural:n"), %(pgs:switch="bogus:n"))
      expect { import(bad_switch, format: :ftl) }.to raise_error(Rhoella::Xliff::ParseError, /invalid pgs:switch/)
      bad_case = export("m = { $n ->\n    [one] a\n   *[other] b\n}\n", format: :ftl).text
                    .sub(%(pgs:case="other"), %(pgs:case="other extra"))
      expect { import(bad_case, format: :ftl) }.to raise_error(Rhoella::Xliff::ParseError, /value\(s\) for 1 selector/)
    end

    it "raises UnsupportedError for constructs outside the subset" do
      xml = export("m = Hi { $who }\n", format: :ftl).text
      expect { import(xml.sub(%(version="2.2"), %(version="1.2")), format: :ftl) }
        .to raise_error(Rhoella::Xliff::UnsupportedError, /unsupported XLIFF version/)
      expect { import(%(<!DOCTYPE xliff>) + xml, format: :ftl) }
        .to raise_error(Rhoella::Xliff::ParseError, /DOCTYPE/)
      pc = xml.sub(%(<ph id="1" disp="$who"/>), %(<pc id="1">x</pc>))
      expect { import(pc, format: :ftl) }.to raise_error(Rhoella::Xliff::UnsupportedError, /<pc>/)
      mrk = xml.sub(%(<ph id="1" disp="$who"/>), %(<mrk mtype="term">x</mrk>))
      expect { import(mrk, format: :ftl) }.to raise_error(Rhoella::Xliff::UnsupportedError, /<mrk>/)
      ignorable = xml.sub("</unit>", %(<ignorable><source> </source></ignorable></unit>))
      expect { import(ignorable, format: :ftl) }.to raise_error(Rhoella::Xliff::UnsupportedError, /<ignorable>/)
    end

    it "refuses MF2 constructs without a lossless representation" do
      expect { export(".local $x = {|a|}\n{{Hi {$x}}}", format: :mf2) }
        .to raise_error(Rhoella::Xliff::UnsupportedError, /declarations/)
      both = ".input {$n :number}\n.match $n\none {{A}}\nother {{B}}\n* {{C}}\n"
      expect { export(both, format: :mf2) }
        .to raise_error(Rhoella::Xliff::UnsupportedError, /explicit key "other" and a \* catch-all/)
    end

    it "raises SyntaxError for unparseable sources" do
      expect { export("junk line\n", format: :ftl) }.to raise_error(Rhoella::Xliff::SyntaxError, /parse errors/)
      expect { export("{{ unclosed", format: :mf2) }.to raise_error(Rhoella::Xliff::SyntaxError, /MF2 source/)
    end

    it "validates the options" do
      expect { export("m = Hi\n", format: :xml) }.to raise_error(ArgumentError, /format must be ftl or mf2/)
      expect { export("m = Hi\n", format: :ftl, kinds: { "n" => :bogus }) }.to raise_error(ArgumentError, /kind/)
      expect { import("<x/>", format: :ftl, translation: :both) }.to raise_error(ArgumentError, /translation/)
    end
  end

  describe "the committed corpus (testsuite/fuzz/xliff-corpus.json)" do
    it "covers the FTL and MF2 feature matrix" do
      names = corpus["cases"].map { |entry| entry["name"] }
      expect(corpus["cases"].length).to eq(26)
      expect(names).to include(
        "ftl/plain", "ftl/plural", "ftl/gender", "ftl/nested-select", "ftl/opaque-selector",
        "mf2/simple", "mf2/plural", "mf2/ordinal", "mf2/multi-selector"
      )
    end

    corpus["cases"].each do |entry|
      it "replays #{entry['name']}" do
        fmt = entry["format"].to_sym
        exported = Rhoella::Xliff.export(entry["source"], format: fmt, kinds: entry["kinds"])
        expect(exported.losses.map(&:category)).to eq(entry.dig("expect", "losses"))
        expect(exported.text[/pgs:switch="([^"]*)"/, 1]).to eq(entry.dig("expect", "pgs_switch"))
        expect(exported.text.scan(/pgs:case="([^"]*)"/).flatten).to eq(entry.dig("expect", "pgs_cases"))

        imported = Rhoella::Xliff.import(exported.text, format: fmt)
        expect(imported.losses).to eq([])

        outputs = entry["params"].map do |params|
          if fmt == :ftl
            format_ftl(imported.text, entry["id"], params, attribute: entry["attribute"])
          else
            format_mf2(imported.text, params)
          end
        end
        expect(outputs).to eq(entry.dig("expect", "outputs"))
      end
    end
  end

  describe "the vendored FTL corpus" do
    it "round-trips every parseable file (or refuses it loudly) with the canonical AST preserved" do
      files = Dir.glob(File.expand_path("../testsuite/**/*.ftl", __dir__)).sort
      ok = 0
      refused = 0
      parse_skips = 0
      mismatches = []
      files.each do |file|
        source = File.read(file)
        before = canonical_signature(source)
        if before.nil?
          parse_skips += 1
          next
        end
        begin
          exported = Rhoella::Xliff.export(source, format: :ftl, source_language: "en")
          imported = Rhoella::Xliff.import(exported.text, format: :ftl)
          after = canonical_signature(imported.text)
          if after == before
            ok += 1
          else
            mismatches << file
          end
        rescue Rhoella::Xliff::UnsupportedError
          refused += 1
        end
      end
      expect(files.length).to eq(129)
      expect(parse_skips).to eq(68)
      expect(ok).to eq(55)
      expect(refused).to eq(6)
      expect(mismatches).to eq([])
    end
  end

  def canonical_signature(source)
    sink = []
    messages = Rhoella::Parser.parse(source, errors: sink)
    return nil unless sink.empty?

    messages.map do |message|
      pattern = message.pattern ? Rhoella::Xliff::Ftl.canonical_elements(message.pattern) : nil
      attrs = message.attributes.map { |name, els| [name, Rhoella::Xliff::Ftl.canonical_elements(els)] }
      [message.id, pattern, attrs]
    end
  end
end
