# frozen_string_literal: true

# Checks the Ruby reference's public surface against the committed
# cross-leg parity matrix (testsuite/surfaces.json,
# rhoella/rhoella-rs#127): exits 1 listing any surface the matrix
# claims for Ruby that the code does not export, or any exported Ruby
# surface the matrix does not list. The other legs run the same check
# against their column in their own test suites (rhoella-rs
# tests/surface_parity.rs, rhoella-ts test_surface_parity.ts,
# rhoella-py test_surface_parity.py).

require "json"
require_relative "surface_manifest"

if __FILE__ == $PROGRAM_NAME
  manifest = JSON.parse(File.read(OUT))
  expected = manifest["surfaces"].map { |row| row["ruby"] }.compact.sort
  actual = ruby_surface.values.sort
  missing = expected - actual
  extra = actual - expected
  if missing.empty? && extra.empty?
    puts "surface parity: ruby exports #{actual.size} surfaces matching testsuite/surfaces.json"
    exit 0
  end
  missing.each { |name| warn "missing from the Ruby reference: #{name}" }
  extra.each { |name| warn "not in testsuite/surfaces.json: #{name}" }
  exit 1
end
