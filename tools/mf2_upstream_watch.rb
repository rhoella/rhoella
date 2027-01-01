# frozen_string_literal: true

# Upstream drift report — report-only, never gates (rhoella/rhoella#416):
#
#   1. The MessageFormat 2 conformance suite at
#      unicode-org/message-format-wg main vs the vendored
#      testsuite/mf2/manifest.json (the file set and each file's sha256);
#      when they differ the Ruby reference is scored against the upstream
#      files (the runner's RHOELLA_MF2_SUITE_DIR override) and the score is
#      reported beside the pinned 462/462.
#   2. The CLDR release: unicode-org/cldr-json main's cldr-core version vs
#      tools/bake_cldr.rb's CLDR_RELEASE pin.
#   3. The Fluent upstream watch (rhoella/rhoella#467): projectfluent/fluent,
#      projectfluent/fluent-rs and projectfluent/python-fluent main vs the
#      commits this repository pins (the parser-fixture import commit, the
#      behavior-suite commit and python-fluent's reviewed main), and whether
#      the spec's spec/compatibility.md still declares the future Fluent 2.0
#      (a breaking removal of 1.x deprecations; no date).
#   4. The ICU4X MessageFormat 2 watch (rhoella/rhoella#463 follow-up):
#      whether unicode-org/icu4x main carries the MessageFormat 2 parser
#      (components/experimental/src/messageformat), the state of the parser
#      pull requests, and whether a published ICU4X crate (icu_experimental)
#      is newer than the latest merged parser PR — when a release ships the
#      MF2 parser, add the ICU4X MF2 row to rhoella-rs/benches/icu4x.
#
# Prints a markdown report (append it to $GITHUB_STEP_SUMMARY in CI). A new
# suite commit is a new score: moving SUITE_COMMIT is a deliberate
# `ruby tools/vendor_mf2_suite.rb` (and the manifest's commit) — this
# watcher only reports.
require "digest"
require "fileutils"
require "json"
require "net/http"
require "rbconfig"
require "tmpdir"
require "uri"

SUITE_REPO = "unicode-org/message-format-wg"
ROOT = File.expand_path("..", __dir__)

def http_get(url)
  uri = URI(url)
  request = Net::HTTP::Get.new(uri)
  request["User-Agent"] = "rhoella-upstream-watch"
  request["Authorization"] = "Bearer #{ENV["GITHUB_TOKEN"]}" if ENV["GITHUB_TOKEN"] && !ENV["GITHUB_TOKEN"].empty?
  response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https") { |http| http.request(request) }
  raise "GET #{url}: HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)

  response.body
end

def list_dir(path)
  entries = JSON.parse(http_get("https://api.github.com/repos/#{SUITE_REPO}/contents/test/tests#{path}?ref=main"))
  entries.map { |entry| [entry["type"], entry["name"]] }
end

lines = []
lines << "## Upstream drift report (report-only, rhoella/rhoella#416)"
lines << ""

# ---- 1. the MF2 conformance suite -------------------------------------------
manifest = JSON.parse(File.read(File.join(ROOT, "testsuite/mf2/manifest.json")))
pinned_commit = manifest["commit"]
pinned = manifest["files"]

upstream_names = []
list_dir("").each do |type, name|
  upstream_names << name if type == "file" && name.end_with?(".json")
  list_dir("/functions").each { |ftype, fname| upstream_names << "functions/#{fname}" } if type == "dir" && name == "functions"
end
upstream_names.sort!

added = upstream_names - pinned.keys
removed = pinned.keys - upstream_names
changed = []
(upstream_names & pinned.keys).each do |file|
  body = http_get("https://raw.githubusercontent.com/#{SUITE_REPO}/main/test/tests/#{file}")
  changed << file if Digest::SHA256.hexdigest(body) != pinned[file]["sha256"]
end

if added.empty? && removed.empty? && changed.empty?
  lines << "- **MF2 suite**: identical to the vendored snapshot (commit `#{pinned_commit[0, 12]}`, #{pinned.size} files)."
