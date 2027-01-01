# frozen_string_literal: true

module Rhoella
  # The localization workflow toolkit (rhoella/rhoella#495, #497):
  # catalog QA (comparing a translation catalog with its source), catalog
  # diffing (between two versions) and pseudo-localization. The analysis
  # runs over the engine's own Fluent parser — parse, structural
  # comparison, and the plural rules of the target locale for the
  # plural-arm check.
  #
  # Public surfaces (rhoella.rb):
  #   Rhoella.qa_catalog(source_text, target_text, source_locale:, target_locale:)
  #   Rhoella.diff_catalog(old_text, new_text)
  #   Rhoella.pseudo_localize(text)
  #
  # Finding and change records are plain hashes (wrapped as
  # Rhoella::Record by RecordReturns) with the keys "code", "entry",
  # "attribute", "detail" (plus "side" on parse-error findings, "source"
  # or "target"), in a deterministic order — documented in
  # docs/catalog-qa.md and pinned by tools/workflow_oracle.rb.
  module Catalog
    # The pseudo-localization accent map (rhoella/rhoella#497): ASCII
    # letters → their accented Latin counterpart, one code point for one;
    # every other code point is left unchanged.
    PSEUDO_MAP = {
      0x61 => 0x00E1, 0x62 => 0x0180, 0x63 => 0x00E7, 0x64 => 0x010F,
      0x65 => 0x00E9, 0x66 => 0x0192, 0x67 => 0x011D, 0x68 => 0x0125,
      0x69 => 0x00ED, 0x6A => 0x0135, 0x6B => 0x0137, 0x6C => 0x013C,
      0x6D => 0x1E3F, 0x6E => 0x00F1, 0x6F => 0x00F3, 0x70 => 0x1E55,
      0x71 => 0x024B, 0x72 => 0x0155, 0x73 => 0x015B, 0x74 => 0x0165,
      0x75 => 0x00FA, 0x76 => 0x1E7D, 0x77 => 0x0175, 0x78 => 0x1E8B,
      0x79 => 0x00FD, 0x7A => 0x017A,
      0x41 => 0x00C1, 0x42 => 0x0243, 0x43 => 0x00C7, 0x44 => 0x010E,
      0x45 => 0x00C9, 0x46 => 0x0191, 0x47 => 0x011C, 0x48 => 0x0124,
      0x49 => 0x00CD, 0x4A => 0x0134, 0x4B => 0x0136, 0x4C => 0x013B,
      0x4D => 0x1E3E, 0x4E => 0x00D1, 0x4F => 0x00D3, 0x50 => 0x1E54,
      0x51 => 0x024A, 0x52 => 0x0154, 0x53 => 0x015A, 0x54 => 0x0164,
      0x55 => 0x00DA, 0x56 => 0x1E7C, 0x57 => 0x0174, 0x58 => 0x1E8A,
      0x59 => 0x00DD, 0x5A => 0x0179
    }.freeze

    module_function

    # Rhoella.pseudo_localize(text) — map the ASCII letters of text to
    # their accented pseudo-localization counterparts; everything else
    # (digits, punctuation, placeables, non-ASCII text) is unchanged.
    def pseudo_localize(text)
      out = text.to_s.codepoints.map { |cp| PSEUDO_MAP[cp] || cp }
      out.pack("U*")
    end

    # Rhoella.qa_catalog(source_text, target_text, source_locale:,
    # target_locale:) — compare an FTL translation catalog with its
    # source. Returns the deterministic finding list (see
    # docs/catalog-qa.md for the codes and the order).
    def qa_catalog(source_text, target_text, source_locale: nil, target_locale: nil)
      source = parse_catalog(source_text)
      target = parse_catalog(target_text)
      required = required_plural_categories(target_locale)
      findings = []

      add = lambda do |code, entry = nil, attribute = nil, detail = "", side = nil|
        findings << {
          "code" => code, "entry" => entry, "attribute" => attribute,
          "detail" => detail.to_s, "side" => side
        }
      end

      # Phase 1 — the parser diagnostics of both sides, source then target.
      [["source", source], ["target", target]].each do |side, catalog|
        catalog[:diagnostics].each do |diagnostic|
          add.call("parse-error", nil, nil, diagnostic.message, side)
        end
      end

      # Phase 2 — every source entry, in source order.
      source[:order].each do |id|
        src = source[:by_id][id]
        tgt = target[:by_id][id]
        if tgt.nil?
          add.call("missing-message", id)
          next
        end
        src_attrs = src.attributes.keys
        tgt_attrs = tgt.attributes.keys
        src_attrs.each do |name|
          add.call("missing-attribute", id, name) unless tgt_attrs.include?(name)
        end
        tgt_attrs.each do |name|
          add.call("extra-attribute", id, name) unless src_attrs.include?(name)
        end
        if src.pattern && tgt.pattern
          qa_part(add, id, nil, src.pattern, tgt.pattern, term: id.start_with?("-"))
        end
        src_attrs.each do |name|
          next unless tgt_attrs.include?(name)

          qa_part(add, id, name, src.attributes[name], tgt.attributes[name], term: id.start_with?("-"))
        end
      end

      # Phase 3 — every target entry, in target order: entries the source
      # lacks, then the plural-arm coverage of its NUMBER selects.
      target[:order].each do |id|
        tgt = target[:by_id][id]
        add.call("extra-message", id) unless source[:by_id].key?(id)
        next unless required

        target_parts(tgt).each do |attribute, elements|
          plural_selects(elements).each do |arms|
            (required - arms).sort.each do |category|
              add.call("missing-plural-arm", id, attribute, category)
            end
          end
        end
      end

      findings
    end

    # Rhoella.diff_catalog(old_text, new_text) — the deterministic change
    # list between two FTL catalog versions (see docs/catalog-qa.md).
    def diff_catalog(old_text, new_text)
      old = parse_catalog(old_text)
      new_cat = parse_catalog(new_text)
      changes = []

      add = lambda do |code, entry, attribute = nil, detail = ""|
        changes << { "code" => code, "entry" => entry, "attribute" => attribute, "detail" => detail.to_s }
      end

      old[:order].each do |id|
        o = old[:by_id][id]
        n = new_cat[:by_id][id]
        if n.nil?
          add.call("removed", id)
        else
          diff_entry(add, o, n, id)
        end
      end
      new_cat[:order].each do |id|
        add.call("added", id) unless old[:by_id].key?(id)
      end
      changes
    end

    # --- parsing helpers ---------------------------------------------------

    # Parse one FTL catalog: the entries in source order (first
    # definition of an id wins), and the parser diagnostics.
    def parse_catalog(text)
      source = text.to_s
      messages = Parser.parse(source)
      by_id = {}
      order = []
      messages.each do |message|
        next if by_id.key?(message.id)

        by_id[message.id] = message
        order << message.id
      end
      diagnostics = CST.diagnostics(source)
      { by_id: by_id, order: order, diagnostics: diagnostics }
    end

    # The required plural categories of a locale: the CLDR cardinal
    # categories of the sealed plural rules plus "other"; nil when the
    # package carries no rules for the locale (the check is skipped).
    def required_plural_categories(locale)
      return nil if locale.nil?

      rules = Cldr.plural_rules(locale)
      return nil unless rules

      (rules.keys + ["other"]).uniq
    end

    # The (attribute, elements) parts of a message: the value (nil
    # attribute) when present, then each attribute.
    def target_parts(message)
      parts = []
      parts << [nil, message.pattern] if message.pattern
      message.attributes.each { |name, elements| parts << [name, elements] }
      parts
    end

    # The arm-key lists of the NUMBER selects inside elements, in
    # element-walk order.
    def plural_selects(elements)
      out = []
      each_element(elements) do |element|
        next unless element[0] == :select && number_selector?(element[1])

        out << element[2].map(&:first)
      end
      out
    end

    def number_selector?(selector)
      selector.is_a?(Array) && selector[0] == :func_ref && selector[1] == "NUMBER"
    end

    # Yields every element of the tree (selectors, arms, call arguments)
    # in depth-first order.
    def each_element(elements, &block)
      return unless elements.is_a?(Array)

      elements.each do |element|
        next unless element.is_a?(Array)

        block.call(element)
        case element[0]
        when :select
          each_element([element[1]], &block)
          element[2].each { |(_key, arm)| each_element(arm, &block) }
          each_element(element[3], &block)
        when :term_ref
          each_element_from_args(element[2], &block)
        when :term_attr
          each_element_from_args(element[3], &block)
        when :func_ref
          each_element_from_args(element[2], &block)
        end
      end
    end

    def each_element_from_args(args, &block)
      return unless args.is_a?(Hash)

      (args[:positional] || []).each { |value| each_element([value], &block) }
      (args[:named] || {}).each_value { |value| each_element([value], &block) }
    end

    # The normalized structural form of an element list — adjacency and
    # literal spans folded away — for equality comparisons. Handles the
    # decoder's merged text and the raw argument value shapes.
    def normalized(elements)
      out = []
      elements.each do |element|
        next unless element.is_a?(Array)

        out << normalize_element(element)
      end
      out
    end

    def normalize_element(element)
      case element[0]
      when :text then ["text", element[1]]
      when :units then ["units", element[1]]
      when :var then ["var", element[1]]
      when :message_ref then ["message_ref", element[1]]
      when :message_attr then ["message_attr", element[1], element[2]]
      when :term_ref then ["term_ref", element[1], normalize_args(element[2])]
      when :term_attr then ["term_attr", element[1], element[2], normalize_args(element[3])]
      when :func_ref then ["func_ref", element[1], normalize_args(element[2])]
      when :select
        ["select", normalize_element(element[1]),
         element[2].map { |(key, arm)| [key, normalized(arm)] },
         normalized(element[3])]
      else [element[0].to_s, element[1].to_s]
      end
    end

    def normalize_args(args)
      return nil unless args.is_a?(Hash)

      [normalized(args[:positional] || []),
       (args[:named] || {}).keys.sort.map { |name| [name, normalized([args[:named][name]])] }]
    end

    # The sorted distinct variable names in elements.
    def variables(elements)
      out = []
      each_element(elements) { |element| out << element[1] if element[0] == :var }
      out.uniq.sort
    end

    # The sorted distinct term references in elements.
    def terms(elements)
      out = []
      each_element(elements) do |element|
        out << element[1] if element[0] == :term_ref || element[0] == :term_attr
      end
      out.uniq.sort
    end

    # The sorted distinct arm keys of the NUMBER selects in elements.
    def plural_arm_keys(elements)
      plural_selects(elements).flatten.uniq.sort
    end

    # --- qa part comparison -------------------------------------------------

    def qa_part(add, entry, attribute, source_elements, target_elements, term:)
      unless term
        add.call("identical-to-source", entry, attribute) if normalized(source_elements) == normalized(target_elements)
      end
      source_vars = variables(source_elements)
      target_vars = variables(target_elements)
      (source_vars - target_vars).each { |name| add.call("missing-variable", entry, attribute, name) }
      (target_vars - source_vars).each { |name| add.call("extra-variable", entry, attribute, name) }
      source_terms = terms(source_elements)
      target_terms = terms(target_elements)
      (source_terms - target_terms).each { |name| add.call("missing-term", entry, attribute, name) }
      (target_terms - source_terms).each { |name| add.call("extra-term", entry, attribute, name) }
    end

    # --- diff part comparison ----------------------------------------------

    def diff_entry(add, old, new_cat, id)
      # The value part (attribute nil): present↔absent or content differs.
      old_value = old.pattern
      new_value = new_cat.pattern
      if old_value || new_value
        changed = old_value.nil? || new_value.nil? ||
                  normalized(old_value) != normalized(new_value)
        add.call("changed-value", id) if changed
        diff_part(add, id, nil, old_value, new_value) if old_value && new_value
      end
      old_attrs = old.attributes
      new_attrs = new_cat.attributes
      (old_attrs.keys | new_attrs.keys).sort.each do |name|
        if !new_attrs.key?(name)
          add.call("removed-attribute", id, name)
        elsif !old_attrs.key?(name)
          add.call("added-attribute", id, name)
        else
          add.call("changed-attribute", id, name) if normalized(old_attrs[name]) != normalized(new_attrs[name])
          diff_part(add, id, name, old_attrs[name], new_attrs[name])
        end
      end
    end

    def diff_part(add, entry, attribute, old_elements, new_elements)
      old_vars = variables(old_elements)
      new_vars = variables(new_elements)
      (old_vars - new_vars).each { |name| add.call("variable-removed", entry, attribute, name) }
      (new_vars - old_vars).each { |name| add.call("variable-added", entry, attribute, name) }
      old_terms = terms(old_elements)
      new_terms = terms(new_elements)
      (old_terms - new_terms).each { |name| add.call("term-removed", entry, attribute, name) }
      (new_terms - old_terms).each { |name| add.call("term-added", entry, attribute, name) }
      old_arms = plural_arm_keys(old_elements)
      new_arms = plural_arm_keys(new_elements)
      (old_arms - new_arms).each { |key| add.call("arm-removed", entry, attribute, key) }
      (new_arms - old_arms).each { |key| add.call("arm-added", entry, attribute, key) }
    end
  end
end
