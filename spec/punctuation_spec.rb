# frozen_string_literal: true

require "digest"
require "fileutils"
require "json"
require "tmpdir"

# The punctuation profiles (rhoella#90): construct-typed l10n config, read
# from the real sealed data — no doubles, no fixtures of our own making.
#
# The byte expectations below are the CENSUS values, each counted in the
# primary source (see profiles/punctuation/*.yml): the Japanese ones in the
# JIS Z 8301:2019 semantic/presentation XML and the 公用文 建議 + 解説 text,
# the Chinese ones in the scanned print of GB/T 15834—2011. A profile that
# drifts one code point fails here.
RSpec.describe Rhoella::Punctuation do
  let(:jis) { Rhoella.punctuation("ja") }
  let(:koumbun) { Rhoella.punctuation("ja", variant: :koumbun) }
  let(:gbt) { Rhoella.punctuation("zh-CN") }

  def marks(profile, construct)
    profile.dig("constructs", construct, "levels").map { |level| [level["open"], level["close"]] }
  end

  it "verifies every profile against the seal" do
    expect(described_class.verify!).to be(true)
    expect(described_class.locales).to eq(["ara-Arab", "deu-Latn", "eng-Latn",
                                           "est-Latn", "fra-Latn", "jpn-Jpan",
                                           "rus-Cyrl", "spa-Latn", "zho-Hans",
                                           "zho-Hant-HK", "zho-Hant-TW"])
  end

  it "carries the full construct inventory in every variant" do
    [jis, koumbun, gbt].each do |variant|
      expect(variant["constructs"].keys).to contain_exactly(*described_class::CONSTRUCTS)
    end
  end

  it "resolves the locale aliases and the subtag ladder" do
    expect(Rhoella.punctuation("ja-JP")).to eq(jis)
    expect(Rhoella.punctuation("zh")).to eq(gbt)
    expect(Rhoella.punctuation("zh-Hans-CN")).to eq(gbt)
    expect(described_class.variants("ja")).to eq(["jis", "koumbun"])
    expect(described_class.variants("zh")).to eq(["gbt15834"])
  end

  it "returns deep-frozen data a renderer cannot mutate" do
    expect(jis).to be_frozen
    expect(jis.dig("constructs", "quote", "levels")).to be_frozen
    expect(jis.dig("constructs", "quote", "levels", 0, "open")).to be_frozen
  end

  describe "the Japanese reading comma — the two traditions disagree" do
    it "jis: FULLWIDTH COMMA U+FF0C, never IDEOGRAPHIC COMMA" do
      expect(jis.dig("constructs", "pause", "clause")).to eq("\u{FF0C}")
      expect(jis.dig("constructs", "pause", "clause").ord).to eq(0xFF0C)
      expect(jis.dig("constructs", "unused_marks").map { |m| m["mark"] }).to include("\u{3001}")
    end

    it "koumbun: IDEOGRAPHIC COMMA U+3001 in principle, FULLWIDTH COMMA allowed" do
      expect(koumbun.dig("constructs", "pause", "clause")).to eq("\u{3001}")
      expect(koumbun.dig("constructs", "pause", "horizontal_alternative")).to eq("\u{FF0C}")
      expect(koumbun.dig("constructs", "pause", "horizontal_alternative_rule")).to include("統一")
    end
  end

  describe "quotes — golden for the quote construct" do
    it "jis: the double quotation pair, corner brackets forbidden" do
      expect(marks(jis, "quote")).to eq([["\u{201C}", "\u{201D}"]])
      forbidden = jis.dig("constructs", "forbidden_marks").map { |m| m["mark"] }
      expect(forbidden).to eq(["\u{FF1B}", "\u{300C}", "\u{300D}"])
      expect(forbidden.last(2)).to eq(["\u{300C}", "\u{300D}"]) # かぎ括弧 is forbidden
    end

    it "koumbun: corner brackets, white corner brackets nested" do
      expect(marks(koumbun, "quote")).to eq([["\u{300C}", "\u{300D}"], ["\u{300E}", "\u{300F}"]])
      expect(koumbun.dig("constructs", "quote", "reuse_same_form")).to be(true)
    end

    it "zh-CN: double outside, single inside" do
      expect(marks(gbt, "quote")).to eq([["\u{201C}", "\u{201D}"], ["\u{2018}", "\u{2019}"]])
      expect(gbt.dig("constructs", "quote", "paragraph_span", "multi_paragraph"))
        .to eq("opening_each_paragraph_closing_once")
    end
  end

  describe "nesting — golden for the parenthetical construct" do
    it "jis climbs a ladder: round, square, tortoise shell" do
      expect(marks(jis, "parenthetical")).to eq(
        [["\u{FF08}", "\u{FF09}"], ["\u{FF3B}", "\u{FF3D}"], ["\u{3014}", "\u{3015}"]]
      )
      expect(jis.dig("constructs", "parenthetical", "reuse_same_form")).to be(false)
    end

    it "koumbun reuses the round pair at every depth" do
      expect(marks(koumbun, "parenthetical")).to eq([["\u{FF08}", "\u{FF09}"]])
      expect(koumbun.dig("constructs", "parenthetical", "reuse_same_form")).to be(true)
      expect(koumbun.dig("constructs", "parenthetical", "nesting_example")).to include("26（2014）")
      expect(koumbun.dig("constructs", "unused_marks").map { |m| m["mark"] }).to include("\u{FF3B}")
    end

    it "koumbun carries the lenticular pair for items and emphasis" do
      roles = koumbun.dig("constructs", "parenthetical", "roles")
      expect(roles.map { |role| [role["open"], role["close"]] }).to eq([["\u{3010}", "\u{3011}"]])
    end

    it "carries the full core pause role set in every variant (rhoella#134)" do
    core = %w[clause_boundary parallel_clauses word_boundary enumerated_items itemized_items]
    Dir.glob(File.expand_path("../profiles/punctuation/*.yml", __dir__)).sort.each do |path|
      data = YAML.safe_load(File.read(path))
      data["variants"].each do |name, variant|
        roles = variant.dig("constructs", "pause", "roles") || {}
        expect(roles.keys & core).to match_array(core), "#{data['locale']}/#{name} pause roles"
      end
    end
  end

  it "binds the running and itemized enumerations to the marks the traditions name" do
    # The #134 split: a RUNNING enumeration is the 顿号/中点/comma; an
    # ITEMIZED enumeration is the 分号/semicolon family. Japanese has no
    # semicolon — both its clause-level roles point at the reading comma.
    expect(Rhoella.punctuation("zho-Hans").dig("constructs", "pause", "roles", "enumerated_items"))
      .to eq("word")
    expect(Rhoella.punctuation("zho-Hans").dig("constructs", "pause", "roles", "itemized_items"))
      .to eq("clause_separator")
    expect(Rhoella.punctuation("zho-Hant-TW").dig("constructs", "pause", "roles", "enumerated_items"))
      .to eq("word")
    expect(Rhoella.punctuation("ja").dig("constructs", "pause", "roles", "enumerated_items"))
      .to eq("word")
    expect(Rhoella.punctuation("ja").dig("constructs", "pause", "roles", "itemized_items"))
      .to eq("clause")
    expect(Rhoella.punctuation("en").dig("constructs", "pause", "roles", "enumerated_items"))
      .to eq("word")
    expect(Rhoella.punctuation("en").dig("constructs", "pause", "roles", "itemized_items"))
      .to eq("clause")
  end

  it "binds every standard pause role explicitly in every variant — dereference or nil (rhoella#158)" do
    # The optional set is never omitted: an engine reads roles[key] and gets
    # either a mark key or nil ("not used here"), never "not modelled yet".
    pause_roles = %w[clause_boundary reading_comma parallel_clauses word_boundary
                     enumerated_items itemized_items ordinal_after list_item_open
                     foreign_name_separator]
    Dir.glob(File.expand_path("../profiles/punctuation/*.yml", __dir__)).sort.each do |path|
      data = YAML.safe_load(File.read(path))
      data["variants"].each do |name, variant|
        pause = variant.dig("constructs", "pause")
        roles = pause["roles"]
        expect(roles.keys.sort).to eq(pause_roles.sort),
          "#{data['locale']}/#{name}: the standard pause vocabulary must be fully bound"
        roles.each do |role, target|
          next if target.nil?

          expect(pause[target]).to(be_a(String).and(satisfy { |s| !s.empty? }),
            "#{data['locale']}/#{name}: pause.roles.#{role} -> #{target} unresolved")
        end
      end
    end
  end

  it "binds the range, dash, ellipsis and boundary-spacing roles explicitly (rhoella#158)" do
    range_roles = %w[numeric_range related_item_span compound_name word_internal_join]
    Dir.glob(File.expand_path("../profiles/punctuation/*.yml", __dir__)).sort.each do |path|
      data = YAML.safe_load(File.read(path))
      data["variants"].each do |name, variant|
        constructs = variant["constructs"]
        range = constructs["range"]
        expect(range["roles"].keys & range_roles).to match_array(range_roles),
          "#{data['locale']}/#{name}: the canonical range roles must be bound"
        range["roles"].each do |role, form|
          next if form.nil?

          mark = range.dig("forms", form) || range["mark"]
          mark = mark["mark"] if mark.is_a?(Hash)
          expect(mark).to(be_a(String).and(satisfy { |s| !s.empty? }),
            "#{data['locale']}/#{name}: range.roles.#{role} -> #{form} unresolved")
        end
        expect(constructs.dig("dash", "roles")).to have_key("flow_break")
        expect(constructs.dig("ellipsis", "roles")).to have_key("omission")
        expect(constructs.dig("boundary_spacing", "roles")).to have_key("cjk_latin_separator")
      end
    end
  end

  it "binds the isodoc pack keys to the marks the traditions name (rhoella#158)" do
    # enum-comma -> pause.roles.enumerated_items: ja's pack byte ，diverges;
    # JIS H.4.2.4 prescribes the 中点 between parallel items.
    expect(Rhoella.punctuation("en").dig("constructs", "pause", "word")).to eq(",")
    expect(Rhoella.punctuation("ja").dig("constructs", "pause", "word")).to eq("・")
    expect(Rhoella.punctuation("zh-CN").dig("constructs", "pause", "word")).to eq("、")
    # number-en-dash / en-dash -> range.roles.numeric_range / related_item_span
    en_range = Rhoella.punctuation("en").dig("constructs", "range")
    expect(en_range.dig("roles", "numeric_range")).to eq("one_char")
    expect(en_range.dig("roles", "related_item_span")).to eq("one_char")
    expect(en_range["no_spaces"]).to be(true)
    expect(Rhoella.punctuation("ja").dig("constructs", "range", "roles", "numeric_range")).to eq("wave")
    expect(Rhoella.punctuation("zh-CN").dig("constructs", "range", "roles", "numeric_range")).to eq("wave")
    expect(Rhoella.punctuation("zh-Hant-TW").dig("constructs", "range", "roles", "numeric_range")).to eq("em_dash")
    expect(Rhoella.punctuation("zh-Hant-TW").dig("constructs", "range", "roles", "related_item_span")).to eq("em_dash")
    # em-dash -> dash.roles.flow_break: JIS prescribes no dash construct —
    # the explicit absence, never an omission.
    expect(Rhoella.punctuation("en").dig("constructs", "dash", "mark")).to eq("—")
    expect(Rhoella.punctuation("zh-CN").dig("constructs", "dash", "mark")).to eq("——")
    expect(Rhoella.punctuation("ja").dig("constructs", "dash", "roles", "flow_break")).to be_nil
    expect(Rhoella.punctuation("ja", variant: :koumbun).dig("constructs", "dash", "roles", "flow_break")).to eq("mark")
    # ellipse -> ellipsis.roles.omission
    expect(Rhoella.punctuation("zh-CN").dig("constructs", "ellipsis", "mark")).to eq("……")
    expect(Rhoella.punctuation("ja").dig("constructs", "ellipsis", "roles", "omission")).to eq("mark")
    # cjk-latin-separator -> boundary_spacing.roles.cjk_latin_separator
    expect(Rhoella.punctuation("zh-CN").dig("constructs", "boundary_spacing", "roles", "cjk_latin_separator")).to be_nil
    expect(Rhoella.punctuation("en").dig("constructs", "boundary_spacing", "roles", "cjk_latin_separator")).to be_nil
    ja_rule = Rhoella.punctuation("ja").dig("constructs", "boundary_spacing", "rules")
      &.find { |r| r["between"] == %w[cjk latin] }
    expect(ja_rule["gap"]).to eq("aki") # a typeset gap — never the pack's U+2005 character
  end

  it "zh-CN assigns forms to roles and avoids nesting the same form" do
      expect(marks(gbt, "parenthetical")).to eq([["\u{FF08}", "\u{FF09}"]])
      expect(gbt.dig("constructs", "parenthetical", "nesting_avoided")).to be(true)
      expect(gbt.dig("constructs", "parenthetical", "nesting_rule")).to eq("different_forms_combined")
      roles = gbt.dig("constructs", "parenthetical", "roles")
      expect(roles.map { |role| [role["open"], role["close"]] }).to eq(
        [["\u{FF3B}", "\u{FF3D}"], ["\u{3014}", "\u{3015}"], ["\u{3010}", "\u{3011}"]]
      )
      expect(roles[1]["example"]).to eq("国发〔2011〕3号文件")
      expect(roles[2]["example"]).to eq("【新华社南京消息】")
    end
  end

  describe "terminator placement — golden for the period and the bracket" do
    it "jis scopes the sentence: list items and parallel names take no period" do
      expect(jis.dig("constructs", "sentence", "marks", "declarative")).to eq("\u{3002}")
      expect(jis.dig("constructs", "sentence", "omitted_in"))
        .to eq(["list_item", "example_heading", "parallel_names"])
    end

    it "koumbun places the period by the scope of the bracket" do
      terminator = koumbun.dig("constructs", "parenthetical", "terminator")
      expect(terminator["sentence_ends_inside"]).to eq("inside")
      expect(terminator["bracket_at_sentence_end"]).to eq(
        "partial_annotation" => "outside", "whole_text_annotation" => "inside",
        "multiple_sentences" => "inside"
      )
      expect(terminator["exceptions"]).to include("quotation", "noun_ending_sentence")
    end

    it "zh-CN carries the three moods and the stacked pair" do
      marks_by_mood = gbt.dig("constructs", "sentence", "marks")
      expect(marks_by_mood).to eq(
        "declarative" => "\u{3002}", "interrogative" => "\u{FF1F}", "exclamatory" => "\u{FF01}"
      )
      expect(gbt.dig("constructs", "sentence", "stacking", "interrogative_exclamatory"))
        .to eq("\u{FF1F}\u{FF01}")
      expect(gbt.dig("constructs", "sentence", "stacking", "max_repeat")).to eq(3)
    end
  end

  describe "boundary-class spacing — golden for the gap between classes" do
    def gap_for(profile, pair)
      profile.dig("constructs", "boundary_spacing", "rules")
             .find { |rule| rule["between"] == pair }["gap"]
    end

    it "jis: a real space before a unit symbol, none before a plane-angle symbol, aki before a label" do
      expect(gap_for(jis, %w[numeral unit_symbol])).to eq("space")
      expect(gap_for(jis, %w[numeral plane_angle_symbol])).to eq("none")
      expect(gap_for(jis, %w[numeral cjk_label])).to eq("aki")
      expect(jis.dig("constructs", "boundary_spacing", "numeral_group_separator", "mark")).to eq(" ")
      expect(jis.dig("constructs", "boundary_spacing", "numeral_group_separator", "forbidden")).to eq("\u{FF0C}")
    end

    it "koumbun: no space before ％ ℃ ￥ ＄, ASCII commas grouping" do
      expect(gap_for(koumbun, %w[numeral fullwidth_unit_sign])).to eq("none")
      rule = koumbun.dig("constructs", "boundary_spacing", "rules")
                     .find { |r| r["between"] == %w[numeral fullwidth_unit_sign] }
      expect(rule["signs"]).to eq(["\u{FF05}", "\u{2103}", "\u{FFE5}", "\u{FF04}"])
      expect(koumbun.dig("constructs", "boundary_spacing", "numeral_group_separator", "mark")).to eq(",")
    end

    it "zh-CN: no space beside a full-width mark; numeral-unit spacing is not prescribed" do
      expect(gap_for(gbt, %w[cjk fullwidth_mark])).to eq("none")
      expect(gap_for(gbt, %w[numeral unit_symbol])).to eq("unspecified")
      expect(gap_for(gbt, %w[arabic_numeral interpunct])).to eq("none")
    end
  end

  describe "the rest of the zh-CN inventory" do
    it "carries every mark of GB/T 15834 clause 4 byte-exactly" do
      c = gbt["constructs"]
      expect(c.dig("pause", "word")).to eq("\u{3001}")     # 顿号
      expect(c.dig("pause", "clause_separator")).to eq("\u{FF1B}") # 分号
      expect(c.dig("label", "colon")).to eq("\u{FF1A}")     # 冒号
      expect(c.dig("ellipsis", "mark")).to eq("\u{2026}\u{2026}")  # 省略号 = two cells
      expect(c.dig("dash", "mark")).to eq("\u{2014}\u{2014}")      # 破折号 = two cells
      expect(c.dig("separator", "mark")).to eq("\u{00B7}")   # 间隔号
      expect(c.dig("emphasis", "mark")).to eq("\u{FF0E}")    # 着重号
      expect(c.dig("slash", "mark")).to eq("\u{002F}")       # 分隔号
      expect(marks(gbt, "title")).to eq([["\u{300A}", "\u{300B}"], ["\u{3008}", "\u{3009}"]])
      expect(c.dig("range", "forms")).to eq(
        "short" => "\u{002D}", "one_char" => "\u{2014}", "wave" => "\u{FF5E}"
      )
      expect(c.dig("range", "roles", "numeric_range")).to eq("wave")
      expect(c.dig("range", "roles", "related_item_span")).to eq("one_char")
      expect(c.dig("title", "vertical_form")).to eq("\u{FE4F}")
    end

    it "records the clause-5 position and width rules as typesetting data" do
      position = gbt.dig("constructs", "position")
      expect(position["widths"]["dash"]).to eq(2)
      expect(position["widths"]["ellipsis"]).to eq(2)
      expect(position["widths"]["interpunct"]).to eq(0.5)
      expect(position["opening_may_not_end_line"]).to eq(["quote", "parenthetical", "title"])
      expect(position["vertical_writing"]["parenthetical"]["marks"]).to eq(["\u{FE35}", "\u{FE36}"])
      expect(position["vertical_writing"]["quote"]["double"]).to eq(["\u{FE41}", "\u{FE42}"])
    end
  end

  describe "references — the two traditions" do
    it "jis forbids page references and brackets a bibliography number in ASCII" do
      reference = jis.dig("constructs", "reference")
      expect(reference.dig("page", "allowed")).to be(false)
      expect(reference.dig("bibliography", "number_brackets")).to eq(["[", "]"])
      expect(reference.dig("standard", "number_year_separator")).to eq(":")
      expect(reference.dig("in_document", "clause")).to include("箇条 {n} による。")
    end

    it "koumbun cites by page in tortoise-shell brackets" do
      reference = koumbun.dig("constructs", "reference", "page")
      expect(reference["allowed"]).to be(true)
      expect(reference["form"]).to eq("〔p.{first}～{last} 参照〕")
      expect(reference["prefix"]).to eq("p.")
      expect(reference["word"]).to eq("参照")
    end
  end

  describe "the Traditional Chinese profiles — Taiwan and Hong Kong" do
    let(:tw) { Rhoella.punctuation("zho-Hant-TW") }
    let(:hk_trad) { Rhoella.punctuation("zho-Hant-HK") }
    let(:hk_en) { Rhoella.punctuation("zho-Hant-HK", variant: :english_influenced) }

    it "carries the census: Taiwan quotes are corner brackets, single outer — the reverse of GB/T" do
      forms = tw.dig("constructs", "quote", "forms")
      corner = forms["corner"]["levels"]
      expect(corner.map { |l| [l["open"], l["close"]] })
        .to eq([["\u{300C}", "\u{300D}"], ["\u{300E}", "\u{300F}"]])
      expect(corner[0]["role"]).to eq("outer")
      expect(forms.keys).to eq(["corner"]) # the handbook carries one form
    end

    it "carries the census: Hong Kong Traditional is corner single-outer; the English-influenced variant is curly double-outer" do
      trad = hk_trad.dig("constructs", "quote", "forms")["corner"]["levels"]
      expect(trad.map { |l| [l["open"], l["close"]] })
        .to eq([["\u{300C}", "\u{300D}"], ["\u{300E}", "\u{300F}"]])
      expect(trad[0]["role"]).to eq("outer")
      curly = hk_en.dig("constructs", "quote", "forms")["curly"]["levels"]
      expect(curly.map { |l| [l["open"], l["close"]] })
        .to eq([["\u{201C}", "\u{201D}"], ["\u{2018}", "\u{2019}"]])
      expect(curly[0]["role"]).to eq("outer")
      expect(hk_trad.dig("constructs", "quote", "default_form")).to eq("corner")
      expect(hk_en.dig("constructs", "quote", "default_form")).to eq("curly")
    end

    it "carries the census: the dash is the bar pair U+2500 in every variant, never the em dash" do
      expect(tw.dig("constructs", "dash", "mark")).to eq("\u{2500}" * 2)
      expect(hk_trad.dig("constructs", "dash", "mark")).to eq("\u{2500}" * 2)
      expect(hk_en.dig("constructs", "dash", "mark")).to eq("\u{2500}" * 2)
    end

    it "carries the census: Taiwan's interpunct is FULLWIDTH FULL STOP U+FF0E, Hong Kong's the GB/T middle dot" do
      expect(tw.dig("constructs", "separator", "mark")).to eq("\u{FF0E}")
      expect(hk_trad.dig("constructs", "separator", "mark")).to eq("\u{00B7}")
    end

    it "carries the census: Taiwan names its 甲式/乙式 alternatives, and the 乙式 dash halves are U+2500" do
      forms = tw.dig("constructs", "parenthetical", "forms")
      expect(forms.keys).to eq(%w[parens dash_pair])
      expect(forms["parens"]["label"]).to eq("甲式")
      expect(forms["dash_pair"]["label"]).to eq("乙式")
      expect(forms["dash_pair"]["levels"][0]["open"]).to eq("\u{2500}" * 2)
      range = tw.dig("constructs", "range", "forms")
      expect(range["em_dash"]["label"]).to eq("甲式")
      expect(range["em_dash"]["mark"]).to eq("\u{2014}")
      expect(range["welle"]["label"]).to eq("乙式")
      expect(range["welle"]["mark"]).to eq("\u{FF5E}")
    end

    it "resolves the aliases and carries the variants" do
      expect(Rhoella.punctuation("zh-Hant-TW")).to eq(tw)
      expect(Rhoella.punctuation("zh-TW")).to eq(tw)
      expect(Rhoella.punctuation("zh-Hant-HK")).to eq(hk_trad)
      expect(Rhoella.punctuation("zh-HK")).to eq(hk_trad)
      expect(described_class.variants("zho-Hant-TW")).to eq(["moe"])
      expect(described_class.variants("zho-Hant-HK")).to eq(["chinese_traditional", "english_influenced"])
    end
  end

  describe "the loader seam" do
    SHIPPED = described_class.shipped_data_path

    after do
      ENV.delete("RHOELLA_PUNCTUATION_DATA")
      described_class.data_path = nil
    end

    it "serves the shipped profiles with no explicit path and no ENV" do
      expect(SHIPPED).not_to be_nil
      expect(jis.dig("constructs", "pause", "clause")).to eq("\u{FF0C}")
    end

    it "serves the profiles through RHOELLA_PUNCTUATION_DATA" do
      Dir.mktmpdir("rhoella-punct") do |dir|
        FileUtils.cp_r(Dir.glob(File.join(SHIPPED, "*")), dir)
        ENV["RHOELLA_PUNCTUATION_DATA"] = dir
        described_class.data_path = nil
        expect(Rhoella.punctuation("zh-CN").dig("constructs", "label", "colon")).to eq("\u{FF1A}")
      end
    end

    it "raises the named error for a locale the profiles lack" do
      expect { Rhoella.punctuation("xx") }.to raise_error(
        Rhoella::Punctuation::Error, /no punctuation profile for locale "xx" .*ara-Arab, deu-Latn/
      )
    end

    it "raises the named error for a variant the locale lacks" do
      expect { Rhoella.punctuation("zho-Hans", variant: :jis) }.to raise_error(
        Rhoella::Punctuation::Error, /no punctuation variant "jis" for "zho-Hans" .*gbt15834/
      )
    end

    it "resolves the legacy tags through the seal's map — whole, with a warning" do
      expect { Rhoella.punctuation("ja") }.to output(/legacy/).to_stderr
      expect(Rhoella.punctuation("ja")).to eq(Rhoella.punctuation("jpn-Jpan"))
      expect(Rhoella.punctuation("zh")).to eq(Rhoella.punctuation("zho-Hans"))
      expect(Rhoella.punctuation("zh-Hans-SG")).to eq(Rhoella.punctuation("zho-Hans"))
      # a Hant request can never inherit the Simplified mapping
      expect { Rhoella.punctuation("zh-Hant") }.to raise_error(
        Rhoella::Punctuation::Error, /no punctuation profile for locale "zh-Hant"/
      )
    end

    it "resolves the structured components: script exact, country refines" do
      expect(Rhoella.punctuation("zh-TW")).to eq(Rhoella.punctuation("zho-Hant-TW"))
      expect(Rhoella.punctuation("zh-HK")).to eq(Rhoella.punctuation("zho-Hant-HK"))
      # scriptful tags with a unique country-agnostic profile resolve structurally
      expect(Rhoella.punctuation("en-Latn")).to eq(Rhoella.punctuation("eng-Latn"))
      expect(Rhoella.punctuation("en-Latn-US")).to eq(Rhoella.punctuation("eng-Latn"))
      expect(Rhoella.punctuation("ja-Jpan")).to eq(Rhoella.punctuation("jpn-Jpan"))
      expect(Rhoella.punctuation("ja-Jpan-JP")).to eq(Rhoella.punctuation("jpn-Jpan"))
      # a bare language or bare script alone is the named miss
      expect { Rhoella.punctuation("zho") }.to raise_error(
        Rhoella::Punctuation::Error, /no punctuation profile for locale "zho"/
      )
      # a script-crossing request never reaches the wrong script's profile
      expect(Rhoella.punctuation("zh-Hant-TW")).to eq(Rhoella.punctuation("zho-Hant-TW"))
      expect { Rhoella.punctuation("zh-Hant-CN") }.to raise_error(
        Rhoella::Punctuation::Error, /no punctuation profile for locale "zh-Hant-CN"/
      )
    end

    it "exposes resolve and metadata for structural component lookup without raising or warning" do
      expect do
        expect(described_class.resolve("zh", script: "Hant", region: "zh-HK")).to eq("zho-Hant-HK")
        expect(described_class.resolve("zh", script: "Hant", region: "HK")).to eq("zho-Hant-HK")
        expect(described_class.resolve("zh", script: "Hant", region: "TW")).to eq("zho-Hant-TW")
        expect(described_class.resolve("zh-TW")).to eq("zho-Hant-TW")
        expect(described_class.resolve("zh-HK")).to eq("zho-Hant-HK")
        expect(described_class.resolve("zh", script: "Hans", region: "zh-CN")).to eq("zho-Hans")
        expect(described_class.resolve("en", script: "Latn", region: "US")).to eq("eng-Latn")
        expect(described_class.resolve("ja", script: "Jpan")).to eq("jpn-Jpan")
        expect(described_class.resolve("zh", script: "Hant")).to be_nil
        expect(described_class.resolve("zh", script: "Hant", region: "MO")).to be_nil
        expect(described_class.resolve("zh", script: "Hant", region: "CN")).to be_nil
        expect(described_class.resolve("ko", script: "Kore")).to be_nil
        expect(described_class.resolve(nil)).to be_nil
      end.not_to output.to_stderr

      expect(described_class.metadata("zh-TW")).to eq(
        "locale" => "zho-Hant-TW",
        "languageCode" => "zho",
        "scriptCode" => "Hant",
        "countryCode" => "TW",
        "default_variant" => "moe"
      )
      expect(described_class.metadata("zh", script: "Hant", region: "zh-HK")).to eq(
        "locale" => "zho-Hant-HK",
        "languageCode" => "zho",
        "scriptCode" => "Hant",
        "countryCode" => "HK",
        "default_variant" => "chinese_traditional"
      )
      expect(described_class.metadata("zh", script: "Hant")).to be_nil
    end

    it "binds pause.roles.reading_comma across every tradition" do
      %w[ara-Arab deu-Latn eng-Latn est-Latn fra-Latn rus-Cyrl spa-Latn].each do |loc|
        pause = Rhoella.punctuation(loc).dig("constructs", "pause")
        expect(pause[pause.dig("roles", "reading_comma")]).to eq(pause["word"])
      end
      expect(Rhoella.punctuation("jpn-Jpan", variant: :jis).dig("constructs", "pause")).to satisfy do |p|
        p[p.dig("roles", "reading_comma")] == "\u{FF0C}"
      end
      expect(Rhoella.punctuation("jpn-Jpan", variant: :koumbun).dig("constructs", "pause")).to satisfy do |p|
        p[p.dig("roles", "reading_comma")] == "\u{3001}"
      end
      %w[zho-Hans zho-Hant-HK zho-Hant-TW].each do |loc|
        pause = Rhoella.punctuation(loc).dig("constructs", "pause")
        expect(pause[pause.dig("roles", "reading_comma")]).to eq("\u{FF0C}")
      end
    end

    it "applies the document override tier and freezes the result" do
      plain = Rhoella.punctuation("zho-Hant-TW")
      overridden = Rhoella.punctuation("zho-Hant-TW", overrides: {parenthetical: "dash_pair"})
      expect(overridden.dig("constructs", "parenthetical", "selected_form")).to eq("dash_pair")
      expect(overridden.dig("constructs", "parenthetical", "levels", 0, "open")).to eq("──")
      expect(overridden).to be_frozen
      expect(plain.dig("constructs", "parenthetical", "selected_form")).to eq("parens")

      merged = Rhoella.punctuation("zho-Hant-TW",
                                   overrides: {dash: {mark: "／"}})
      expect(merged.dig("constructs", "dash", "mark")).to eq("／")

      expect { Rhoella.punctuation("zho-Hant-TW", overrides: {bogus: "x"}) }.to raise_error(
        Rhoella::Punctuation::Error, /names no construct/
      )
      expect { Rhoella.punctuation("zho-Hant-TW",
                                   overrides: {parenthetical: "prose"}) }.to raise_error(
        Rhoella::Punctuation::Error, /names no form the profile carries/
      )
    end

    it "fails loudly on an existing directory that carries no seal" do
      Dir.mktmpdir("rhoella-punct-broken") do |dir|
        FileUtils.cp(File.join(SHIPPED, "jpn-Jpan.yml"), dir)
        described_class.data_path = dir
        expect { Rhoella.punctuation("jpn-Jpan") }.to raise_error(
          Rhoella::Punctuation::Error, %r{carries no manifest\.json — not a sealed profile set}
        )
      end
    end

    it "fails loudly when a sealed profile is modified" do
      Dir.mktmpdir("rhoella-punct-tampered") do |dir|
        FileUtils.cp_r(Dir.glob(File.join(SHIPPED, "*")), dir)
        path = File.join(dir, "jpn-Jpan.yml")
        File.write(path, File.read(path).sub("\u{FF0C}", "\u{3001}"))
        described_class.data_path = dir
        expect { Rhoella.punctuation("jpn-Jpan") }.to raise_error(
          Rhoella::Punctuation::Error, /checksum mismatch for "jpn-Jpan\.yml"/
        )
      end
    end

    it "rejects a profile that drops a construct from the inventory" do
      Dir.mktmpdir("rhoella-punct-shape") do |dir|
        FileUtils.cp_r(Dir.glob(File.join(SHIPPED, "*")), dir)
        path = File.join(dir, "jpn-Jpan.yml")
        File.write(path, File.read(path).sub(/^      dash:\n/, "      # dash:\n"))
        # Re-hash the edited copy so the checksum passes and the SHAPE check
        # is the one that speaks — a broken profile is loud at load, never a
        # nil deep inside a renderer.
        manifest = JSON.parse(File.read(File.join(dir, "manifest.json")))
        manifest["profiles"]["jpn-Jpan"]["sha256"] = Digest::SHA256.hexdigest(File.binread(path))
        File.write(File.join(dir, "manifest.json"), "#{JSON.generate(manifest)}\n")
        described_class.data_path = dir
        expect { Rhoella.punctuation("jpn-Jpan") }.to raise_error(
          Rhoella::Punctuation::Error, /must carry exactly the construct inventory .*dash/
        )
      end
    end
  end
end
