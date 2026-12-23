#!/usr/bin/env ruby
# frozen_string_literal: true

# Asserts a cross-built platform gem carries the native extension for every
# Ruby in RUBY_CC_VERSION, and that the 4.1 binary defines rb-sys's compiled
# stable-API symbols instead of leaving them undefined (rhoella/rhoella#333).
#
#   ruby .github/scripts/assert_platform_gem.rb PATH_TO_GEM

require "open3"
require "tmpdir"

gem_path, = ARGV
abort "usage: assert_platform_gem.rb GEM [RUBY_CC_VERSION]" unless gem_path && File.file?(gem_path)

versions = (ARGV[1] || ENV["RUBY_CC_VERSION"]).to_s.split(":")
abort "assert_platform_gem: RUBY_CC_VERSION is empty" if versions.empty?
minors = versions.map { |version| version.split(".").take(2).join(".") }

path_dirs = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR)
nm = %w[llvm-nm nm].find { |tool| path_dirs.any? { |dir| File.executable?(File.join(dir, tool)) } }
if nm.nil? || nm == "nm"
  candidate = path_dirs.flat_map { |dir| Dir[File.join(dir, "llvm-nm*")] }
                        .find { |path| File.file?(path) && File.executable?(path) }
  nm = candidate if candidate
end
abort "assert_platform_gem: no llvm-nm found (required to read Mach-O/PE symbol tables)" unless nm

def nm_output(nm, *args)
  out, status = Open3.capture2e(nm, *args)
  abort "assert_platform_gem: #{nm} #{args.join(' ')} failed: #{out.strip[0, 200]}" unless status.success?
  out
end

Dir.mktmpdir("platform-gem") do |dir|
  _out, status = Open3.capture2e("gem", "unpack", gem_path, "--target", dir)
  abort "assert_platform_gem: gem unpack failed for #{gem_path}" unless status.success?
  root = Dir[File.join(dir, "*")].find { |path| File.directory?(path) } or
    abort "assert_platform_gem: unpacked gem dir missing"

  # Windows ARM64 has no Ruby 3.2/3.3 builds: the aarch64-mingw-ucrt gem
  # legitimately carries only 3.4-4.1.
  missing_minors = { "aarch64-mingw-ucrt" => %w[3.2 3.3] }
  platform = missing_minors.keys.find { |name| gem_path.end_with?("-#{name}.gem") }
  required = minors - (platform ? missing_minors[platform] : [])

  required.each do |minor|
    next unless Dir[File.join(root, "lib", "rhoella", minor, "rhoella_native.*")].empty?

    abort "assert_platform_gem: #{File.basename(gem_path)} lacks lib/rhoella/#{minor}/rhoella_native.*"
  end

  binary = Dir[File.join(root, "lib", "rhoella", "4.1", "rhoella_native.*")].first
  undefined = nm_output(nm, "-u", binary)
  bad = undefined.scan(/impl_(?:rarray_len|rstring_len|rstring_ptr)/).uniq
  unless bad.empty?
    abort "assert_platform_gem: #{File.basename(gem_path)} 4.1 binary has undefined compiled-API symbols: #{bad.sort.join(', ')}"
  end

  all = nm_output(nm, binary)
  defined = all.lines.any? { |line| line.include?("impl_rarray_len") && line !~ /\sU\s/ }
  abort "assert_platform_gem: #{File.basename(gem_path)} 4.1 binary does not define impl_rarray_len" unless defined

  puts "platform gem ok: #{File.basename(gem_path)} — native ext for #{required.join(', ')}; 4.1 compiled-API symbols defined"
end