else
  lines << "- **MF2 suite**: DRIFT against the vendored snapshot (commit `#{pinned_commit[0, 12]}`): " \
           "#{changed.size} changed (#{changed.join(', ')}), #{added.size} added (#{added.join(', ')}), " \
           "#{removed.size} removed (#{removed.join(', ')})."
  # Score the upstream files with the reference engine (the runner's
  # override reads the directory as-is; the vendored manifest stays the
  # pinned source of truth for CI).
  Dir.mktmpdir("mf2-upstream") do |dir|
    upstream_names.each do |file|
      path = File.join(dir, file)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, http_get("https://raw.githubusercontent.com/#{SUITE_REPO}/main/test/tests/#{file}"))
    end
    report = File.join(dir, "report.md")
    score_path = File.join(dir, "score.json")
    ok = system(
      { "RHOELLA_MF2_SUITE_DIR" => dir },
      RbConfig.ruby, File.join(ROOT, "tools/mf2_conformance.rb"), report, score_path,
      out: File::NULL, err: File::NULL,
    )
    if ok && File.exist?(score_path)
      score = JSON.parse(File.read(score_path))
      lines << "  - score at upstream main (reference engine): **#{score.dig("totals", "pass")}/#{score.dig("totals", "total")}** " \
               "(string #{score.dig("totals", "string pass")}/#{score.dig("totals", "string cases")}, " \
               "parts #{score.dig("totals", "parts pass")}/#{score.dig("totals", "parts cases")}, " \
               "error assertions passing #{score.dig("totals", "error pass")}/#{score.dig("totals", "total")})"
    else
      lines << "  - the upstream score could not be computed (the runner exited unsuccessfully)"
    end
  end
end

# ---- 2. the CLDR release -----------------------------------------------------
bake_pin = File.read(File.join(ROOT, "tools/bake_cldr.rb"))[/CLDR_RELEASE\s*=\s*ENV\.fetch\("CLDR_RELEASE",\s*"([^"]+)"\)/, 1]
begin
  cldr_core = JSON.parse(http_get("https://raw.githubusercontent.com/unicode-org/cldr-json/main/cldr-json/cldr-core/package.json"))
  latest = cldr_core["version"]
  if latest == bake_pin
    lines << "- **CLDR**: cldr-json main is #{latest} — the gem's pin (tools/bake_cldr.rb CLDR_RELEASE #{bake_pin})."
  else
    lines << "- **CLDR**: cldr-json main is **#{latest}** — the gem's pin is #{bake_pin} (bake at the new release: " \
             "`ruby tools/bake_cldr.rb` in rhoella-cldr, then `bake_delta.rb` and `verify_cldr.rb`; the CLDR 50 checklist from rhoella#263)."
  end
rescue StandardError => error
  lines << "- **CLDR**: the cldr-json version could not be read (#{error.message})."
end


# ---- 3. the Fluent upstream watch (rhoella/rhoella#467) ----------------------
# 1.x is the Fluent syntax this engine implements; the spec's
# spec/compatibility.md states that a future 2.0 may break backwards
# compatibility with 1.x to remove deprecations. Watch the three upstream
# repositories against the commits this repository pins and report movement
# (report-only: nothing is re-pinned automatically).
FLUENT_PINS = {
  "projectfluent/fluent" => "3dbb402ed5af6b64f5c09faeb067acff127a0f34",
  "projectfluent/fluent-rs" => "0f87afbbc3fe7d20c61a3fc75cb5d0e123aefdda",
  "projectfluent/python-fluent" => "724a6cf0cba068df12cb43dd9d0071eaec14f18e"
}.freeze

