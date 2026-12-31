# frozen_string_literal: true

# Generates testsuite/surfaces.json — the cross-leg public surface
# parity matrix (rhoella/rhoella-rs#127).
#
# Each row is one public surface: a canonical id (the snake_case name
# shared by the Ruby reference, the Rust core and the Python leg; the
# TS leg spells it camelCase) and the name each leg exports it under,
# or null when the leg does not expose it. The matrix is extracted from
# the four legs' sources (Ruby: runtime introspection; Rust: src/lib.rs +
# src/cst.rs; Python: the imported package; TS: the built index exports
# via node/tsx) plus the wasm-bindgen exports of rhoella-ts crates/wasm.
#
# Generates:
#   ruby tools/surface_manifest.rb          # write testsuite/surfaces.json
#   ruby tools/surface_manifest.rb --check  # exit 1 when it is stale
#
# The generator refuses to write a matrix where a surface present in
# three or more of the four main legs is missing from another one (the
# documented exceptions are listed in EXCEPTIONS: surfaces the Ruby
# reference exposes only through its sealed tooling). Each leg's test
# suite diffs its own extracted surface against its column of the
# committed matrix (rhoella-rs tests/surface_parity.rs, rhoella-ts
# test_surface_parity.ts, rhoella-py test_surface_parity.py, and the
# gem's tools/check_surface_parity.rb), so a surface added to or removed
# from one leg without the matrix fails that leg's CI.
#
# Needs the workspace layout (../rhoella-rs, ../rhoella-ts, ../rhoella-py)
# and node + python3 on PATH for the TS/Python extraction.

ENV["RHOELLA_ENGINE"] = "ruby"

require "json"

GEM_ROOT = File.expand_path("..", __dir__)
ROOT = File.expand_path("../..", __dir__)
OUT = File.join(GEM_ROOT, "testsuite", "surfaces.json")

MAIN_LEGS = %w[ruby rust ts python].freeze
LEGS = (MAIN_LEGS + %w[wasm]).freeze

# Ruby internals that happen to be module functions.
RUBY_INTERNAL = %w[publish_ractor_state! eager_load_for_ractors! shareable_callable].freeze

# Surfaces the Ruby reference exposes on a module/class rather than at
# the top level (canonical id => "Module.method" as exported by Ruby).
RUBY_MODULE_SURFACES = {
  "parse" => "Parser.parse",
  "collation_compare" => "Collation.compare",
  "collation_sort_key" => "Collation.sort_key",
  "collation_search" => "Collation.search",
  "cst_parse" => "CST.parse",
  "cst_print" => "CST.print",
  "cst_diagnostics" => "CST.diagnostics",
  "mf2_format" => "MF2.format",
  "mf2_format_parts" => "MF2.format_parts",
  "migrate_icu_mf1" => "Migrate.icu_mf1",
  "xliff_export" => "Xliff.export",
  "xliff_import" => "Xliff.import",
  "punctuation_resolve" => "Punctuation.resolve",
  "punctuation_metadata" => "Punctuation.metadata",
  "punctuation_profile" => "Punctuation.profile",
  "punctuation_variants" => "Punctuation.variants",
  "punctuation_locales" => "Punctuation.locales",
  "punctuation_verify" => "Punctuation.verify!",
}.freeze

# A surface present in three or more of the four main legs is required
# in all four. The only allowed exceptions are these, with the legs
# that must carry them: the punctuation canonical-JSON and digest
# helpers exist in the Rust core, TS and Python; the Ruby reference
# exposes them only through its sealing tools (tools/seal_punctuation.rb).
EXCEPTIONS = {
  "punctuation_canonical_json" => %w[rust ts python],
  "punctuation_profile_digest" => %w[rust ts python],
}.freeze

def snake(name)
  s = name.gsub(/(?<=[a-z0-9])([A-Z])/, '_\1')
  s = s.gsub(/(?<=[A-Z])([A-Z][a-z])/, '_\1')
  s.downcase
end

def sibling(name)
  ENV.fetch("RHOELLA_#{name.upcase}_DIR", File.join(ROOT, name))
end

def ruby_surface
  $LOAD_PATH.unshift(File.join(GEM_ROOT, "reference", "ruby"))
  require "rhoella"
  out = {}
  Rhoella.singleton_methods(false).map(&:to_s).sort.each do |name|
    next if RUBY_INTERNAL.include?(name)
    next if name.end_with?("!")
    out[snake(name)] = name
  end
  RUBY_MODULE_SURFACES.each { |id, exported| out[id] = exported }
  out
end

