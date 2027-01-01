# frozen_string_literal: true

require "spec_helper"
require "tmpdir"
require "stringio"

RSpec.describe "Rhoella::CLI" do
  def run_cli(*argv)
    out = StringIO.new
    err = StringIO.new
    status = Rhoella::CLI.run(argv, out: out, err: err)
    [status, out.string, err.string]
  end

  around do |example|
    Dir.mktmpdir("rhoella-cli") do |dir|
      @dir = dir
      example.run
    end
  end

  def write(name, content)
    path = File.join(@dir, name)
    File.write(path, content)
    path
  end

  it "lint: reports parser errors and the summary" do
    good = write("good.ftl", "hello = Hello { $name }!\n")
    status, out, = run_cli("lint", good)
    expect(status).to eq(0)
    expect(out).to include("lint: 1 file(s), 0 error(s)")

    bad = write("bad.ftl", "ok = fine\njunk line here\n")
    status, out, = run_cli("lint", bad)
    expect(status).to eq(1)
    expect(out).to include("bad.ftl: Parser: junk line")
    expect(out).to include("1 error(s)")
  end

  it "lint: needs a file" do
    status, _, err = run_cli("lint")
    expect(status).to eq(2)
    expect(err).to include("lint needs at least one FILE")
  end

  it "validate: catches undefined references, attributes and duplicates" do
    path = write("bad.ftl", <<~FTL)
      a = { missing }
      b = { target.nope }
      c = value
      c = other
      target = x
    FTL
    status, out, = run_cli("validate", path)
    expect(status).to eq(1)
    expect(out).to include('undefined message "missing"')
    expect(out).to include('message "target" has no attribute .nope')
    expect(out).to include('duplicate id "c"')
    expect(out).to include("validate: 1 file(s), 5 message(s), 3 error(s)")
  end

  it "validate: passes a clean catalog and resolves attributes and terms" do
    path = write("good.ftl", <<~FTL)
      welcome = Welcome
        .short = Hi
      -brand = Acme
        .title = Mr
      use = { welcome } { welcome.short } { -brand.title } { -brand }
    FTL
    status, out, = run_cli("validate", path)
    expect(status).to eq(0)
    expect(out).to include("0 error(s)")
  end

  it "validate --locale: checks NUMBER select keys against the CLDR plural categories" do
    path = write("plural.ftl", <<~FTL)
      count = { NUMBER($n) ->
          [few] Few
         *[other] Other
        }
    FTL
    status, out, = run_cli("validate", path, "--locale", "en")
    expect(status).to eq(1)
    expect(out).to include("plural key [few] is not a CLDR plural category for en")
  end

  it "cldr verify and locales read the sealed fixture" do
    vendor = File.expand_path("../vendor/cldr", __dir__)
    status, out, = run_cli("cldr", "verify", vendor)
    expect(status).to eq(0)
    expect(out).to include("verified 96 locales")

    status, out, = run_cli("cldr", "locales", vendor)
    expect(status).to eq(0)
    expect(out).to include("en ja")
  end

  it "cldr verify: a path without a manifest fails loudly" do
    status, _, err = run_cli("cldr", "verify", @dir)
    expect(status).to eq(1)
    expect(err).to include("no manifest.json")
  end

  it "doctor: reports the engine, extension state and the sealed package" do
    status, out, = run_cli("doctor")
    expect(status).to eq(0)
    expect(out).to include("rhoella #{Rhoella::VERSION}")
    expect(out).to include("ruby #{RUBY_VERSION}")
    expect(out).to match(/engine: (rust|ruby) \(native extension: (loaded|not loaded)\)/)
    expect(out).to include("cldr package: ")
    expect(out).to include("seal: verified")
    if Rhoella::Native.available?
      expect(Rhoella::Native.load_error).to be_nil
      # rhoella/rhoella#395: the provenance of the loaded extension.
      build = Rhoella::Native.build_info
      expect(out).to include("native build: rustc #{build.rustc} (commit #{build.rustc_commit}, #{build.rustc_date})")
      expect(out).to include("target #{build.target}; profile #{build.profile}; core rhoella #{build.core}; magnus #{build.magnus}")
    else
      expect(Rhoella::Native.load_error).to be_a(String)
      expect(out).not_to include("native build:")
    end
  end

  it "prints the version and the usage" do
    status, out, = run_cli("version")
    expect(status).to eq(0)
    expect(out).to include("rhoella #{Rhoella::VERSION}")

    status, out, = run_cli("help")
    expect(status).to eq(0)
    expect(out).to include("Usage: rhoella")

    status, _, err = run_cli("nope")
    expect(status).to eq(2)
    expect(err).to include('unknown command "nope"')
  end

  describe "migrate icu-mf1" do
    it "converts an ICU MF1 message to MessageFormat 2 by default" do
      path = write("count.txt", "{count, plural, one {# item} other {# items}}")
      status, out, err = run_cli("migrate", "icu-mf1", path)
      expect(status).to eq(0)
      expect(out).to eq(".input {$count :number}\n.match $count\none {{{$count} item}}\n* {{{$count} items}}\n")
      expect(err).to include("migrate: 1 file(s), 0 loss(es), 0 error(s)")
    end

    it "converts to Fluent with an id from the file name, --id and --locale" do
      path = write("welcome.txt", "Hello, {name}!")
      status, out, = run_cli("migrate", "icu-mf1", path, "--format", "ftl")
      expect(status).to eq(0)
      expect(out).to eq("welcome = Hello, {$name}!\n")

      status, out, = run_cli("migrate", "icu-mf1", path, "--format", "ftl", "--id", "greeting")
      expect(status).to eq(0)
      expect(out).to eq("greeting = Hello, {$name}!\n")

      count = write("n.txt", "{n, number}")
      status, out, = run_cli("migrate", "icu-mf1", count, "--format", "ftl", "--locale", "de")
      expect(status).to eq(0)
      expect(out).to eq("n = { NUMBER($n, locale: \"de\") }\n")
    end

    it "reports losses on standard error while converting" do
      path = write("full.txt", "{d, date, full}")
      status, out, err = run_cli("migrate", "icu-mf1", path)
      expect(status).to eq(0)
      expect(out).to eq("{$d :date fields=year-month-day-weekday length=long}\n")
      expect(err).to include("#{path}: fuzzy [date-full-weekday]:")
      expect(err).to include("migrate: 1 file(s), 1 loss(es), 0 error(s)")
    end

    it "prints a JSON document with --json" do
      path = write("hello.txt", "Hello, {name}!")
      status, out, = run_cli("migrate", "icu-mf1", path, "--json")
      expect(status).to eq(0)
      doc = JSON.parse(out)
      expect(doc["files"].length).to eq(1)
      expect(doc["files"][0]).to include("path" => path, "format" => "mf2", "text" => "Hello, {$name}!",
                                         "arguments" => { "name" => "name" }, "losses" => [])
      expect(doc["summary"]).to eq("files" => 1, "errors" => 0, "losses" => 0)
    end

    it "separates multiple files with headers and writes --out" do
      a = write("a.txt", "Hello, {name}!")
      b = write("b.txt", "{n, number}")
      status, out, = run_cli("migrate", "icu-mf1", a, b)
      expect(status).to eq(0)
      expect(out).to include("# #{a}\nHello, {$name}!\n# #{b}\n{$n :number}\n")

      dest = File.join(@dir, "out.mf2")
      status, out2, = run_cli("migrate", "icu-mf1", a, "--out", dest)
      expect(status).to eq(0)
      expect(out2).to eq("")
      expect(File.read(dest)).to eq("Hello, {$name}!\n")
    end

    it "reports a malformed message as an error (exit 1) and continues with the rest" do
      bad = write("bad.txt", "{n, plural, one {broken")
      good = write("good.txt", "Hi {name}")
      status, out, err = run_cli("migrate", "icu-mf1", bad, good)
      expect(status).to eq(1)
      expect(out).to include("# #{good}\nHi {$name}\n")
      expect(out).not_to include("# #{bad}")
      expect(err).to include("#{bad}: ")
      expect(err).to include("migrate: 2 file(s), 0 loss(es), 1 error(s)")
    end

    it "fails loudly on usage errors and missing files" do
      status, _, err = run_cli("migrate")
      expect(status).to eq(2)
      expect(err).to include("migrate needs a subcommand: icu-mf1")

      status, _, err = run_cli("migrate", "icu-mf1")
      expect(status).to eq(2)
      expect(err).to include("migrate icu-mf1 needs at least one FILE")

      status, _, err = run_cli("migrate", "icu-mf1", "x.txt", "--format", "xml")
      expect(status).to eq(2)
      expect(err).to include("--format must be mf2 or ftl")

      status, _, err = run_cli("migrate", "icu-mf1", "x.txt", "--bogus")
      expect(status).to eq(2)
      expect(err).to include("unknown option --bogus")

      status, _, err = run_cli("migrate", "icu-mf1", File.join(@dir, "missing.txt"))
      expect(status).to eq(2)
      expect(err).to include("no such file")
    end
  end

  describe "xliff" do
    it "exports FTL to an XLIFF 2.2 document with the pgs:1.0 module" do
      src = write("a.ftl", "# Hi\nhello = Hello { $who }, { $n ->\n    [one] one\n   *[other] many\n}\n")
      status, out, err = run_cli("xliff", "export", src)
      expect(status).to eq(0)
      expect(out).to include(%(<xliff xmlns="urn:oasis:names:tc:xliff:document:2.2" xmlns:pgs="urn:oasis:names:tc:xliff:pgs:1.0"))
      expect(out).to include(%(rh:format="ftl" pgs:switch="plural:n"))
      expect(out).to include(%(<note appliesTo="source">Hi</note>))
      expect(err).to include("xliff export: 1 file(s), 0 loss(es), 0 error(s)")
    end

    it "imports an XLIFF document back to FTL, preferring <target> and honouring --source" do
      src = write("a.ftl", "hello = Hello { $who }!\n")
      status, xml, = run_cli("xliff", "export", src)
      expect(status).to eq(0)
      xlf = write("a.xlf", xml)
      status, out, err = run_cli("xliff", "import", xlf)
      expect(status).to eq(0)
      expect(out).to eq("hello = Hello { $who }!\n")
      expect(err).to include("xliff import: 1 file(s), 0 loss(es), 0 error(s)")

      translated = write("b.xlf", xml.sub(
        %(<source>Hello <ph id="1" disp="$who"/>!</source>),
        %(<source>Hello <ph id="1" disp="$who"/>!</source><target>Bonjour <ph id="1" disp="$who"/></target>)
      ))
      status, out, = run_cli("xliff", "import", translated)
      expect(status).to eq(0)
      expect(out).to eq("hello = Bonjour { $who }\n")
      status, out, = run_cli("xliff", "import", translated, "--source")
      expect(status).to eq(0)
      expect(out).to eq("hello = Hello { $who }!\n")
    end

    it "exports MessageFormat 2 with --format mf2 and imports it back as MF2" do
      src = write("m.mf2", ".input {$n :number}\n.match $n\none {{one}}\n* {{many}}\n")
      status, xml, err = run_cli("xliff", "export", src, "--format", "mf2",
                                 "--source-locale", "en", "--target-locale", "fr")
      expect(status).to eq(0)
      expect(xml).to include(%(srcLang="en" trgLang="fr"))
      expect(xml).to include(%(<unit id="m" rh:format="mf2" pgs:switch="plural:n">))
      expect(err).to include("xliff export: 1 file(s), 0 loss(es), 0 error(s)")
      xlf = write("m.xlf", xml)
      status, out, = run_cli("xliff", "import", xlf, "--format", "mf2")
      expect(status).to eq(0)
      expect(out).to include(".input {$n :number}")
      expect(out).to include(".match $n")
    end

    it "reports losses on standard error while exporting and prints JSON with --json" do
      src = write("o.ftl", "m = { cfg.kind ->\n    [std] s\n   *[other] o\n}\ncfg = C\n    .kind = std\n")
      status, _xml, err = run_cli("xliff", "export", src)
      expect(status).to eq(0)
      expect(err).to include("#{src}: note [select-not-pgs]:")
      expect(err).to include("xliff export: 1 file(s), 1 loss(es), 0 error(s)")

      status, out, = run_cli("xliff", "export", src, "--json")
      expect(status).to eq(0)
      doc = JSON.parse(out)
      expect(doc["files"][0]).to include("path" => src, "format" => "xliff", "id" => "f1")
      expect(doc["files"][0]["losses"].first).to include("severity" => "note", "category" => "select-not-pgs")
      expect(doc["summary"]).to eq("files" => 1, "errors" => 0, "losses" => 1)
    end

    it "writes --out files and fails loudly on bad input, usage errors and missing files" do
      src = write("a.ftl", "hello = Hello\n")
      xlf = File.join(@dir, "a.xlf")
      status, out, = run_cli("xliff", "export", src, "--out", xlf)
      expect(status).to eq(0)
      expect(out).to eq("")
      expect(File.read(xlf)).to include("<xliff")
      back = File.join(@dir, "back.ftl")
      status, out, = run_cli("xliff", "import", xlf, "--out", back)
      expect(status).to eq(0)
      expect(out).to eq("")
      expect(File.read(back)).to eq("hello = Hello\n")

      bad = write("bad.ftl", "junk line\n")
      status, _, err = run_cli("xliff", "export", bad)
      expect(status).to eq(1)
      expect(err).to include("#{bad}: ")
      expect(err).to include("xliff export: 1 file(s), 0 loss(es), 1 error(s)")

      badxml = write("bad.xlf", "<xliff")
      status, _, err = run_cli("xliff", "import", badxml)
      expect(status).to eq(1)
      expect(err).to include("xliff import: 1 file(s), 0 loss(es), 1 error(s)")

      status, _, err = run_cli("xliff")
      expect(status).to eq(2)
      expect(err).to include("xliff needs a subcommand: export | import")
      status, _, err = run_cli("xliff", "export")
      expect(status).to eq(2)
      expect(err).to include("xliff export needs exactly one FILE")
      status, _, err = run_cli("xliff", "import", "a", "b")
      expect(status).to eq(2)
      expect(err).to include("xliff import needs exactly one FILE")
      status, _, err = run_cli("xliff", "export", "x.ftl", "--format", "xml")
      expect(status).to eq(2)
      expect(err).to include("--format must be ftl or mf2")
      status, _, err = run_cli("xliff", "export", "x.ftl", "--bogus")
      expect(status).to eq(2)
      expect(err).to include("unknown option --bogus")
      status, _, err = run_cli("xliff", "export", File.join(@dir, "missing.ftl"))
      expect(status).to eq(2)
      expect(err).to include("no such file")
    end
  end

  describe "qa" do
    it "reports the findings, the summary and the exit status" do
      source = write("en.ftl", <<~FTL)
        greet = Hello { $name }
        items = { NUMBER($count) ->
            [one] One item
           *[other] { $count } items
        }
      FTL
      target = write("pl.ftl", <<~FTL)
        greet = Bonjour { $name } { $total }
        items = { NUMBER($count) ->
            [one] Jeden element
           *[other] { $count } elementów
        }
      FTL
      status, out, = run_cli("qa", "--source", source, "--target", target,
                             "--source-locale", "en", "--target-locale", "pl")
      expect(status).to eq(1)
      expect(out).to include("extra-variable: greet (total)")
      expect(out).to include("missing-plural-arm: items (few)")
      expect(out).to include("missing-plural-arm: items (many)")
      expect(out).to include("qa: 3 finding(s)")

      clean_source = write("c-en.ftl", "hello = Hello\n")
      clean_target = write("c-fr.ftl", "hello = Bonjour\n")
      status, out, = run_cli("qa", "--source", clean_source, "--target", clean_target,
                             "--source-locale", "en", "--target-locale", "fr")
      expect(status).to eq(0)
      expect(out).to include("qa: 0 finding(s)")
    end

    it "prints a JSON document with --json" do
      source = write("en.ftl", "greet = Hello { $name }\n")
      target = write("fr.ftl", "greet = Bonjour { $total }\n")
      status, out, = run_cli("qa", "--source", source, "--target", target,
                             "--source-locale", "en", "--target-locale", "fr", "--json")
      expect(status).to eq(1)
      doc = JSON.parse(out)
      expect(doc["source"]).to eq(source)
      expect(doc["target"]).to eq(target)
      expect(doc["findings"]).to eq([
        { "code" => "missing-variable", "entry" => "greet", "attribute" => nil,
          "detail" => "name", "side" => nil },
        { "code" => "extra-variable", "entry" => "greet", "attribute" => nil,
          "detail" => "total", "side" => nil }
      ])
      expect(doc["summary"]).to eq("findings" => 2)
    end

    it "reports parse errors and usage errors" do
      source = write("s.ftl", "ok = fine\n???\n")
      target = write("t.ftl", "ok = bien\n")
      status, out, = run_cli("qa", "--source", source, "--target", target,
                             "--source-locale", "en", "--target-locale", "en")
      expect(status).to eq(1)
      expect(out).to include('parse-error: source: junk line "???"')
      expect(out).to include("qa: 1 finding(s)")

      status, _, err = run_cli("qa", "--source", source)
      expect(status).to eq(2)
      expect(err).to include("qa needs --target FILE")
      status, _, err = run_cli("qa", "--target", target)
      expect(status).to eq(2)
      expect(err).to include("qa needs --source FILE")
      status, _, err = run_cli("qa", "--source", source, "--target", target)
      expect(status).to eq(2)
      expect(err).to include("qa needs --source-locale LOCALE")
      status, _, err = run_cli("qa", "--source", source, "--target", target, "--source-locale", "en")
      expect(status).to eq(2)
      expect(err).to include("qa needs --target-locale LOCALE")
      status, _, err = run_cli("qa", "--source", source, "--target", target,
                               "--source-locale", "en", "--target-locale", "en", "--bogus")
      expect(status).to eq(2)
      expect(err).to include("unknown option --bogus")
      status, _, err = run_cli("qa", "--source", File.join(@dir, "missing.ftl"), "--target", target,
                               "--source-locale", "en", "--target-locale", "en")
      expect(status).to eq(2)
      expect(err).to include("no such file")
    end
  end

  describe "diff" do
    it "lists the changes, the summary and the JSON document" do
      old = write("old.ftl", "greet = Hello { $name }\nbye = Bye\n")
      new_file = write("new.ftl", "greet = Hello { $name } { $title }\nwelcome = Welcome\n")

      status, out, = run_cli("diff", old, new_file)
      expect(status).to eq(0)
      expect(out).to include("changed-value: greet")
      expect(out).to include("variable-added: greet (title)")
      expect(out).to include("removed: bye")
      expect(out).to include("added: welcome")
      expect(out).to include("diff: 4 change(s)")

      status, out, = run_cli("diff", old, old)
      expect(status).to eq(0)
      expect(out).to include("diff: 0 change(s)")

      status, out, = run_cli("diff", old, new_file, "--json")
      expect(status).to eq(0)
      doc = JSON.parse(out)
      expect(doc["changes"].map { |change| change["code"] })
        .to eq(%w[changed-value variable-added removed added])
      expect(doc["summary"]).to eq("changes" => 4)

      status, _, err = run_cli("diff", old)
      expect(status).to eq(2)
      expect(err).to include("diff needs OLD and NEW files")
      status, _, err = run_cli("diff", old, File.join(@dir, "missing.ftl"))
      expect(status).to eq(2)
      expect(err).to include("no such file")
      status, _, err = run_cli("diff", old, new_file, "--bogus")
      expect(status).to eq(2)
      expect(err).to include("unknown option --bogus")
    end
  end
end