fluent_notes = []
fluent_drift = []
FLUENT_PINS.each do |repo, pin|
  begin
    commit = JSON.parse(http_get("https://api.github.com/repos/#{repo}/commits/main"))["sha"]
    release = begin
      JSON.parse(http_get("https://api.github.com/repos/#{repo}/releases/latest"))["tag_name"]
    rescue StandardError
      nil
    end
    state = commit == pin ? "main unchanged at #{pin[0, 8]}" : "DRIFT — main is #{commit[0, 12]}, pinned #{pin[0, 12]}"
    fluent_notes << "#{repo} #{state}#{release ? " (latest release #{release})" : ''}"
    fluent_drift << repo if commit != pin
  rescue StandardError => error
    fluent_notes << "#{repo} unreadable (#{error.message})"
  end
end
compat = begin
  text = http_get("https://raw.githubusercontent.com/projectfluent/fluent/main/spec/compatibility.md")
  if text.include?("## The 2.0")
    "spec/compatibility.md still declares the future Fluent 2.0 (a breaking removal of 1.x deprecations, no date)"
  else
    "spec/compatibility.md no longer carries the 2.0 section — review the compatibility strategy"
  end
rescue StandardError => error
  "spec/compatibility.md unreadable (#{error.message})"
end
lines << "- **Fluent upstream (rhoella/rhoella#467)**: #{fluent_notes.join('; ')}. #{compat}."
unless fluent_drift.empty?
  lines << "  - Fluent upstream moved (#{fluent_drift.join(', ')}): review the grammar and fixtures before re-pinning — a " \
           "Fluent 2.0 would break this engine's 1.x syntax (docs/fluent-engine.md, \"Fluent 2.0 watch\")."
end

# ---- 4. the ICU4X MessageFormat 2 watch (rhoella/rhoella#463 follow-up) ------
# ICU4X is growing a MessageFormat 2 parser under
# components/experimental/src/messageformat (PRs #8568 simple messages,
# #8698 literal operands, #8789 functions/options/attributes, #9025
# declarations and quoted patterns, #9066 matchers). Report whether main has
# it, the PR states, and whether a published icu_experimental is newer than
# the latest merged parser PR — that is the cue to add the ICU4X MF2 row to
# rhoella-rs/benches/icu4x and the /conformance/mf2/ leaderboard. Report-only.
ICU4X_MF2_PRS = [8568, 8698, 8789, 9025, 9066].freeze
begin
  icu4x_dir = JSON.parse(http_get("https://api.github.com/repos/unicode-org/icu4x/contents/components/experimental/src/messageformat"))
  icu4x_files = icu4x_dir.is_a?(Array) ? icu4x_dir.map { |entry| entry["name"] }.sort : []
  icu4x_prs = ICU4X_MF2_PRS.map do |number|
    pr = JSON.parse(http_get("https://api.github.com/repos/unicode-org/icu4x/pulls/#{number}"))
    state = pr["merged_at"] ? "merged #{pr['merged_at'][0, 10]}" : pr["state"].to_s
    "##{number} #{state} (#{pr['title']})"
  rescue StandardError
    "##{number} unreadable"
  end
  icu4x_merge_dates = ICU4X_MF2_PRS.filter_map do |number|
    JSON.parse(http_get("https://api.github.com/repos/unicode-org/icu4x/pulls/#{number}"))["merged_at"]
  rescue StandardError
    nil
  end
  icu4x_latest_merge = icu4x_merge_dates.max
  crate = JSON.parse(http_get("https://crates.io/api/v1/crates/icu_experimental"))
  crate_version = crate.dig("crate", "max_version")
  crate_updated = crate.dig("crate", "updated_at")
  has_parser = icu4x_files.include?("parser.rs")
  released_after_parser = icu4x_latest_merge && crate_updated && crate_updated > icu4x_latest_merge
  lines << "- **ICU4X MF2**: unicode-org/icu4x main #{has_parser ? "carries" : 'does NOT carry'} " \
           "`components/experimental/src/messageformat` (#{icu4x_files.empty? ? 'absent' : icu4x_files.join(', ')}); " \
           "parser PRs: #{icu4x_prs.join('; ')}; published icu_experimental #{crate_version} (updated #{crate_updated})."
  if released_after_parser
    lines << "  - the published icu_experimental (#{crate_version}, #{crate_updated[0, 10]}) is newer than the latest merged " \
             "MF2 parser PR (#{icu4x_latest_merge[0, 10]}) — check whether the release carries the MF2 parser and, if so, " \
             "add the ICU4X MF2 row to rhoella-rs/benches/icu4x and the /conformance/mf2/ leaderboard."
  elsif icu4x_latest_merge
    lines << "  - the latest merged MF2 parser PR is #{icu4x_latest_merge[0, 10]} but the published icu_experimental " \
             "(#{crate_version}) predates it — no released ICU4X crate carries the MF2 parser yet."
  end
rescue StandardError => error
  lines << "- **ICU4X MF2**: the ICU4X MessageFormat 2 status could not be read (#{error.message})."
end

puts lines.join("\n")
