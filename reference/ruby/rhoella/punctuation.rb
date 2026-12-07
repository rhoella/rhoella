# frozen_string_literal: true

require "digest"
require "json"
require "yaml"

module Rhoella
  # The punctuation-profile loader (rhoella#90): lazy, checksum-verified
  # loads of the construct-typed punctuation profiles under
  # profiles/punctuation/. A profile is l10n CONFIG a renderer reads —
  # rhoella holds no punctuation algorithm here: nothing in this module
  # inserts a mark into text or decides where a sentence ends.
  #
  # Punctuation is a NEW artifact family, not a CLDR bake: the sealed
  # rhoella-cldr package carries list patterns and no delimiters, quotes or
  # typography artifacts, so these profiles are authored, sealed and
  # shipped here. The data resolves in a fixed order: the explicit path
  # (Rhoella::Punctuation.data_path =), the profiles shipped with this gem,
  # ENV["RHOELLA_PUNCTUATION_DATA"]; none found → Error naming the remedy.
  #
  # The grammar the data encodes — span types, terminator placement,
  # nesting by content, boundary-class spacing, two-phase realization and
  # the provenance tiers — is specified in docs/punctuation-profile.md.
  module Punctuation
    # The remedy named when no profile source resolves.
    MISSING_DATA_MESSAGE = "no punctuation profiles found — reinstall the rhoella gem " \
      "(or set RHOELLA_PUNCTUATION_DATA, or pass Rhoella::Punctuation.data_path = ...)".freeze

    # The construct inventory every profile carries. A profile may declare a
    # construct `unused: true` (the tradition has no such construct) but may
    # neither omit one nor invent a new one: the grammar is fixed so two
    # locales can be read through the same paths.
    CONSTRUCTS = %w[
      sentence pause forbidden_marks unused_marks quote parenthetical label
      range ellipsis repetition dash emphasis proper_name separator slash
      title list_marker reference boundary_spacing position
    ].freeze

    # The schema tag a profile file must carry.
    SCHEMA = "rhoella.punctuation/v1"

    class Error < Rhoella::Error; end

    class << self
      # The explicit data-path seam (hosts/tests): point the loader at a
      # profiles directory, bypassing the shipped-profiles/ENV resolution.
      def data_path=(path)
        @data_path = path
        reset!
      end

      # Clear resolution and the caches derived from it.
      def reset!
        @data_dir = nil
        @profiles = nil
        @manifests = nil
        @aliases = nil
        nil
      end

      # The profile set the source carries, in manifest order.
      def locales
        manifest["profiles"].keys
      end

      # The traditions a locale carries, in profile order (ja carries
      # jis and koumbun; zh-CN carries one).
      def variants(locale)
        load_profile(resolve(locale) || miss(locale))["variants"].keys
      end

      # The profile for a locale: the default variant by default, or a named
      # one (`variant: :koumbun`). The returned hash is deep-frozen — a
      # renderer reads it, it never writes it. Raises Error for a locale or a
      # variant the profiles lack, naming what is available (never a silent
      # fallback to another locale's punctuation: the traditions disagree
      # about the comma itself).
      def profile(locale, variant: nil)
        key = resolve(locale) || miss(locale)
        data = load_profile(key)

        name = variant ? variant.to_s : data["default_variant"]
        found = data["variants"][name]
        miss_variant(key, name) unless found

        found
      end

      # Verify every profile against the seal (CI gate — no network, no
      # re-seal; also exercised on every load).
      def verify!
        manifest["profiles"].each_key { |key| load_profile(key) }
        true
      end

      # The resolution order's shipped arm: the profiles directory inside
      # this gem (reference/ruby/rhoella → the gem root → profiles/). nil
      # when the gem was built without it (the ENV arm then carries the
      # data).
      def shipped_data_path
        dir = File.expand_path("../../../profiles/punctuation", __dir__)
        File.file?(File.join(dir, "manifest.json")) ? dir : nil
      end

      # The profile directory this module reads: explicit path, then the
      # shipped profiles, then ENV. A candidate that exists but carries no
      # seal is broken — loud Error naming it, never a silent substitution
      # of different data.
      def resolved_data_dir
        @data_dir ||= check_candidate(@data_path) ||
          check_candidate(shipped_data_path) ||
          check_candidate(ENV["RHOELLA_PUNCTUATION_DATA"])
      end

      private

      def data_dir
        resolved_data_dir or raise Error, MISSING_DATA_MESSAGE
      end

      def check_candidate(candidate)
        return nil unless candidate

        expanded = File.expand_path(candidate)
        return nil unless File.directory?(expanded)
        raise Error, broken_path_message(expanded) unless File.file?(File.join(expanded, "manifest.json"))

        expanded
      end

      def broken_path_message(path)
        "the punctuation data path #{path.inspect} carries no manifest.json — not a sealed " \
        "profile set (point data_path:/RHOELLA_PUNCTUATION_DATA at the profiles directory, " \
        "or reinstall the rhoella gem)"
      end

      # The seal: {locale => {"file" => …, "sha256" => …}}, plus the schema tag.
      def manifest
        (@manifests ||= {})[data_dir] ||=
          JSON.parse(File.read(File.join(data_dir, "manifest.json")))
      end

      def load_profile(key)
        ((@profiles ||= {})[data_dir] ||= {})[key] ||= begin
          entry = manifest.dig("profiles", key)
          raise Error, "profile #{key.inspect} is not in the seal" unless entry

          raw = File.binread(File.join(data_dir, entry["file"]))
          actual = Digest::SHA256.hexdigest(raw)
          unless actual == entry["sha256"]
            raise Error, "checksum mismatch for #{entry["file"].inspect}: expected " \
                         "#{entry['sha256']}, got #{actual} — the sealed profile was modified; " \
                         "re-run tools/seal_punctuation.rb"
          end
          raw.force_encoding(Encoding::UTF_8)
          deep_freeze(validate(YAML.safe_load(raw), key))
        end
      end

      # A profile is read through fixed paths, so its shape is part of the
      # contract: the schema tag, the locale, the default variant, and the
      # full construct inventory in every variant. Anything else is a broken
      # profile, loud at load rather than a nil deep in a renderer.
      def validate(data, key)
        raise Error, "profile #{key.inspect} does not carry schema #{SCHEMA}" unless data["schema"] == SCHEMA
        raise Error, "profile #{key.inspect} carries no locale" unless data["locale"] == key
        raise Error, "profile #{key.inspect} carries no variants" unless data["variants"].is_a?(Hash) &&
          !data["variants"].empty?

        unless data["variants"].key?(data["default_variant"])
          raise Error, "profile #{key.inspect} names default variant #{data['default_variant'].inspect}, " \
                       "which it does not carry"
        end

        data["variants"].each do |name, variant|
          missing = CONSTRUCTS - variant["constructs"].keys
          extra = variant["constructs"].keys - CONSTRUCTS
          unless missing.empty? && extra.empty?
            raise Error, "variant #{key}/#{name} must carry exactly the construct inventory " \
                         "(missing: #{missing.inspect}, unknown: #{extra.inspect})"
          end
        end
        data
      end

      # Locale resolution: the exact key, then the profile aliases, then
      # subtags stripped from the right with both checked at each rung
      # ("zh-Hans-CN" → "zh-Hans" → "zh"). Aliases exist because a locale
      # tag is not a tradition: `zh` in the GB flavour means Simplified
      # Chinese and the ladder alone would never reach "zh-CN" from
      # "zh-Hans-CN".
      def resolve(locale)
        tags = locale.to_s.tr("_", "-").split("-")
        until tags.empty?
          candidate = tags.join("-")
          return candidate if manifest["profiles"].key?(candidate)
          return aliases[candidate] if aliases[candidate]

          tags.pop
        end
        nil
      end

      def aliases
        (@aliases ||= {})[data_dir] ||= locales.each_with_object({}) do |key, map|
          # Read off the VERIFIED profile: an alias list is part of the sealed
          # data, never a second parse outside the checksum.
          load_profile(key)["aliases"].to_a.each { |tag| map[tag] = key }
        end
      end

      def miss(locale)
        raise Error, "no punctuation profile for locale #{locale.inspect} (profiles carry: " \
                     "#{locales.join(', ')})"
      end

      def miss_variant(key, name)
        raise Error, "no punctuation variant #{name.inspect} for #{key.inspect} " \
                     "(carries: #{load_profile(key)['variants'].keys.join(', ')})"
      end

      def deep_freeze(obj)
        case obj
        when Hash then obj.each { |_, value| deep_freeze(value) }.freeze
        when Array then obj.each { |value| deep_freeze(value) }.freeze
        else obj.freeze
        end
      end
    end
  end
end
