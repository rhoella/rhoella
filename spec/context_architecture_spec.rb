# frozen_string_literal: true

require "spec_helper"
require "timeout"

# The Context architecture (owner ruling 2026-12-23): global read-only
# content CAN be shared between Ractors — one deep-frozen, shareable
# object per artifact that every Ractor reads by identity
# (Rhoella::Data). Context information is NOT shared unless explicitly
# useful and safe — each thread of execution owns its own
# Rhoella::Context (compiled state and its own data copies).
RSpec.describe "The Context architecture" do
  def ractor_value(probe)
    ractor = Ractor.new(&probe)
    Timeout.timeout(60) do
      defined?(Ractor::Port) ? ractor.value : ractor.take
    end
  end

  before { Rhoella.publish_ractor_state! }

  it "shares one read-only artifact object by identity with worker Ractors" do
    main = Rhoella::Data.fetch(:cldr, "spec:shared-artifact") do
      { "k" => %w[a b], "deep" => { "table" => [[1, 2], [3, 4]] } }
    end
    expect(Ractor.shareable?(main)).to be(true)
    expect(Rhoella::Data.shared(:cldr, "spec:shared-artifact")).to equal(main)

    # The worker reads the shared object without running its own loader.
    worker = ractor_value(proc do
      Rhoella::Data.fetch(:cldr, "spec:shared-artifact") do
        raise "the worker re-parsed data the main Ractor already loaded"
      end
    end)
    expect(worker).to equal(main)
  end

  it "gives a worker a shareable copy for data the main Ractor has not loaded" do
    got = ractor_value(proc do
      Rhoella::Data.fetch(:cldr, "spec:worker-only") { { "a" => [1, { "b" => "c" }] } }
    end)
    expect(Ractor.shareable?(got)).to be(true)

    # A worker never writes the shared store — only the main Ractor does.
    expect(Rhoella::Data.shared(:cldr, "spec:worker-only")).to be_nil
  end

  it "publishes resolved directories to the shared data layer" do
    expect(Rhoella::Data.dir(:cldr)).to be_a(String)
    expect(Ractor.shareable?(Rhoella::Data.dir(:cldr))).to be(true)
    expect(Rhoella::Data.dir(:punctuation)).to be_a(String)
  end

  it "keeps a per-Ractor context that is never shared" do
    main = Rhoella::Context.current
    expect(Ractor.shareable?(main)).to be(false)
    expect(Rhoella::Context.current).to equal(main)

    worker = ractor_value(proc { Rhoella::Context.current.object_id })
    expect(worker).not_to eq(main.object_id)
  end

  it "compiles state into the context, never into the shared data" do
    Rhoella::Context.current.memo([:cldr, :spec_state]) { {} }["main"] = true
    worker = ractor_value(proc do
      Rhoella::Context.current.memo([:cldr, :spec_state]) { {} }["worker"] = true
      Rhoella::Context.current.peek([:cldr, :spec_state])
    end)
    expect(worker).to eq({ "worker" => true })
    expect(Rhoella::Context.current.peek([:cldr, :spec_state])).to eq({ "main" => true })

    Rhoella::Context.current.forget!(:cldr)
    expect(Rhoella::Context.current.peek([:cldr, :spec_state])).to be_nil
  end

  it "reset! drops the shared data and the context state together" do
    Rhoella::Data.fetch(:cldr, "spec:reset-artifact") { { "a" => 1 } }
    expect(Rhoella::Data.shared(:cldr, "spec:reset-artifact")).not_to be_nil

    Rhoella::Cldr.reset!
    expect(Rhoella::Data.shared(:cldr, "spec:reset-artifact")).to be_nil
    expect(Rhoella.spellout(3, locale: "ja")).to eq("三")
    expect(Rhoella::Data.dir(:cldr)).to be_a(String)
  end

  it "tracks the native core's data directory as shared read-only configuration" do
    previous = Rhoella::Data.dir(:core)
    Rhoella::Native.set_data_dir(Rhoella::Data.dir(:cldr))
    expect(Rhoella::Data.dir(:core)).to eq(Rhoella::Data.dir(:cldr))
    expect(Ractor.shareable?(Rhoella::Data.dir(:core))).to be(true)

    Rhoella::Native.set_data_dir(nil)
    expect(Rhoella::Data.dir(:core)).to be_nil
  ensure
    Rhoella::Native.set_data_dir(previous)
  end
end
