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
      # Resets the caches, then resolves and publishes the directory
      # immediately — a worker Ractor spawned after this call needs no
      # publish step. A broken path still raises loudly at the surface call.
      def data_path=(path)
        Data.main_only!("Rhoella::Punctuation.data_path=")
        Data.set_explicit_path(:punctuation, path)
        reset!
        begin
          resolved_data_dir
        rescue Error
          nil
        end
      end

      # Clear resolution and the caches derived from it (hosts/tests
      # manipulating ENV call this; data_path= does it internally): the
      # shared data layer drops this surface, the calling context forgets
      # its copies.
      def reset!
        Data.drop(:punctuation)
        Context.current.forget!(:punctuation)
        nil
      end

      # The profile set the source carries, in manifest order.
      def locales(context: nil)
        Context.with(context) { manifest["profiles"].keys }
      end

      # The traditions a locale carries, in profile order (ja carries
      # jis and koumbun; zh-CN carries one).
      def variants(locale, context: nil)
        Context.with(context) do
          load_profile(resolve_key(locale, warn_legacy: true) || miss(locale))["variants"].keys
        end
      end

      # Resolve a written-language identity to its canonical profile key
      # (e.g. "zho-Hant-HK", "jpn-Jpan", "eng-Latn"), or nil when no profile
      # matches unambiguously. Accepts a full BCP-47 / ISO 24229 tag and
      # optional separate script:/region: components (region: accepts either
      # a bare ISO 3166-1 / UN M.49 code like "HK" or a full tag like
      # "zh-HK"). Pure lookup — never raises on a miss and never warns.
      def resolve(locale, script: nil, region: nil, context: nil)
        Context.with(context) do
          return nil if locale.nil? || locale.to_s.empty?

          tag = compose_tag(locale, script: script, region: region)
          resolve_key(tag, warn_legacy: false)
        end
      end

      # Canonical identity metadata for a resolvable locale: locale,
      # languageCode, scriptCode, countryCode (when region-bound), and
      # default_variant. Returns nil when unresolvable.
      def metadata(locale, script: nil, region: nil, context: nil)
        Context.with(context) do
          key = resolve(locale, script: script, region: region)
          return nil unless key

          data = load_profile(key)
          {
            "locale" => data["locale"],
            "languageCode" => data["languageCode"],
            "scriptCode" => data["scriptCode"],
            "countryCode" => data["countryCode"],
            "default_variant" => data["default_variant"],
          }.compact.freeze
        end
      end

      # The profile for a locale: the default variant by default, or a named
      # one (`variant: :koumbun`). The returned hash is deep-frozen — a
      # renderer reads it, it never writes it. Raises Error for a locale or a
      # variant the profiles lack, naming what is available (never a silent
      # fallback to another locale's punctuation: the traditions disagree
      # about the comma itself).
      def profile(locale, variant: nil, overrides: nil, context: nil)
        Context.with(context) do
          key = resolve_key(locale, warn_legacy: true) || miss(locale)
          data = load_profile(key)

          name = variant ? variant.to_s : data["default_variant"]
          found = data["variants"][name]
          miss_variant(key, name) unless found

          next found unless overrides

          # The document override tier (rhoella#103 — the FOURTH provenance
          # tier, above authored_default/current_flavour/prescribed): the
          # caller's explicit choices sit on top of the profile, but they
          # can only SELECT among the choices the profile's own data admits —
          # an unknown construct or an unnameable choice is the same loud
          # miss as an unknown variant. The profile never hard-locks a
          # choice; it also never invents one.
          resolved = resolve_overrides(found, overrides, key, name)
          deep_freeze(deep_merge(found, { "constructs" => resolved }))
        end
      end

      # Overrides normalize to their merged values:
      #   - a String naming a form in the construct's `forms:` map selects
      #     that WHOLE form (the construct renders the selected shape; the
      #     selected name is recorded under `selected_form`);
      #   - a Hash deep-merges structurally (the construct's own bytes
      #     overridden in place — e.g. one mark's byte choice);
      #   - anything else, or a String no forms map names, is the loud
      #     miss: the profile admits choices, it does not accept prose.
      def resolve_overrides(variant, overrides, key, name)
        overrides.to_h { |k, v| [k.to_s, v] }.each_with_object({}) do |(construct, value), out|
          unless CONSTRUCTS.include?(construct)
            raise Error, "override #{construct.inspect} for #{key}/#{name} names no construct " \
                         "(the inventory carries: #{CONSTRUCTS.join(', ')})"
          end

          construct_data = variant.dig("constructs", construct) || {}
          forms = construct_data["forms"]

          if value.is_a?(String)
            unless forms.is_a?(Hash) && forms.key?(value)
              raise Error, "override #{construct.inspect} for #{key}/#{name} names no form the " \
                           "profile carries (forms: #{forms ? forms.keys.join(', ') : 'none'})"
            end

            merged = deep_merge(construct_data.reject { |k,| k == "forms" }, forms[value])
            merged["selected_form"] = value
            merged["forms"] = construct_data["forms"]
            out[construct] = merged
          elsif value.is_a?(Hash)
            out[construct] = deep_merge(construct_data, deep_stringify(value))
          else
            raise Error, "override #{construct.inspect} for #{key}/#{name} is #{value.inspect} — " \
                         "name a form the profile carries or merge a structure; the profile " \
                         "does not accept prose"
          end
        end
      end

      def deep_merge(base, override)
        base.merge(override) do |_key, old, new|
          if old.is_a?(Hash) && new.is_a?(Hash)
            deep_merge(old, new)
          else
            new
          end
        end
      end

      # Override structures carry symbol keys at the call site; the profile
      # data is all-String — the merge must see one key space.
      def deep_stringify(value)
        case value
        when Hash then value.each_with_object({}) { |(k, v), out| out[k.to_s] = deep_stringify(v) }
        when Array then value.map { |v| deep_stringify(v) }
        else value
        end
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
      # of different data. The main Ractor resolves and publishes the
      # directory to the shared data layer (Rhoella::Data); a worker
      # reads the published one.
      def resolved_data_dir
        Data.dir(:punctuation) ||
          (Data.publish_dir(:punctuation, resolve_data_dir) if Ractor.current == Ractor.main)
      end

      # Resolve the profile directory in the main Ractor and publish it
      # to the shared data layer for non-main Ractors. Call before
      # spawning workers; every main-side resolution publishes too.
      def publish_ractor_state!
        return unless Ractor.current == Ractor.main

        resolved_data_dir
        nil
      end

      private

      def data_dir
        resolved_data_dir or raise Error, MISSING_DATA_MESSAGE
      end

      def resolve_data_dir
        check_candidate(Data.explicit_path(:punctuation)) ||
          check_candidate(shipped_data_path) ||
          check_candidate(ENV["RHOELLA_PUNCTUATION_DATA"])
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

      # The seal: {locale => {"file" => …, "sha256" => …}}, plus the schema
      # tag — shared read-only data (Rhoella::Data).
      def manifest
        Data.fetch(:punctuation, "manifest.json") do
          JSON.parse(File.read(File.join(data_dir, "manifest.json")))
        end
      end

      # A verified, materialized profile — shared read-only through
      # Rhoella::Data: one deep-frozen object every Ractor reads by
      # identity.
      def load_profile(key)
        Data.fetch(:punctuation, "profiles/#{key}") do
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
          deep_freeze(materialize(validate(YAML.safe_load(raw), key)))
        end
      end

      # A construct that declares named alternatives (default_form + forms,
      # the 甲式/乙式 shape) materializes its DEFAULT form onto the
      # construct itself: the renderer contract stays uniform — every
      # construct carries its active shape directly — and `selected_form`
      # records the choice for the override tier (rhoella#103). The forms
      # map survives beside it: the nameable choices stay introspectable,
      # and an override validates against them.
      def materialize(data)
        data["variants"].each_value do |variant|
          variant["constructs"].each do |name, construct|
            next unless construct.is_a?(Hash) # forbidden_marks/unused_marks
                                              # are plain lists
            forms = construct["forms"]
            default = construct["default_form"]
            next unless forms.is_a?(Hash) && default

            selected = forms[default] or
              raise Error, "construct #{name.inspect} names default form #{default.inspect}, " \
                           "which its forms do not carry"
            merged = deep_merge(construct.reject { |k,| k == "forms" }, selected)
            merged["selected_form"] = default
            merged["forms"] = forms
            variant["constructs"][name] = merged
          end
        end
        data
      end

      # A profile is read through fixed paths, so its shape is part of the
      # contract: the schema tag, the locale, the default variant, and the
      # full construct inventory in every variant. Anything else is a broken
      # profile, loud at load rather than a nil deep in a renderer.
      def validate(data, key)
        raise Error, "profile #{key.inspect} does not carry schema #{SCHEMA}" unless data["schema"] == SCHEMA
        raise Error, "profile #{key.inspect} carries no locale" unless data["locale"] == key
        raise Error, "profile #{key.inspect} carries no languageCode" unless data["languageCode"].is_a?(String) &&
          !data["languageCode"].empty?
        raise Error, "profile #{key.inspect} carries no scriptCode" unless data["scriptCode"].is_a?(String) &&
          !data["scriptCode"].empty?
        identity = "#{data['languageCode']}-#{data['scriptCode']}"
        raise Error, "profile #{key.inspect} does not start with its own identity #{identity}" unless key.start_with?(identity)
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

      # Resolution (rhoella#102): written-language codes, matched by
      # COMPONENTS — never by stripping subtags off a string. In order:
      #
      #   1. the exact profile key;
      #   2. the seal's legacy map (whole conversion — `ja` → `jpn-Jpan` —
      #      with a loud warning; no subtag-stripping ever runs on a legacy
      #      key, so a Hant tag can never inherit the Simplified mapping);
      #   3. structured matching: the request parses into (language, script,
      #      country); candidates are profiles whose languageCode matches the
      #      request's language exactly or through a language-level alias,
      #      whose scriptCode matches the request's script EXACTLY, and the
      #      country refines before any fallthrough. A script-crossing match
      #      is a refusal by construction (`zh-Hant-*` can never reach
      #      `zho-Hans`); a bare language or bare script alone is a named
      #      miss; an unresolvable country ambiguity is a named miss too.
      def resolve_key(locale, warn_legacy:)
        key = locale.to_s.tr("_", "-")
        return key if manifest["profiles"].key?(key)

        if (legacy = legacy_map[key])
          if warn_legacy
            warn "rhoella: the punctuation profile #{key.inspect} is legacy — " \
                 "resolve #{legacy.inspect} instead (the seal's legacy map)"
          end
          return legacy
        end

        structured_match(key)
      end

      def compose_tag(locale, script:, region:)
        raw = locale.to_s.tr("_", "-")
        return raw if script.nil? && region.nil?

        parts = raw.split("-")
        language = parts.shift
        return raw unless language

        tag_script = parts.find { |t| script_subtag?(t) }
        tag_country = parts.find { |t| country_subtag?(t) }
        reg_script, reg_country = parse_region_arg(region)
        arg_script = script.to_s
        eff_script = tag_script || reg_script || (arg_script if script_subtag?(arg_script))
        eff_country = tag_country || reg_country
        [language, eff_script, eff_country].compact.join("-")
      end

      def parse_region_arg(region)
        return [nil, nil] if region.nil? || region.to_s.empty?

        parts = region.to_s.tr("_", "-").split("-")
        if parts.length == 1
          code = parts.first
          return [nil, country_subtag?(code) ? code : nil]
        end
        rest = parts[1..]
        [rest.find { |t| script_subtag?(t) }, rest.find { |t| country_subtag?(t) }]
      end

      def script_subtag?(tag)
        tag.length == 4 && tag.match?(/\A[A-Z][a-z]{3}\z/)
      end

      def country_subtag?(tag)
        (tag.length == 2 && tag.match?(/\A[A-Z]{2}\z/)) ||
          (tag.length == 3 && tag.match?(/\A\d{3}\z/))
      end

      # The seal's legacy map: {legacy tag => profile key}, part of the
      # sealed data (a retirement is a re-seal, never a code change).
      def legacy_map
        Data.fetch(:punctuation, "index:legacy_map") { manifest["legacy"] || {} }
      end

      # The language-level alias: a BCP-47 primary tag (ja, zh, en) to the
      # profile's ISO 639-2/3 languageCode (jpn, zho, eng), read off the
      # verified profiles' own aliases.
      def language_aliases
        Data.fetch(:punctuation, "index:language_aliases") do
          locales.each_with_object({}) do |key, map|
            profile = load_profile(key)
            profile["aliases"].to_a.each do |tag|
              primary = tag.tr("_", "-").split("-").first
              map[primary] ||= profile["languageCode"]
            end
            primary = key.split("-").first
            map[primary] ||= profile["languageCode"]
          end
        end
      end

      # The structured component match. Returns the profile key or nil.
      #
      # The lanes: an explicit script filters EXACTLY (a script-crossing
      # request refuses by construction); the country refines first (a
      # region identifies its tradition — and its script, when the request
      # names none); a single country-agnostic candidate resolves whether or
      # not a script or non-splitting region was stated (en-Latn, en-Latn-US,
      # ja-Jpan → unambiguous; zho, zh-Hant, zh-Hant-MO stay named misses).
      def structured_match(request)
        tags = request.split("-")
        language = tags.shift
        return nil unless language

        script = tags.find { |t| t.length == 4 } # ISO 15924 alphabetic
        country = tags.find { |t| t.length == 2 || t =~ /\A\d{3}\z/ }

        wanted_language = language_aliases[language]
        return nil unless wanted_language

        candidates = locales.select { |key| load_profile(key)["languageCode"] == wanted_language }
        candidates = candidates.select { |key| load_profile(key)["scriptCode"] == script } if script
        return nil if candidates.empty?

        if country
          by_country = candidates.find { |key| load_profile(key)["countryCode"] == country }
          return by_country if by_country
        end

        if candidates.length == 1 && load_profile(candidates.first)["countryCode"].nil?
          return candidates.first
        end

        nil # ambiguous: the script or the region is undecidable — named miss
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
