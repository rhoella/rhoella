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
end