def block_body(text, header)
  m = text.match(/^#{Regexp.escape(header)}\s*\{(.*?)^\}/m)
  raise "#{header} block not found" unless m

  m[1].gsub(%r{//.*$}, "")
end

def snake_names(body)
  body.scan(/\b[a-z][a-z0-9_]*\b/)
end

def rust_surface
  dir = sibling("rhoella-rs")
  lib = File.read(File.join(dir, "src", "lib.rs"))
  cst = File.read(File.join(dir, "src", "cst.rs"))
  out = {}
  lib.scan(/^pub fn ([a-z][A-Za-z0-9_]*)/).flatten.each { |name| out[snake(name)] = name }
  mf2 = block_body(lib, "pub use mf2::") rescue nil
  if mf2
    snake_names(mf2).uniq.each { |name| out[snake(name)] ||= name }
  end
  cldr = block_body(lib, "pub mod cldr_data")
  snake_names(cldr).uniq.each do |name|
    next if %w[pub use crate cldr].include?(name)
    out[snake(name)] ||= "cldr_data::#{name}"
  end
  punctuation = block_body(lib, "pub mod punctuation_data")
  snake_names(punctuation).uniq.each do |name|
    next if %w[pub use crate punctuation].include?(name)
    out["punctuation_#{name}"] ||= "punctuation_data::#{name}"
  end
  cst.scan(/^pub fn ([a-z][A-Za-z0-9_]*)/).flatten.each do |name|
    out["cst_#{name}"] = "cst::#{name}"
  end
  out
end

def ts_surface
  dir = sibling("rhoella-ts")
  script = 'const m = await import("./src/index.ts"); ' \
           'console.log(Object.keys(m).filter(k => typeof m[k] === "function" && !/^[A-Z]/.test(k)).sort().join("\n"))'
  out = IO.popen(["node", "--experimental-strip-types", "--import", "tsx", "-e", script],
                 chdir: dir, &:read)
  raise "TS surface extraction failed (node/tsx)" unless $?.success?

  out.split("\n").to_h { |name| [snake(name), name] }
end

def python_surface
  dir = sibling("rhoella-py")
  script = <<~PY
    import inspect, sys
    sys.path.insert(0, ".")
    import rhoella
    skip = {"dataclass", "field"}
    names = sorted(
        n for n in dir(rhoella)
        if not n.startswith("_") and n not in skip
        and (inspect.isfunction(getattr(rhoella, n)) or inspect.isbuiltin(getattr(rhoella, n))
             or type(getattr(rhoella, n)).__name__ == "builtin_function_or_method"))
    print("\\n".join(names))
  PY
  out = IO.popen(["python3", "-c", script], chdir: dir, &:read)
  raise "Python surface extraction failed" unless $?.success?

  out.split("\n").to_h { |name| [snake(name), name] }
end

def wasm_surface
  dir = sibling("rhoella-ts")
  src = File.read(File.join(dir, "crates", "wasm", "src", "lib.rs"))
  out = {}
  # Free #[wasm_bindgen] functions.
  src.scan(/#\[wasm_bindgen\]\s*(?:(?:#\[[^\]]*\]\s*)*)pub fn ([a-z][A-Za-z0-9_]*)/).flatten.each do |name|
    out[snake(name)] = name
  end
  # Methods of the #[wasm_bindgen] impl WasmBundle block (the
  # constructor is not a named surface).
  m = src.match(/#\[wasm_bindgen\]\s*impl WasmBundle \{(.*?)^\}/m)
  raise "impl WasmBundle block not found" unless m

  m[1].scan(/pub fn ([a-z][A-Za-z0-9_]*)/).flatten.each do |name|
    next if name == "new"

    out[snake(name)] = "WasmBundle.#{name}"
  end
  out
end

def build_manifest
  surfaces = {
    "ruby" => ruby_surface,
    "rust" => rust_surface,
    "ts" => ts_surface,
    "python" => python_surface,
    "wasm" => wasm_surface,
  }
  ids = surfaces.values.flat_map(&:keys).uniq.sort
  rows = ids.map do |id|
    row = { "id" => id }
    LEGS.each { |leg| row[leg] = surfaces[leg][id] }
    row
  end
  main_present = lambda do |row|
    MAIN_LEGS.select { |leg| row[leg] }
  end
  rows.each do |row|
    have = main_present.call(row)
    next if have.size < 3

    required = EXCEPTIONS.fetch(row["id"], MAIN_LEGS)
    missing = required - have
    next if missing.empty?

    raise "surface #{row['id'].inspect} is present in #{have.join('/')} but missing from #{missing.join('/')}"
  end
  {
    "version" => 1,
    "note" => "Cross-leg public surface parity matrix (rhoella/rhoella-rs#127). " \
              "Generated by rhoella/tools/surface_manifest.rb from the four legs' sources " \
              "and the wasm-bindgen exports; each row is a canonical snake_case surface id " \
              "and the name each leg exports it under (null = not exposed by that leg). " \
              "Each leg's CI diffs its extracted surface against its column.",
    "legs" => LEGS,
    "surfaces" => rows,
  }
end

def render(manifest)
  "#{JSON.pretty_generate(manifest)}\n"
end

if __FILE__ == $PROGRAM_NAME
  rendered = render(build_manifest)
  if ARGV.include?("--check")
    current = File.exist?(OUT) ? File.read(OUT) : ""
    if current == rendered
      puts "surfaces.json: up to date (#{JSON.parse(rendered)['surfaces'].size} surfaces)"
      exit 0
    else
      warn "surfaces.json is stale — run ruby tools/surface_manifest.rb"
      exit 1
    end
  else
    File.write(OUT, rendered)
    puts "wrote #{OUT} (#{JSON.parse(rendered)['surfaces'].size} surfaces)"
  end
end
