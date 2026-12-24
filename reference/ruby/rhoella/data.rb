# frozen_string_literal: true

# The shared read-only data layer (the Context architecture, owner
# ruling 2026-12-23): global read-only content CAN be shared between
# Ractors — one deep-frozen, shareable object per artifact that every
# Ractor reads by identity. Rhoella::Data is that layer for all three
# sealed surfaces: the resolved package directories and the loaded
# artifacts (manifests, baked JSON, punctuation profiles, derived
# indexes). The compiled state that BUILDS on this data (RBNF rule
# groups, collation comparators) and the per-Ractor copies live in
# Rhoella::Context instead — they are never shared.
#
# Mechanics: the module ivars hold only shareable values (a frozen
# store Hash, a frozen dirs Hash), written by the main Ractor only —
# a worker Ractor may read a module ivar when the value is shareable
# but may never write one. A worker that asks for data the main Ractor
# has not loaded parses its own shareable copy into its Context; the
# shared store is untouched until the main Ractor loads it too.
module Rhoella
  module Data
    class << self
      # Read-through fetch of one read-only value. `surface` is one of
      # :cldr / :collation / :punctuation; `key` is the surface's
      # artifact path ("calendars/ja.json"), "manifest.json", or an
      # "index:<name>" derived set. The loader runs at most once in the
      # main Ractor; workers either read the shared object or (when the
      # main Ractor has not loaded it yet) parse their own shareable
      # copy into their Context.
      def fetch(surface, key, &loader)
        value = shared(surface, key)
        return value if value

        value = Ractor.make_shareable(loader.call)
        if Ractor.current == Ractor.main
          remember(surface, key, value)
          shared(surface, key) || value
        else
          Context.current.memo([surface, :data, key]) { value }
        end
      end

      # The shared object, or nil when not loaded yet.
      def shared(surface, key)
        @store&.[]([surface, key])
      end

      # The resolved data location for a surface, or nil when it has not
      # been resolved in the main Ractor. For :cldr and :punctuation
      # this is the sealed package / profile-set directory; for
      # :collation it is the root table path (a directory or the
      # root.json file).
      def dir(surface)
        @dirs&.[](surface)
      end

      # Publish a resolved directory (main Ractor only; the caller's
      # resolution order — explicit path, installed gem, ENV — needs
      # RubyGems and $LOAD_PATH, which a worker may not touch).
      def publish_dir(surface, dir)
        return unless Ractor.current == Ractor.main
        return @dirs[surface] if @dirs&.key?(surface)
        return nil unless dir

        @dirs = Ractor.make_shareable((@dirs || {}).merge(surface => dir.freeze))
        dir
      end

      # Overwrite semantics for a location the host re-points explicitly
      # (the native core's data directory, Native.set_data_dir): every
      # call wins, nil detaches.
      def set_dir(surface, dir)
        return unless Ractor.current == Ractor.main

        dirs = (@dirs || {}).reject { |name, _| name == surface }
        @dirs = Ractor.make_shareable(dir ? dirs.merge(surface => dir.freeze) : dirs)
        dir
      end

      # Clear one surface: the shared dirs, the shared store entries and
      # the calling context's copies (reset!/data_path= on the surfaces).
      def drop(surface)
        return unless Ractor.current == Ractor.main

        @dirs = @dirs && Ractor.make_shareable(@dirs.reject { |name, _| name == surface })
        @store = @store && Ractor.make_shareable(@store.reject { |(name, _), _| name == surface })
        Context.current.forget!(surface)
        nil
      end

      # The host's explicit data-path configuration for a surface (the
      # data_path= seam): global read-only configuration next to the
      # resolved directories, never a module ivar. nil when unset.
      def explicit_path(surface)
        @explicit&.[](surface)
      end

      # Set (or clear, with nil) the explicit data-path configuration —
      # main Ractor only; data_path= calls this and then re-resolves.
      def set_explicit_path(surface, path)
        return unless Ractor.current == Ractor.main

        paths = (@explicit || {}).reject { |name, _| name == surface }
        @explicit = Ractor.make_shareable(path ? paths.merge(surface => path.freeze) : paths)
        path
      end

      # Host configuration — the data_path= seams and Native.set_data_dir —
      # is main-Ractor state: the shared layer is main-written, and the
      # native core's directory is process-global. A worker that called one
      # would silently diverge from the shared layer, or re-point the core
      # every Ractor reads (rhoella/rhoella#372). Loud, never silent.
      def main_only!(seam)
        return if Ractor.current == Ractor.main

        raise Ractor::IsolationError,
              "#{seam} is main-Ractor configuration — set it before spawning worker Ractors"
      end

      private

      def remember(surface, key, value)
        return if @store&.key?([surface, key])

        @store = Ractor.make_shareable((@store || {}).merge([surface, key] => value))
      end
    end
  end
end
