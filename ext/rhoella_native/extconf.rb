# frozen_string_literal: true

# The Rust extension targets the CRuby C API through rb-sys/magnus. On
# engines without a C-extension toolchain (JRuby, TruffleRuby) or when a
# pure-Ruby install is requested, emit a no-op Makefile so the gem
# installs cleanly; Rhoella::Native falls back to the reference engine at
# runtime (the parsanol-ruby pattern).
if ENV["RHOELLA_PURE_RUBY"] == "1" || ENV["RHOELLA_NATIVE"] == "0" || RUBY_ENGINE != "ruby"
  File.write("Makefile", <<~MAKEFILE)
    all:
    install:
    clean:
  MAKEFILE
  warn "rhoella: skipping the Rust extension on #{RUBY_ENGINE} (the reference engine will be used)"
  exit 0
end

require "mkmf"
require "rb_sys/mkmf"

create_rust_makefile("rhoella/rhoella_native") do |rust|
  rust.profile = ENV.fetch("RB_SYS_CARGO_PROFILE", :dev).to_sym
  # Ruby 4.1 has no Rust stable-API implementation in rb-sys yet; the
  # compiled fallback builds the bindings from the installed Ruby headers.
  # mkmf passes the fallback as a --cfg rustflag, which Cargo withholds
  # from build scripts in a cross build (--target); the env var reaches them.
  rust.use_stable_api_compiled_fallback = true
  rust.env["RB_SYS_STABLE_API_COMPILED_FALLBACK"] = "1"

  # The rb-sys darwin dock images ship the osxcross tool wrappers as
  # shebang-less scripts: rb-sys-build's tool probe (Command::spawn) cannot
  # start them and falls back to the host `cc`, so the compiled-API archive
  # is built for the host arch and the Mach-O link with -undefined
  # dynamic_lookup silently drops it (undefined impl_* symbols, rhoella#333).
  # Route the darwin cross wrappers through `sh`.
  target = ENV["CARGO_BUILD_TARGET"] || ENV["RUST_TARGET"]
  if target&.include?("apple-darwin")
    slug = target.tr("-", "_")
    { "CC" => ENV["CC_#{slug}"], "AR" => ENV["AR_#{slug}"] }.each do |tool, wrapper|
      next if wrapper.nil? || wrapper.empty?
      path = ENV.fetch("PATH", "").split(File::PATH_SEPARATOR)
                .map { |dir| File.join(dir, wrapper) }
                .find { |candidate| File.file?(candidate) && File.executable?(candidate) } || wrapper
      rust.env[tool] = "sh #{path}"
    end
  end
end
