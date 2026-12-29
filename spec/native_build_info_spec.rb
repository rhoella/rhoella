# frozen_string_literal: true

require "rhoella"

# The native extension carries its build provenance (rhoella/rhoella#395):
# the rustc that compiled it, the cargo target triple and profile, and the
# locked core and magnus versions — so a crash report names the toolchain
# (the 1.101.0 native-TLS crash of #390 was traced by scraping /rustc/<hash>
# strings out of the binary). A frozen Record when the extension is loaded;
# nil on the pure-Ruby reference engine. The record describes the BUILD, so
# it is the same whichever engine RHOELLA_ENGINE selects.
RSpec.describe "Rhoella::Native.build_info" do
  # The locked version of a crate in the workspace Cargo.lock.
  def locked(name)
    lock = File.read(File.expand_path("../Cargo.lock", __dir__))
    block = lock.split("[[package]]").find { |part| part.match?(/^name = "#{name}"$/) }
    raise "no #{name} in Cargo.lock" unless block

    block[/^version = "([^"]+)"/, 1]
  end

  def with_engine_env(value)
    old = ENV["RHOELLA_ENGINE"]
    ENV["RHOELLA_ENGINE"] = value
    yield
  ensure
    old ? ENV["RHOELLA_ENGINE"] = old : ENV.delete("RHOELLA_ENGINE")
  end

  it "is nil when the native extension is not loaded" do
    skip "the native extension is loaded" if Rhoella::Native.available?

    expect(Rhoella::Native.build_info).to be_nil
  end

  it "is a frozen Record naming the toolchain and the locked crates" do
    skip "the native extension is not loaded" unless Rhoella::Native.available?

    info = Rhoella::Native.build_info
    expect(info).to be_a(Rhoella::Record)
    expect(info).to be_frozen
    expect(info.rustc).to match(/\A\d+\.\d+\.\d+(-[a-z]+)?\z/)
    expect(info.rustc_commit).to match(/\A[0-9a-f]{7,40}\z/)
    expect(info.rustc_date).to match(/\A\d{4}-\d{2}-\d{2}\z/)
    expect(info.target).to match(/\A[a-z0-9_]+(-[a-z0-9_]+){2,3}\z/)
    expect(info.profile).to match(/\A(release|debug)\z/)
    expect(info.core).to eq(locked("rhoella"))
    expect(info.magnus).to eq(locked("magnus"))
    # magnus 0.9.5 carries the rb_len_t casts (Ruby 4.1 on Windows): the
    # vendored 0.9.4 [patch.crates-io] copy is no longer patched in
    # (rhoella/rhoella#388, rhoella/rhoella#379).
    expect(info.magnus_vendored).to be(false)
  end

  it "describes the build, not the engine selection" do
    skip "the native extension is not loaded" unless Rhoella::Native.available?

    on_rust = Rhoella::Native.build_info
    on_ruby = with_engine_env("ruby") do
      expect(Rhoella::Native.engine).to eq("ruby")
      Rhoella::Native.build_info
    end
    expect(on_ruby).to eq(on_rust)
  end
end
