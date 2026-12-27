# frozen_string_literal: true

# Vendors the Unicode MessageFormat 2 conformance suite into
# testsuite/mf2/ (rhoella/rhoella#411): the 16 files of
# unicode-org/message-format-wg test/tests at SUITE_COMMIT, byte for byte,
# with a manifest.json recording the commit and each file's sha256. The
# conformance runner reads this copy and verifies every seal.
#
#   ruby tools/vendor_mf2_suite.rb          # (re-)vendor at SUITE_COMMIT
#   ruby tools/vendor_mf2_suite.rb --check  # verify the vendored copy only
require "digest"
require "fileutils"
require "json"
require "net/http"
require "uri"

SUITE_REPO = "unicode-org/message-format-wg"
SUITE_COMMIT = "f7de92a0593b2700e57bddc28233f17ea0876549"
SUITE_FILES = %w[
  bidi.json data-model-errors.json fallback.json pattern-selection.json
  syntax-errors.json syntax.json u-options.json
  functions/currency.json functions/date.json functions/datetime.json
  functions/integer.json functions/number.json functions/offset.json
  functions/percent.json functions/string.json functions/time.json
].freeze

dir = File.expand_path("../testsuite/mf2", __dir__)
check_only = ARGV.include?("--check")

if check_only
  manifest = JSON.parse(File.read(File.join(dir, "manifest.json")))
  abort "manifest commit #{manifest["commit"]} != #{SUITE_COMMIT}" unless manifest["commit"] == SUITE_COMMIT
  SUITE_FILES.each do |file|
    body = File.read(File.join(dir, file))
    actual = Digest::SHA256.hexdigest(body)
    expected = manifest.dig("files", file, "sha256")
    abort "#{file}: seal mismatch (#{actual} != #{expected})" unless actual == expected
  end
  puts "vendored MF2 suite ok: #{SUITE_FILES.size} files at #{SUITE_COMMIT[0, 12]}"
  exit 0
end

manifest = { "suite" => SUITE_REPO, "commit" => SUITE_COMMIT, "path" => "test/tests", "files" => {} }
SUITE_FILES.each do |file|
  url = URI("https://raw.githubusercontent.com/#{SUITE_REPO}/#{SUITE_COMMIT}/test/tests/#{file}")
  response = Net::HTTP.get_response(url)
  abort "cannot fetch #{url}: #{response.code}" unless response.is_a?(Net::HTTPSuccess)

  path = File.join(dir, file)
  FileUtils.mkdir_p(File.dirname(path))
  File.binwrite(path, response.body)
  manifest["files"][file] = { "sha256" => Digest::SHA256.hexdigest(response.body), "bytes" => response.body.bytesize }
end
File.write(File.join(dir, "manifest.json"), JSON.pretty_generate(manifest) + "\n")
puts "vendored #{SUITE_FILES.size} files at #{SUITE_COMMIT[0, 12]} into #{dir}"
