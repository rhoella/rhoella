# frozen_string_literal: true

require_relative "reference/ruby/rhoella/version"

Gem::Specification.new do |spec|
  spec.name = "rhoella"
  spec.version = Rhoella::VERSION
  spec.authors = ["Metanorma"]
  spec.email = ["open.source@ribose.com"]
  spec.summary = "Rhoella: the localization engine for normative publishing (Fluent + sealed locale data + the CLDR number config)"
  spec.description = "Rhoella — from the Greek rhoia, the flow — the localization engine for normative publishing: " \
    "a Fluent (FTL) engine (messages, placeables, a function registry, isolation, bounded resolution) plus the " \
    "sealed locale layer for standards rendering — CLDR spellout/ordinals/calendar symbols/list patterns/plural " \
    "categories via the optional rhoella-cldr gem, and the CLDR number config (Rhoella.number_format: symbols, " \
    "patterns, grouping sizes, minimumGroupingDigits) handed to the number renderer, plurimath. Ships CODE only: " \
    "data is the OPTIONAL rhoella-cldr gem, resolved by explicit path, installed gem, or environment."
  spec.homepage = "https://github.com/rhoella/rhoella"
  spec.license = "BSD-2-Clause"

  spec.metadata = {
    "homepage_uri" => "https://rhoella.github.io",
    "source_code_uri" => "https://github.com/rhoella/rhoella",
    "changelog_uri" => "https://github.com/rhoella/rhoella/releases",
    "bug_tracker_uri" => "https://github.com/rhoella/rhoella/issues",
    "documentation_uri" => "https://rhoella.github.io",
    # Key-based pushes and yanks demand a one-time code; the OIDC
    # trusted-publishing releases are unaffected.
    "rubygems_mfa_required" => "true",
  }

  spec.required_ruby_version = ">= 3.0"

  # The Rust core is the engine (the owner ruling 2026-12-05); the Ruby
  # leg is a runtime over it through the magnus extension. The source
  # gem compiles on install; the cross-gem build ships the platform
  # gems. Engines without a C toolchain fall back to the reference.
  spec.extensions = ["ext/rhoella_native/extconf.rb"]

  # CODE ONLY (the owner's architecture decision, rhoella#24): the CLDR
  # data is the OPTIONAL rhoella-cldr gem, never this gem's payload —
  # the loader resolves it by explicit path, installed gem, or ENV.
  # The punctuation profiles are the exception rhoella#90 introduces: CLDR
  # carries no punctuation artifacts, so those profiles are authored here
  # and ship with the code that reads them.
  spec.files = Dir["reference/ruby/**/*.rb", "ext/rhoella_native/**/*", "exe/rhoella",
                   "profiles/punctuation/**/*",
                   # The normative specifications (Fluent engine, sealed CLDR
                   # package, numbers/plurals/RBNF, UCA collation, units &
                   # currencies, calendars & dates, display names/lists/
                   # delimiters, and punctuation profiles) ship with the gem
                   # so consumers read the contracts directly from it.
                   "docs/**/*.md",
                   "README.md", "Rakefile", "rhoella.gemspec", "LICENSE",
                   "Cargo.toml", "Cargo.lock"]
                 .reject { |file| File.directory?(file) }
                 .reject { |file| file.include?("/target/") || file.start_with?("target/") }
                 # The cross-gem build stages the compiled extension at
                 # lib/rhoella/rhoella_native.<so|dylib|dll>; keep it in
                 # platform gems and keep every other binary out.
                 .reject do |file|
                   file =~ /\.(so|dylib|dll|bundle)\Z/ &&
                     file !~ %r{\Alib/rhoella/rhoella_native\.(so|dylib|dll)\Z}
                 end
  spec.require_paths = ["reference/ruby", "lib"]
  spec.bindir = "exe"
  spec.executables = ["rhoella"]

  # rb-sys drives the extension build (extconf.rb -> create_rust_makefile).
  # Pin the minor: the cross-gem action selects the rb-sys-dock image from
  # this constraint, and the binary ships for the current line.
  spec.add_dependency "rb_sys", "~> 0.9.130"
end
