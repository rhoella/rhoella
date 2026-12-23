# frozen_string_literal: true

# The per-Ractor context layer (the Context architecture, owner ruling
# 2026-12-23): context information is NOT shared between Ractors unless
# explicitly useful and safe. Each thread of execution owns one Context
# — compiled state (RBNF rule groups, collation comparators) and the
# Ractor-local copies of data the main Ractor has not published yet —
# in a plain memo Hash. The module-level surfaces reach it through
# Context.current; Rhoella::Bundle is the Fluent context (its own
# object, constructed explicitly by the host).
#
# The shared READ-ONLY content lives in Rhoella::Data instead: one
# deep-frozen, shareable object per artifact that every Ractor reads by
# identity.
module Rhoella
  class Context
    SLOT = :rhoella_context

    class << self
      # The calling thread's context: created on first use, owned by this
      # thread, never shared. A Ractor's threads each get their own
      # context — sharing one would make the memo a data race.
      def current
        context = Thread.current[SLOT]
        context || (Thread.current[SLOT] = new)
      end

      # Run the block with `context` as the calling thread's current
      # context (the explicit-context seam: `Rhoella.spellout(3,
      # locale: "ja", context: ctx)`); restores the previous context
      # afterwards. nil is a no-op.
      def with(context)
        return yield if context.nil? || context.equal?(Thread.current[SLOT])

        previous = Thread.current[SLOT]
        Thread.current[SLOT] = context
        begin
          yield
        ensure
          Thread.current[SLOT] = previous
        end
      end
    end

    def initialize
      @memo = {}
    end

    # Read-through memo for this context's own state. Keys are arrays
    # starting with the owning surface (`[:cldr, :groups]`,
    # `[:collation, :comparators]`, `[:cldr, :data, path]`).
    def memo(key)
      return @memo[key] if @memo.key?(key)

      @memo[key] = yield
    end

    # The stored value without running a loader (diagnostics/specs).
    def peek(key)
      @memo[key]
    end

    # Drop every entry of one surface (reset!/data_path=): both the
    # compiled state and this context's data copies.
    def forget!(surface)
      @memo.reject! { |key, _| key.is_a?(Array) && key.first == surface }
      nil
    end
  end
end
