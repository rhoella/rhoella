# frozen_string_literal: true

# The UTS#10 collation comparator over the sealed root table
# (rhoella#27): the UCA CollationTest's normative ordering semantics —
# per-codepoint NFD decomposition; combining clusters (head + nonzero-
# ccc mark run) canonically reordered BEFORE matching; contraction
# matching, longest candidate first, with S2.1.2/D33/D34 discontiguous
# seeking (nonzero-ccc tails only; same-ccc and ccc-0 marks block);
# skipped marks' elements after the contraction's; UCA implicit
# weights. The Ruby module is the reference engine — the PRODUCTION
# comparator lives in rhoella-rs and byte-matches these keys.
#
# Data resolution mirrors Rhoella::Cldr: the explicit path
# (Rhoella::Collation.data_path =), the rhoella-cldr gem's sealed
# package (data/collation/root.json), then RHOELLA_COLLATION_DATA.

require "digest"
require "json"

module Rhoella
  module Collation
    MISSING_DATA_MESSAGE = "no collation data found — install the rhoella-cldr gem " \
      "(or set RHOELLA_COLLATION_DATA, or pass Rhoella::Collation.data_path = ...)".freeze

    class Error < StandardError; end

    autoload :NFD_DECOMPOSITIONS, "rhoella/collation_nfd"

    # UTS#10 Table 16 implicit weights (two collation elements
    # [.AAAA.0020.0002][.BBBB.0000.0000]) for codepoints the table does
    # not carry.
    # the Table-16 "Core Han" row covers ONLY the CJK_Unified_Ideographs
    # (4E00-9FFF) and CJK_Compatibility_Ideographs (F900-FAFF) blocks;
    # ext-A (3400-4DB5) is "All other Han" (the file's own FA29/3400
    # ordering proves it)
    HAN_CORE_RANGES = [[0x4E00, 0x9FFF], [0xF900, 0xFAFF]].freeze
    HAN_OTHER_RANGES = [[0x3400, 0x4DBF], [0x20000, 0x2FA1F], [0x30000, 0x3134F],
                        [0x31350, 0x323AF]].freeze

    module_function

    # the AAAA/BBBB primary pair per Table 16
    def implicit_primaries(cp)
      if cp.between?(0x17000, 0x187FF) || cp.between?(0x18D00, 0x18D0F)
        [0xFB00, (cp - 0x17000) | 0x8000] # Tangut (+ Supplement)
      elsif cp.between?(0x18800, 0x18AFF)
        [0xFB01, (cp - 0x18800) | 0x8000] # Tangut Components
      elsif cp.between?(0x1B170, 0x1B2FF)
        [0xFB02, (cp - 0x1B170) | 0x8000] # Nushu
      elsif cp.between?(0x18B00, 0x18CFF)
        [0xFB03, (cp - 0x18B00) | 0x8000] # Khitan Small Script
      elsif cp.between?(0x18E00, 0x18F8F)
        [0xFB04, (cp - 0x18E00) | 0x8000] # Jurchen
      elsif HAN_CORE_RANGES.any? { |lo, hi| cp.between?(lo, hi) }
        [0xFB40 + (cp >> 15), (cp & 0x7FFF) | 0x8000] # core Han
      elsif HAN_OTHER_RANGES.any? { |lo, hi| cp.between?(lo, hi) }
        [0xFB80 + (cp >> 15), (cp & 0x7FFF) | 0x8000] # other Han
      else
        [0xFBC0 + (cp >> 15), (cp & 0x7FFF) | 0x8000] # unassigned
      end
    end

    def implicit_weights(cp)
      aaaa, bbbb = implicit_primaries(cp)
      [{ "p" => aaaa, "s" => 0x0020, "t" => 0x0002, "v" => 0 },
       { "p" => bbbb, "s" => 0x0000, "t" => 0x0000, "v" => 0 }]
    end

    # Per-codepoint canonical decomposition (NFD's expansion half, no
    # reordering) — the reference comparator's Ractor-safe normalization
    # (rhoella/rhoella#301): Hangul syllables algorithmically (UAX #15),
    # every other decomposable code point from the baked shareable
    # table; code points without a decomposition (surrogates included)
    # decompose to themselves. Pure data, no shared cache — safe from a
    # non-main Ractor.
    def decompose_codepoint(cp)
      if cp.between?(0xAC00, 0xD7A3)
        index = cp - 0xAC00
        t_index = index % 28
        lead = 0x1100 + index / 588
        vowel = 0x1161 + (index % 588) / 28
        t_index.zero? ? [lead, vowel] : [lead, vowel, 0x11A7 + t_index]
      else
        NFD_DECOMPOSITIONS[cp] || [cp]
      end
    end

    # The comparator for a locale (rhoella#38): the locale's baked
    # tailoring resolved through the subtag ladder onto the root table —
    # fallback = root (a locale without a baked tailoring sorts by
    # root), loud only when a baked tailoring is corrupt. The root
    # comparator when `locale` is nil.
    def for_locale(locale = nil, context: nil)
      Context.with(context) do
        comparators[locale&.to_s] ||= Comparator.new(root_data, tailoring: tailoring_for(locale))
      end
    end

    # --- runtime collation options (rhoella/rhoella#270) -----------------

    OPTION_KEYS = %i[strength case_first case_level numeric ignore_punctuation].freeze
    STRENGTHS = %i[primary secondary tertiary quaternary identical].freeze
    DEFAULT_OPTIONS = {
      strength: :tertiary, case_first: nil, case_level: false,
      numeric: false, ignore_punctuation: false
    }.freeze

    # Normalize the keyword options; nil = the default comparator path
    # (byte-identical to the pre-options engine).
    def normalize_options(options)
      return nil if options.empty?

      unknown = options.keys - OPTION_KEYS
      raise Error, "unknown collation option(s): #{unknown.join(', ')}" unless unknown.empty?

      strength = (options[:strength] || :tertiary).to_sym
      unless STRENGTHS.include?(strength)
        raise Error, "unknown strength #{strength.inspect} (one of #{STRENGTHS.join(', ')})"
      end

      case_first = options[:case_first]&.to_s
      unless case_first.nil? || %w[upper lower].include?(case_first)
        raise Error, "unknown case_first #{case_first.inspect} (upper or lower)"
      end

      normalized = {
        strength: strength, case_first: case_first,
        case_level: !!options[:case_level], numeric: !!options[:numeric],
        ignore_punctuation: !!options[:ignore_punctuation]
      }
      default = strength == :tertiary && case_first.nil? && !normalized[:case_level] &&
        !normalized[:numeric] && !normalized[:ignore_punctuation]
      default ? nil : normalized
    end

    # The UCA sort key bytes for one string under the locale's
    # collation (root when `locale` is nil) and the runtime options:
    # `strength:`, `case_first:`, `case_level:`, `numeric:`,
    # `ignore_punctuation:`. With no options the key is the pre-options
    # encoding (byte-identical); with options it is the fixed-width v2
    # encoding (8-byte tokens: base u32 BE, sub u32 BE; levels
    # terminated by a zero token). Raises Rhoella::Collation::Error
    # when no data source resolves.
    def sort_key(str, locale: nil, context: nil, **options)
      opts = normalize_options(options)
      if opts.nil?
        return Native.collation_sort_key(str, locale: locale) if Native.active?

        return for_locale(locale, context: context).sort_key(str.each_codepoint.to_a)
      end
      return Native.collation_sort_key(str, locale: locale, options: opts) if Native.active?

      for_locale(locale, context: context).sort_key_options(str.each_codepoint.to_a, opts)
    end

    # Byte-level collation of two strings: -1 / 0 / 1 under the
    # locale's collation (root when `locale` is nil) and the runtime
    # options (same keywords as sort_key).
    def compare(a, b, locale: nil, context: nil, **options)
      opts = normalize_options(options)
      if opts.nil?
        return Native.collation_compare(a, b, locale: locale) if Native.active?

        return for_locale(locale, context: context).compare(a.each_codepoint.to_a, b.each_codepoint.to_a)
      end
      return Native.collation_compare(a, b, locale: locale, options: opts) if Native.active?

      for_locale(locale, context: context).compare_options(a.each_codepoint.to_a, b.each_codepoint.to_a, opts)
    end

    # Collation-based substring search (rhoella/rhoella#270): the first
    # occurrence of `needle` in `haystack` under the options (the same
    # level streams as compare). Returns [start, end] as code-point
    # offsets into haystack (end exclusive), or nil. An empty needle
    # has no match.
    def search(haystack, needle, locale: nil, context: nil, **options)
      opts = normalize_options(options) || DEFAULT_OPTIONS
      if Native.active?
        return Native.collation_search(haystack, needle, locale: locale, options: opts)
      end

      for_locale(locale, context: context).search(haystack.each_codepoint.to_a, needle.each_codepoint.to_a, opts)
    end

    # The explicit data-path seam: resets the caches, then resolves and
    # publishes the root path immediately — a worker Ractor spawned
    # after this call needs no publish step. A broken path still raises
    # loudly at the surface call.
    def data_path=(path)
      Data.main_only!("Rhoella::Collation.data_path=")
      Data.set_explicit_path(:collation, path)
      reset!
      Native.set_data_dir(path) if Native.available?
      begin
        resolved_root_path
      rescue Error
        nil
      end
    end

    # Clear resolution and the caches derived from it (hosts/tests
    # manipulating ENV call this; data_path= does it internally): the
    # shared data layer drops this surface, the calling context forgets
    # its compiled comparators and copies.
    def reset!
      Data.drop(:collation)
      Context.current.forget!(:collation)
      nil
    end

    def comparator
      for_locale(nil)
    end

    # Compiled comparators are context state (per Ractor), never shared;
    # the root table and the tailorings they are built from are shared
    # read-only data (Rhoella::Data).
    def comparators
      Context.current.memo([:collation, :comparators]) { {} }
    end

    def root_data
      Data.fetch(:collation, "root.json") { JSON.parse(File.binread(root_path)) }
    end

    # The sealed per-locale tailoring payload (data/collation/
    # <locale>.json), checksum-verified against the package manifest and
    # shared read-only through Rhoella::Data; nil when the locale
    # (through the subtag ladder) has no baked tailoring. Loud when a
    # baked artifact fails its seal.
    def tailoring_for(locale)
      return nil if locale.nil?

      dir = package_dir
      return nil unless dir

      key = resolve(locale, tailoring_locales)
      return nil unless key

      relative = "collation/#{key}.json"
      Data.fetch(:collation, relative) do
        entry = manifest["artifacts"][relative]
        unless entry
          raise Error, "tailoring #{relative.inspect} is not in the package manifest"
        end

        raw = File.binread(File.join(dir, relative))
        actual = Digest::SHA256.hexdigest(raw)
        unless actual == entry["sha256"]
          raise Error, "checksum mismatch for #{relative.inspect}: expected #{entry['sha256']}, " \
                       "got #{actual} — the sealed package was modified; re-run tools/bake_collation.rb"
        end
        raw.force_encoding(Encoding::UTF_8)
        JSON.parse(raw)
      end
    end

    def tailoring_locales
      manifest["artifacts"].keys
                       .grep(%r{\Acollation/(.+)\.json\z}) { Regexp.last_match(1) }
                       .reject { |key| key == "root" }
    end

    def manifest
      Data.fetch(:collation, "manifest.json") do
        JSON.parse(File.read(File.join(package_dir, "manifest.json")))
      end
    end

    # Locale resolution: exact key first, then subtags stripped from the
    # right ("zh-Hant-TW" → "zh-Hant" → "zh") — the Cldr fallback law.
    def resolve(locale, available)
      parts = locale.to_s.tr("_", "-").split("-")
      until parts.empty?
        candidate = parts.join("-")
        return candidate if available.include?(candidate)

        parts.pop
      end
      nil
    end

    # The sealed package directory (the one carrying manifest.json and
    # collation/), or nil when the root table was resolved to a bare
    # file (no package → no tailorings).
    def package_dir
      sealed_package_dir(root_path)
    end

    # The package directory the Rust core reads for the collation
    # surfaces: root_path's resolution without raising — nil when nothing
    # resolves, or when the root table is a bare file outside a sealed
    # package (the core verifies the seal and cannot read one). Native's
    # seeding seam: the core resolves only an explicit directory or
    # RHOELLA_CLDR_DATA, and knows nothing of an installed gem.
    def resolved_package_dir
      path = resolved_root_path
      sealed_package_dir(path) if path
    end

    def root_path
      resolved_root_path or raise Error, MISSING_DATA_MESSAGE
    end

    # The root table's resolution order — the explicit path, the
    # installed rhoella-cldr gem, ENV["RHOELLA_COLLATION_DATA"] — nil
    # when nothing resolves. The main Ractor resolves and publishes the
    # directory to the shared data layer (Rhoella::Data); a worker reads
    # the published one.
    def resolved_root_path
      Data.dir(:collation) ||
        (Data.publish_dir(:collation, resolve_root_path) if Ractor.current == Ractor.main)
    end

    # Resolve the root table path in the main Ractor and publish it to
    # the shared data layer for non-main Ractors. Call before spawning
    # workers; every main-side resolution publishes too.
    def publish_ractor_state!
      return unless Ractor.current == Ractor.main

      resolved_root_path
      nil
    end

    def resolve_root_path
      check_root_candidate(Data.explicit_path(:collation)) ||
        check_root_candidate(gem_data_path) ||
        check_root_candidate(ENV["RHOELLA_COLLATION_DATA"])
    end

    def sealed_package_dir(root_json_path)
      dir = File.directory?(root_json_path) ? root_json_path : File.dirname(File.dirname(root_json_path))
      File.file?(File.join(dir, "manifest.json")) ? dir : nil
    end

    def check_root_candidate(candidate)
      return nil unless candidate

      expanded = File.expand_path(candidate)
      return expanded if File.file?(expanded)

      joined = File.join(expanded, "collation", "root.json")
      joined if File.file?(joined)
    end

    def gem_data_path
      require "rhoella/cldr"
      path = ::Rhoella::Cldr.gem_data_path
      path && File.join(path, "collation", "root.json")
    rescue LoadError, NameError
      nil
    end

    # ------------------------------------------------------------------
    # the comparator (the reference port of the gate-validated harness)
    # ------------------------------------------------------------------
    class Comparator
      attr_reader :table

      # tailoring: the sealed per-locale payload (rhoella#38) — "weights"
      # ({ key => [[p, ps, s, ss, t, ts, v], ...] }), "prefixes" ({ target
      # key => { prefix key => elements } }), "reorder_map" ([[lo, hi,
      # delta], ...]), "backwards_secondary", "case_first",
      # "suppress_contractions". With no tailoring the elements stay the
      # root 4-field hashes and the legacy key encoding — root keys are
      # byte-identical to the pre-tailoring engine.
      def initialize(root_json, tailoring: nil)
        @tailoring = tailoring
        @assigned_ranges = root_json["assigned_ranges"] || []
        @ccc_table = root_json["combining_classes"] || {}
        if tailoring
          @seven = true
          @table = {}
          root_json["weights"].each do |key, els|
            @table[key] = els.map { |el| [el["p"], 0, el["s"], 0, el["t"], 0, el["v"]] }
          end
          (tailoring["weights"] || {}).each { |key, els| @table[key] = els }
          @prefixes = tailoring["prefixes"] || {}
          @reorder_map = tailoring["reorder_map"] || []
          @backwards_secondary = !!tailoring["backwards_secondary"]
          @case_first = tailoring["case_first"]
          @alternate_shifted = tailoring["alternate"] == "shifted"
          @suppress = (tailoring["suppress_contractions"] || []).to_h { |hex| [hex.to_i(16), true] }
        else
          @seven = false
          @table = root_json["weights"]
          @prefixes = {}
          @reorder_map = []
          @backwards_secondary = false
          @case_first = nil
          @alternate_shifted = false
          @suppress = {}
        end
        # contraction keys indexed by FIRST codepoint, longest-first —
        # the greedy match then scans only that bucket
        @sequences = @table.keys.select { |k| k.include?(" ") && !suppressed?(k) }
                           .group_by { |k| k.split(" ").first.hex }
                           .transform_values { |ks| ks.sort_by { |k| -k.count(" ") } }
        # prefix rules indexed by the target's FIRST codepoint
        @prefix_targets = @prefixes.keys.group_by { |k| k.split(" ").first.hex }
        # the DUCET primaries of the ten ASCII digits (the numeric token)
        @digit_primaries = (0x30..0x39).map do |cp|
          entry = @table[cp.to_s(16)]
          next unless entry&.first

          el = entry.first
          el.is_a?(Array) ? el[0] : el["p"]
        end
      end

      def suppressed?(key)
        !@suppress.empty? && key.split(" ").any? { |hex| @suppress[hex.to_i(16)] }
      end

      def sequences_for(cp)
        @sequences[cp] || []
      end

      def prefix_rules_for(cp)
        @prefix_targets[cp] || []
      end

      # A prefix rule `prefix|target` matches when the text at i is the
      # target and the immediately preceding decomposed code points are
      # the prefix (already emitted — only the target consumes input).
      # Returns [elements, target_codepoint_count] or nil.
      def match_prefix_rule(target_key, cps, i)
        seq = target_key.split(" ").map { |h| h.to_i(16) }
        return nil unless cps[i, seq.length] == seq

        @prefixes[target_key].each do |prefix_key, els|
          prefix = prefix_key.split(" ").map { |h| h.to_i(16) }
          return [els, seq.length] if cps[i - prefix.length, prefix.length] == prefix
        end
        nil
      end

      def ccc(cp)
        @ccc_table[cp.to_s(16)].to_i
      end

      # per-codepoint canonical decomposition (NFD's expansion half, no
      # reordering) — memoized; surrogates have no decompositions and
      # ccc 0
      def decompose(cp)
        @decompose ||= {}
        @decompose[cp] ||= Collation.decompose_codepoint(cp)
      end

      def implicit_weights(cp)
        Collation.implicit_weights(cp)
      end

      def emit_own(els, cp)
        if (entry = @table[cp.to_s(16)])
          els.concat(entry)
        else
          els.concat(@seven ? implicit_seven(cp) : implicit_weights(cp))
        end
      end

      # The 7-field form of the implicit weights (tailored mode)
      def implicit_seven(cp)
        aaaa, bbbb = Collation.implicit_primaries(cp)
        [[aaaa, 0, 0x0020, 0, 0x0002, 0, 0], [bbbb, 0, 0, 0, 0, 0, 0]]
      end

      def emit_matched(els, consumed)
        els.concat(@table[consumed[:key]])
        consumed[:skipped].each { |c| emit_own(els, c) }
      end

      # one contraction-candidate match attempt over cps[i...] (UTS#10
      # S2.1.2 + D33/D34): the starter must match exactly; a tail is
      # sought discontiguously ONLY when its ccc is nonzero (ccc-0
      # tails match contiguously only); a non-matching intervening mark
      # is skipped iff its ccc is nonzero AND differs from the sought
      # tail's ccc. Skipped marks' elements follow the contraction's.
      def match_contraction(key, cps, i, bound)
        seq = key.split(" ").map { |h| h.hex }
        pos = i + 1
        skipped = []
        seq[1..].each do |expected|
          seek_ccc = ccc(expected)
          seek = !seek_ccc.zero?
          found = false
          while pos < bound
            c = cps[pos]
            if c == expected
              found = true
              pos += 1
              break
            elsif seek && (ccc2 = ccc(c)) != 0 && ccc2 != seek_ccc
              skipped << c
              pos += 1
            else
              break
            end
          end
          return nil unless found
        end
        { key: key, pos: pos, skipped: skipped }
      end

      def elements_cps(cps)
        els = []
        cps = cps.flat_map { |cp| decompose(cp) }
        i = 0
        while i < cps.length
          # the combining cluster: the head (a ccc-0 starter or a mark
          # at the segment start) plus its following mark run (nonzero
          # ccc); any ccc-0 code point ends the run. The reorderable
          # range is canonically reordered BEFORE matching — canonical
          # equivalence demands permuted clusters weigh identically.
          j = i + 1
          j += 1 while j < cps.length && !ccc(cps[j]).zero?
          head_is_mark = !ccc(cps[i]).zero?
          lo = head_is_mark ? i : i + 1
          canonical_sort!(cps, lo...j) if j > lo

          matched = false
          # prefix contextual rules first (X|Y: Y weighted after the
          # preceding context X — the prefix is already emitted, only
          # the target consumes input)
          unless @prefix_targets.empty? || head_is_mark
            prefix_rules_for(cps[i]).each do |target_key|
              rule = match_prefix_rule(target_key, cps, i)
              next unless rule

              els.concat(rule[0])
              i += rule[1]
              matched = true
              break
            end
          end
          unless matched
            sequences_for(cps[i]).each do |k|
              consumed = match_contraction(k, cps, i, cps.length)
              next unless consumed

              emit_matched(els, consumed)
              i = consumed[:pos]
              matched = true
              break
            end
          end
          unless matched
            emit_own(els, cps[i]) unless head_is_mark
            # no contraction at the head: the mark run is re-walked
            # with contraction attempts at each mark; unmatched marks
            # weigh individually
            rewalk_end = j
            if j > lo
              m = lo
              while m < j
                consumed = nil
                sequences_for(cps[m]).each do |k|
                  consumed = match_contraction(k, cps, m, cps.length)
                  break if consumed
                end
                if consumed
                  emit_matched(els, consumed)
                  rewalk_end = consumed[:pos] if consumed[:pos] > rewalk_end
                  m = consumed[:pos]
                else
                  emit_own(els, cps[m])
                  m += 1
                end
              end
            end
            i = rewalk_end
          end
        end
        els
      end

      # stable canonical ordering of a non-starter run (UTS#15)
      def canonical_sort!(cps, range)
        segment = cps[range]
        cps[range] = segment.each_index.sort_by { |j| ccc(segment[j]) }
                            .map { |j| segment[j] }
      end

      # the UCA sort key: shifted variable-length weight encoding
      # (1-byte hi 0x01, 2-byte hi+1), levels separated by 0x01, the
      # variable-order tiebreak last
      def sort_key_cps(cps)
        return sort_key_tailored(cps) if @seven

        els = elements_cps(cps)
        key = +""
        [0, 1, 2].each do |level|
          field = %w[p s t][level]
          els.each do |el|
            w = el[field]
            next if w.zero?

            if w > 0xFFFF
              lead = 0xE000 + ((w - 0x10000) >> 8)
              key << [lead].pack("n") << [0xFF].pack("n") << [(w & 0xFF) + 1].pack("n")
            elsif w > 0xFF
              key << [(w >> 8) + 1].pack("C") << [w & 0xFF].pack("C")
            else
              key << [1].pack("C") << [w].pack("C")
            end
          end
          key << [1].pack("C")
        end
        key << [els.sum { |el| el["v"] }].pack("C")
        key
      end

      # the UCA comparison runs on the ELEMENT STREAMS, level by level
      # (the byte encoding cannot represent DUCET primaries >= 0xFF00)
      def compare(a, b)
        return compare_tailored(a, b) if @seven

        ea = elements_cps(a)
        eb = elements_cps(b)
        [0, 1, 2].each do |level|
          field = %w[p s t][level]
          wa = ea.filter_map { |el| el[field] }.reject(&:zero?)
          wb = eb.filter_map { |el| el[field] }.reject(&:zero?)
          return wa <=> wb unless wa == wb
        end
        ea.sum { |el| el["v"] } <=> eb.sum { |el| el["v"] }
      end

      # Sorts strings under this comparator's collation (stable; ties
      # fall back to code-point order so the result is total).
      def sort(strings)
        strings.sort_by { |s| [sort_key(s), s] }
      end

      def sort_key(cps)
        sort_key_cps(cps)
      end

      # ----------------------------------------------------------------
      # tailored mode (rhoella#38): 7-field elements [p, ps, s, ss, t,
      # ts, v]; each level is a stream of (base, sub) pairs
      # ----------------------------------------------------------------

      # The sort key for a tailored comparator: fixed-width 8-byte
      # weights (base u32 BE, sub u32 BE) per element per level, levels
      # separated by a 4-byte 0x00000000 (every emitted element has a
      # nonzero base, so the separator is unambiguous and sorts first),
      # the variable tiebreak last. The legacy variable-length encoding
      # cannot carry (base, sub) pairs without inversions.
      def sort_key_tailored(cps)
        els = elements_cps(cps)
        key = +""
        [0, 2, 4].each do |level|
          pair_stream(els, level).each do |base, sub|
            key << [base, sub].pack("NN")
          end
          key << [0].pack("N")
        end
        key << [els.sum { |el| el[6] }].pack("C")
        key
      end

      # The (base, sub) stream for one level: primaries reordered by
      # the script map, secondaries reversed under [backwards 2],
      # tertiaries case-swapped under caseFirst=upper; zero pairs are
      # ignorable at that level and emit nothing.
      def pair_stream(els, level)
        pairs = els.filter_map do |el|
          base = el[level]
          sub = el[level + 1]
          next if base.zero? && sub.zero?
          next if level < 4 && @alternate_shifted && el[6] == 1

          if level.zero? && !@reorder_map.empty?
            base = reorder_primary(base)
          elsif level == 4 && @case_first == "upper"
            base = (case_rank(base) << 16) | base
          end
          [base, sub]
        end
        pairs.reverse! if level == 2 && @backwards_secondary
        pairs
      end

      # [reorder ...]: the script permutation as [lo, hi, delta] ranges
      # over the primary space — a primary inside a range shifts by its
      # delta (constant per block, so each script's internal order is
      # preserved).
      def reorder_primary(p)
        @reorder_map.each do |lo, hi, delta|
          return p + delta if p >= lo && p <= hi
        end
        p
      end

      # caseFirst=upper ranks every element's tertiary by its DUCET case
      # band: uppercase (8..13) first, then the caseless/other bands,
      # then lowercase (2..7, and 25 — the final-sigma variant); the
      # weight itself orders within a band. Titlecase digraphs carry an
      # upper band on their first element and a lower band on the next,
      # so they land between the two — ICU's order.
      def case_rank(t)
        if t.between?(8, 13)
          0
        elsif t.between?(2, 7) || t == 25
          2
        else
          1
        end
      end

      # The tailored comparison: level by level over the (base, sub)
      # streams (an array of pairs compares lexicographically), the
      # variable tiebreak last.
      def compare_tailored(a, b)
        compare_elements(elements_cps(a), elements_cps(b))
      end

      # The comparison over precomputed element streams (the gate's
      # building block — one element build per string, many compares).
      def compare_elements(ea, eb)
        return compare_streams(ea, eb) if @seven

        [0, 1, 2].each do |level|
          field = %w[p s t][level]
          wa = ea.filter_map { |el| el[field] }.reject(&:zero?)
          wb = eb.filter_map { |el| el[field] }.reject(&:zero?)
          return wa <=> wb unless wa == wb
        end
        ea.sum { |el| el["v"] } <=> eb.sum { |el| el["v"] }
      end

      def compare_streams(ea, eb)
        [0, 2, 4].each do |level|
          wa = pair_stream(ea, level)
          wb = pair_stream(eb, level)
          return wa <=> wb unless wa == wb
        end
        ea.sum { |el| el[6] } <=> eb.sum { |el| el[6] }
      end

      # --- runtime options (rhoella/rhoella#270) -------------------------
      #
      # The optioned pipeline runs on the 7-field view of the element
      # stream (the legacy 4-field hashes widen to [p, 0, s, 0, t, 0, v])
      # — one code path for root and tailored comparators.
      #
      # Levels compared in order: primary, secondary, [case level],
      # tertiary, variable (the v sum), [code points for :identical];
      # `strength` truncates after the named level. The variable level
      # is the tiebreak the default tertiary already carries, so
      # :quaternary == :tertiary in this engine.
      #
      # numeric: a run of ASCII digits becomes one numeric token in the
      # primary stream — [digit-0 primary, count weight, significant
      # digit primaries] — and contributes nothing to the other levels
      # (so "2" == "02" at every strength, as ICU's numeric collation).
      # ignore_punctuation: the variable (v = 1) elements are dropped.
      # case_level: the case bit (upper = 2, other = 1) is compared
      # after primary/secondary (ICU's caseLevel; ignored at tertiary).
      # case_first: "upper"/"lower" overrides the tailoring's caseFirst.

      NUMERIC_COUNT_BASE = 0x10000

      def seven_view(els)
        return els if @seven

        els.map { |el| [el["p"], 0, el["s"], 0, el["t"], 0, el["v"]] }
      end

      def level_pairs(els, level, opts)
        case_first = opts[:case_first] || @case_first
        pairs = []
        els.each do |el|
          base = el[level]
          sub = el[level + 1]
          next if base.zero? && sub.zero?
          next if level < 4 && @alternate_shifted && el[6] == 1

          if level.zero? && !@reorder_map.empty?
            base = reorder_primary(base)
          elsif level == 4 && case_first == "upper"
            base = (case_rank(base) << 16) | base
          end
          pairs << [base, sub]
        end
        pairs.reverse! if level == 2 && @backwards_secondary
        pairs
      end

      def case_stream(els, opts)
        case_first = opts[:case_first] || @case_first
        upper_first = case_first == "upper"
        els.filter_map do |el|
          # a combining mark (primary 0) carries no case
          next if el[0].zero?

          bit = case_rank(el[4]).zero? ? 2 : 1
          bit = 3 - bit if upper_first
          [bit, 0]
        end
      end

      def numeric_token(digits)
        sig = digits.drop_while { |cp| cp == 0x30 }
        sig = [0x30] if sig.empty?
        token = [[@digit_primaries[0], 0], [NUMERIC_COUNT_BASE + sig.length, 0]]
        sig.each { |cp| token << [@digit_primaries[cp - 0x30], 0] }
        token
      end

      def digit_run_segments(cps)
        segs = []
        i = 0
        while i < cps.length
          if cps[i].between?(0x30, 0x39)
            j = i
            j += 1 while j < cps.length && cps[j].between?(0x30, 0x39)
            segs << [:digits, cps[i...j]]
          else
            j = i
            j += 1 while j < cps.length && !cps[j].between?(0x30, 0x39)
            segs << [:text, cps[i...j]]
          end
          i = j
        end
        segs
      end

      def option_levels(cps, opts)
        strength = opts[:strength]
        ignore_punctuation = opts[:ignore_punctuation]
        els = []
        primary = []
        if opts[:numeric]
          digit_run_segments(cps).each do |kind, data|
            if kind == :digits
              primary.concat(numeric_token(data))
            else
              seg_els = seven_view(elements_cps(data))
              seg_els = seg_els.reject { |el| el[6] != 0 } if ignore_punctuation
              els.concat(seg_els)
              primary.concat(level_pairs(seg_els, 0, opts))
            end
          end
        else
          els = seven_view(elements_cps(cps))
          els = els.reject { |el| el[6] != 0 } if ignore_punctuation
          primary = level_pairs(els, 0, opts)
        end

        levels = [primary]
        levels << level_pairs(els, 2, opts) unless strength == :primary
        if opts[:case_level] && %i[primary secondary].include?(strength)
          levels << case_stream(els, opts)
        end
        if %i[tertiary quaternary identical].include?(strength)
          levels << level_pairs(els, 4, opts)
          levels << [[els.sum { |el| el[6] } + 1, 0]]
        end
        levels << cps.map { |cp| [cp + 1, 0] } if strength == :identical
        levels
      end

      def compare_options(a, b, opts)
        la = option_levels(a, opts)
        lb = option_levels(b, opts)
        la.each_with_index do |va, i|
          c = va <=> lb[i]
          return c unless c.zero?
        end
        0
      end

      def sort_key_options(cps, opts)
        key = +""
        option_levels(cps, opts).each do |level|
          level.each { |base, sub| key << [(base << 32) | sub].pack("Q>") }
          key << [0].pack("Q>")
        end
        key
      end

      def search(haystack, needle, opts)
        return nil if needle.empty?

        target = option_levels(needle, opts)
        (0...haystack.length).each do |start|
          (start + 1..haystack.length).each do |stop|
            return [start, stop] if option_levels(haystack[start...stop], opts) == target
          end
        end
        nil
      end
    end
  end
end
