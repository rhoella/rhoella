# frozen_string_literal: true

module Rhoella
  # rhoella/rhoella#464 — XLIFF 2.2 round-trip (OASIS XLIFF Core CS01,
  # 2025-03-13, and the Plural, Gender, and Select module `pgs:1.0`).
  #
  # `Rhoella::Xliff.export(source, format: :ftl | :mf2, ...)` writes an
  # XLIFF 2.2 document — namespace `urn:oasis:names:tc:xliff:document:2.2`
  # (`<xliff version="2.2" srcLang=... >`, `<file id=...>`, one `<unit>`
  # per message value, per message attribute (`id="msg.attr"`) and per
  # term; `<segment><source>` carries the message text). The message's
  # doc comments (`#` lines above the entry) become
  # `<notes><note appliesTo="source">`. Placeables / MessageFormat 2
  # placeholders and markup are inline codes `<ph id="N" disp="..."/>`
  # carrying the expression source in `disp`.
  #
  # A select expression whose selector is a plain variable
  # (`{ $count -> ... }` in Fluent, `.match $n` in MessageFormat 2) is
  # mapped to the Plural, Gender, and Select module (namespace
  # `urn:oasis:names:tc:xliff:pgs:1.0`): the unit carries
  # `pgs:switch="<kind>:<var>"` (kind: plural, ordinal, gender or
  # select) and each arm is a `<segment pgs:case="<key>">`. Nested
  # selects and multi-selector `.match $a $b` messages expand to the
  # module's multi-selector tuple form (`pgs:switch="plural:a
  # select:b"` / `pgs:case="one feminine"`). Anything the module cannot
  # express exactly — a selector that is not a plain variable, keys
  # with characters outside `[A-Za-z0-9_.-]`, a default arm colliding
  # with an explicit `other` arm, a repeated selector variable, or an
  # expansion beyond the segment cap — is kept as an opaque `<ph>`
  # inline code whose `disp` is the expression source verbatim, and
  # recorded as a `:note` loss (`select-not-pgs` / `pgs-expansion-cap`
  # / `select-tuple-mismatch`). Never silently dropped.
  #
  # `Rhoella::Xliff.import(xliff, format: :ftl | :mf2)` reads the
  # document back into message source: `pgs:switch` / `pgs:case`
  # rebuild the select expression (Fluent `{ $var -> [key] ... }`,
  # MessageFormat 2 `.input {$var :number}` + `.match $var`), `<ph
  # disp>` rebuilds the placeable, `<notes>` become `#` doc comments.
  # With `translation: :target` (the default) a `<target>` child is
  # used when a segment carries one (a returned translation), else the
  # source; `translation: :source` always reads `<source>`. The
  # imported source formats identically to the exported one.
  #
  # The exporter records the expression syntax in the extension
  # attribute `rh:format="ftl|mf2"` (namespace `urn:rhoella:xliff:1.0`)
  # on each `<unit>`; importing a document as the other format is
  # refused (`UnsupportedError`). Unknown or unsupported XLIFF
  # constructs (inline `<pc>` / `<mrk>` / `<cp>` codes, `<ignorable>`,
  # DTDs, non-XLIFF-2.x roots) are refused loudly. docs/xliff.md is the
  # contract (the mapping tables, the supported subset and its limits,
  # the CLI) and testsuite/fuzz/xliff-corpus.json is the pinned corpus.
  module Xliff
    class Error < Rhoella::Error; end
    # Malformed XML or XLIFF structure.
    class ParseError < Error; end
    # The FTL / MF2 source could not be parsed for export.
    class SyntaxError < Error; end
    # A well-formed construct outside the supported subset.
    class UnsupportedError < Error; end

    CORE_NS = "urn:oasis:names:tc:xliff:document:2.2"
    PGS_NS = "urn:oasis:names:tc:xliff:pgs:1.0"
    RHOELLA_NS = "urn:rhoella:xliff:1.0"
    XLIFF_VERSION = "2.2"
    SUPPORTED_VERSIONS = %w[2.0 2.1 2.2].freeze
    PLURAL_KEYWORDS = %w[zero one two few many other].freeze
    GENDER_KEYWORDS = %w[feminine masculine neuter other].freeze
    PGS_KINDS = %w[plural ordinal gender select].freeze
    # Cap on the segments one unit may expand to (the pgs tuple form is
    # a cartesian product of the arms; beyond the cap the select stays
    # an opaque inline code).
    MAX_SEGMENTS = 64
    # Internal signal: one select's expansion exceeds MAX_SEGMENTS.
    class ExpansionCap < StandardError; end
    UNIT_ID = /\A-?[A-Za-z][A-Za-z0-9_-]*(?:\.[A-Za-z][A-Za-z0-9_-]*)?\z/.freeze
    PGS_VALUE = /\A[A-Za-z0-9][A-Za-z0-9_.-]*\z/.freeze
    FTL_VAR = /\A[A-Za-z][A-Za-z0-9_-]*\z/.freeze
    FTL_VARIANT_KEY = /\A(?:-?[0-9]+(?:\.[0-9]+)?|[A-Za-z][A-Za-z0-9_-]*)\z/.freeze
    MF2_KEY = /\A(?:-?[0-9]+(?:\.[0-9]+)?|[A-Za-z_][A-Za-z0-9_-]*)\z/.freeze
    MF2_VAR = /\A[A-Za-z_][A-Za-z0-9_]*\z/.freeze
    NUMBER_KEY = /\A-?[0-9]+(?:\.[0-9]+)?\z/.freeze

    # One conversion note. severity: :loss (a semantic difference),
    # :fuzzy (an approximation), :note (informational).
    Loss = Struct.new(:severity, :category, :message, keyword_init: true)

    # The conversion result — the same shape as Rhoella::Migrate::Result:
    # `text` (the XLIFF XML for export, the message source for import),
    # `format` (:xliff for export, :ftl / :mf2 for import), `id` (the
    # file id for export) and the loss records.
    class Result
      attr_reader :text, :format, :id, :arguments, :losses

      def initialize(text:, format:, id: nil, arguments: {}, losses: [])
        @text = text
        @format = format
        @id = id
        @arguments = arguments
        @losses = losses
      end

      def losses?
        !@losses.empty?
      end

      def to_h
        {
          "format" => @format.to_s,
          "id" => @id,
          "text" => @text,
          "arguments" => @arguments,
          "losses" => @losses.map do |loss|
            { "severity" => loss.severity.to_s, "category" => loss.category, "message" => loss.message }
          end
        }
      end
    end

    # An export unit before serialization: id, the doc comment note,
    # switch (nil or [[kind, var], ...]), segments ([[case_values or
    # nil, parts], ...]); parts: String text or [:ph, disp].
    ExportUnit = Struct.new(:id, :note, :switch, :segments, keyword_init: true)

    module_function

    # Write an XLIFF 2.2 document from message source.
    #
    # format: :ftl (the default) or :mf2 — the source syntax; for FTL
    # the source may hold any number of messages (units by message id,
    # `msg.attr` for attributes, `-term` for terms); for MF2 the source
    # is one message (unit id = id || "m").
    # id: the `<file id>` for FTL (default "f1"); the unit id for MF2
    # (default "m"). source_language: `srcLang` (default "en");
    # target_language: `trgLang` when given; original: the optional
    # `<file original>`; kinds: an optional { variable => :plural |
    # :ordinal | :gender | :select } hint overriding the pgs selector
    # kind classification.
    def export(source, format: :ftl, id: nil, source_language: "en", target_language: nil,
               original: nil, kinds: nil)
      fmt = normalize_format(format)
      kind_map = normalize_kinds(kinds)
      losses = []
      if fmt == :ftl
        file_id = id || "f1"
        units = Ftl.export_units(source.to_s, kinds: kind_map, losses: losses)
        source_format = "ftl"
      else
        file_id = "f1"
        units = Mf2.export_units(source.to_s, kinds: kind_map, id: id || "m", losses: losses)
        source_format = "mf2"
      end
      xml = Writer.document(units, file_id: file_id, source_language: source_language,
                                   target_language: target_language, original: original,
                                   source_format: source_format)
      Result.new(text: xml, format: :xliff, id: file_id, arguments: {}, losses: losses)
    end

    # Read an XLIFF 2.2 document back into message source.
    #
    # format: :ftl (default) or :mf2 — the source syntax to emit (must
    # match the `rh:format` the exporter recorded). translation:
    # :target (default — use a segment's `<target>` when present, else
    # its `<source>`) or :source (always `<source>`).
    def import(xliff, format: :ftl, translation: :target)
      fmt = normalize_format(format)
      mode = normalize_translation(translation)
      doc = Interp.document(xliff.to_s)
      losses = []
      formats = doc[:units].map(&:format).compact.uniq
      if formats.any? && !formats.include?(fmt.to_s)
        raise UnsupportedError,
              "the XLIFF document was exported from #{formats.join('/')} source; " \
              "import with format: :#{formats.first} (cross-format import is not supported)"
      end
      units = doc[:units].map do |u|
        segments = u.segments.map do |seg|
          parts = mode == :source ? seg.source_parts : (seg.target_parts || seg.source_parts)
          Interp::ReadSegment.new(id: seg.id, case_values: seg.case_values,
                                  source_parts: parts, target_parts: nil)
        end
        Interp::ReadUnit.new(id: u.id, notes: u.notes, switch: u.switch, format: u.format, segments: segments)
      end
      text = fmt == :ftl ? Ftl.import_units(units, losses: losses) : Mf2.import_units(units, losses: losses)
      Result.new(text: text, format: fmt, id: nil, arguments: {}, losses: losses)
    end

    def normalize_format(format)
      f = format.to_s.downcase
      return :ftl if f == "ftl"
      return :mf2 if f == "mf2"

      raise ArgumentError, "format must be ftl or mf2 (got #{format.inspect})"
    end

    def normalize_translation(translation)
      t = translation.to_s
      return :target if t == "target"
      return :source if t == "source"

      raise ArgumentError, "translation must be target or source (got #{translation.inspect})"
    end

    def normalize_kinds(kinds)
      return {} if kinds.nil?
      raise ArgumentError, "kinds must be a Hash of variable name => kind" unless kinds.is_a?(Hash)

      kinds.each_with_object({}) do |(k, v), out|
        vs = v.to_s
        unless PGS_KINDS.include?(vs)
          raise ArgumentError, "kind for #{k.inspect} must be one of #{PGS_KINDS.join(', ')} (got #{v.inspect})"
        end
        out[k.to_s] = vs
      end
    end

    # Append a text or [:ph, disp] part, merging adjacent text runs.
    def append_streak(parts, part)
      if part.is_a?(Array)
        parts << part
      else
        return if part.empty?

        if parts.last.is_a?(String)
          parts[-1] = parts.last + part
        else
          parts << part.dup
        end
      end
    end

    # The pgs selector-kind classification: a hint wins; otherwise the
    # keys decide — all keys in the CLDR plural keyword set (plus
    # numeric keys) → plural; all keys in the pgs gender keyword set →
    # gender; anything else (or numeric keys alone) → select.
    def classify_kind(keys, hint)
      return hint if hint

      non_numeric = keys.reject { |k| NUMBER_KEY.match?(k) }
      if non_numeric.any? && non_numeric.all? { |k| PLURAL_KEYWORDS.include?(k) }
        "plural"
      elsif non_numeric.any? && non_numeric.all? { |k| GENDER_KEYWORDS.include?(k) }
        "gender"
      else
        "select"
      end
    end

    def pgs_value?(value)
      value.is_a?(String) && PGS_VALUE.match?(value)
    end

    # -----------------------------------------------------------------------
    # The XLIFF 2.2 writer.
    # -----------------------------------------------------------------------
    module Writer
      module_function

      def document(units, file_id:, source_language:, target_language:, original:, source_format:)
        out = +%(<?xml version="1.0" encoding="UTF-8"?>\n)
        out << %(<xliff xmlns="#{CORE_NS}" xmlns:pgs="#{PGS_NS}" xmlns:rh="#{RHOELLA_NS}" version="#{XLIFF_VERSION}" srcLang="#{attr_escape(source_language)}")
        out << %( trgLang="#{attr_escape(target_language)}") if target_language
        out << ">\n"
        out << %(  <file id="#{attr_escape(file_id)}")
        out << %( original="#{attr_escape(original)}") if original
        out << ">\n"
        units.each { |unit| out << unit_xml(unit, source_format) }
        out << "  </file>\n</xliff>\n"
        out
      end

      def unit_xml(unit, source_format)
        out = +%(    <unit id="#{attr_escape(unit.id)}" rh:format="#{source_format}")
        if unit.switch
          spec = unit.switch.map { |kind, var| "#{kind}:#{var}" }.join(" ")
          out << %( pgs:switch="#{attr_escape(spec)}")
        end
        out << ">\n"
        if unit.note
          out << "      <notes>\n"
          out << %(        <note appliesTo="source">#{text_escape(unit.note)}</note>\n)
          out << "      </notes>\n"
        end
        code = 0
        codes = {}
        unit.segments.each_with_index do |(case_values, parts), index|
          out << %(      <segment id="#{attr_escape("#{unit.id}-#{index + 1}")}")
          out << %( pgs:case="#{attr_escape(case_values.join(' '))}") if case_values
          out << ">\n        <source>"
          parts.each do |part|
            if part.is_a?(Array)
              disp = part[1]
              id = codes[disp]
              if id.nil?
                code += 1
                id = code
                codes[disp] = id
              end
              out << %(<ph id="#{id}" disp="#{attr_escape(disp)}"/>)
            else
              out << text_escape(part)
            end
          end
          out << "</source>\n      </segment>\n"
        end
        out << "    </unit>\n"
        out
      end

      # Characters XML 1.0 cannot carry at all (C0 controls other than
      # tab/LF/CR) are refused loudly rather than emitted corrupt.
      def check_chars(str)
        return str unless str.match?(/[\u0000-\u0008\u000B\u000C\u000E-\u001F]/)

        raise UnsupportedError, "text contains a control character XML 1.0 cannot represent: #{str.inspect}"
      end

      def text_escape(str)
        check_chars(str)
        str.gsub(/[&<>\r]/, "&" => "&amp;", "<" => "&lt;", ">" => "&gt;", "\r" => "&#13;")
      end

      # Attribute values: quote, markup, and encode whitespace as
      # character references so XML attribute-value normalization
      # cannot collapse it.
      def attr_escape(str)
        check_chars(str)
        str.gsub(/[&<>"\n\r\t]/, "&" => "&amp;", "<" => "&lt;", ">" => "&gt;", '"' => "&quot;",
                               "\n" => "&#10;", "\r" => "&#13;", "\t" => "&#9;")
      end
    end

    # -----------------------------------------------------------------------
    # A minimal strict XML reader: elements with namespace resolution,
    # attributes, text, CDATA, comments, PIs; entities and character
    # references; no DTDs.
    # -----------------------------------------------------------------------
    module Xml
      El = Struct.new(:ns, :name, :attrs, :children, keyword_init: true)

      NAMED_ENTITIES = { "amp" => "&", "lt" => "<", "gt" => ">", "quot" => '"', "apos" => "'" }.freeze
      NAME_RE = /\A[A-Za-z_:][A-Za-z0-9_:.-]*\z/.freeze

      module_function

      def parse(src)
        Parser.new(src).parse
      end

      def decode_entities(str)
        return str unless str.include?("&")

        str.gsub(/&(#[xX][0-9A-Fa-f]+|#[0-9]+|[A-Za-z][A-Za-z0-9]*);/) do |whole|
          ref = Regexp.last_match(1)
          if ref.start_with?("#x", "#X")
            cp = ref[2..].to_i(16)
            raise ParseError, "invalid character reference #{whole}" if cp.zero? || cp > 0x10FFFF

            [cp].pack("U")
          elsif ref.start_with?("#")
            cp = ref[1..].to_i
            raise ParseError, "invalid character reference #{whole}" if cp.zero? || cp > 0x10FFFF

            [cp].pack("U")
          else
            NAMED_ENTITIES[ref] || raise(ParseError, "unknown XML entity &#{ref};")
          end
        end
      end

      # Attribute-value normalization: literal whitespace becomes space,
      # then entities decode (character references survive as their
      # characters).
      def decode_attr(value)
        decode_entities(value.gsub(/\r\n|[\r\n\t]/, " "))
      end

      class Parser
        def initialize(src)
          @src = src.to_s
          @src = @src[1..] if @src.start_with?("\uFEFF")
          @len = @src.length
          @pos = 0
        end

        def parse
          skip_misc
          raise ParseError, "DOCTYPE declarations are not supported" if @src[@pos, 9] == "<!DOCTYPE"
          raise ParseError, "empty XML document" if eof?

          root = parse_element({})
          skip_misc
          raise ParseError, "trailing content after the root element" unless eof?

          root
        end

        private

        def eof?
          @pos >= @len
        end

        def start_with?(str)
          @src[@pos, str.length] == str
        end

        def skip_ws
          @pos += 1 while @pos < @len && @src[@pos] =~ /[ \t\r\n]/
        end

        def skip_misc
          loop do
            skip_ws
            if start_with?("<!--")
              close = @src.index("-->", @pos + 4) || raise(ParseError, "unterminated comment")
              @pos = close + 3
            elsif start_with?("<?")
              close = @src.index("?>", @pos + 2) || raise(ParseError, "unterminated processing instruction")
              @pos = close + 2
            else
              break
            end
          end
        end

        def parse_element(nsmap)
          expect("<")
          raw_name = read_name
          raw_attrs = []
          self_close = false
          loop do
            skip_ws
            raise ParseError, "unterminated start tag <#{raw_name}>" if eof?

            if start_with?("/>")
              @pos += 2
              self_close = true
              break
            elsif start_with?(">")
              @pos += 1
              break
            end
            aname = read_name
            skip_ws
            expect("=")
            skip_ws
            quote = @src[@pos]
            raise ParseError, "attribute #{aname} value must be quoted" unless quote == '"' || quote == "'"

            @pos += 1
            close = @src.index(quote, @pos) || raise(ParseError, "unterminated attribute value")
            raw = @src[@pos...close]
            raise ParseError, "unescaped '<' in attribute value" if raw.include?("<")

            @pos = close + 1
            raw_attrs << [aname, Xml.decode_attr(raw)]
          end

          map = nsmap.dup
          raw_attrs.each do |aname, value|
            if aname == "xmlns"
              map[""] = value
            elsif aname.start_with?("xmlns:")
              map[aname[6..]] = value
            end
          end

          ns, name = resolve(raw_name, map)
          attrs = []
          raw_attrs.each do |aname, value|
            next if aname == "xmlns" || aname.start_with?("xmlns:")

            ans, an = resolve(aname, map, attribute: true)
            attrs << [ans, an, value]
          end

          children = []
          unless self_close
            loop do
              raise ParseError, "unterminated element <#{raw_name}>" if eof?

              if start_with?("</")
                @pos += 2
                closing = read_name
                skip_ws
                expect(">")
                raise ParseError, "mismatched closing tag </#{closing}> for <#{raw_name}>" unless closing == raw_name

                break
              elsif start_with?("<!--")
                close = @src.index("-->", @pos + 4) || raise(ParseError, "unterminated comment")
                @pos = close + 3
              elsif start_with?("<![CDATA[")
                close = @src.index("]]>", @pos + 9) || raise(ParseError, "unterminated CDATA section")
                text = @src[(@pos + 9)...close].gsub(/\r\n?/, "\n")
                children << text unless text.empty?
                @pos = close + 3
              elsif start_with?("<?")
                close = @src.index("?>", @pos + 2) || raise(ParseError, "unterminated processing instruction")
                @pos = close + 2
              elsif start_with?("<")
                children << parse_element(map)
              else
                next_lt = @src.index("<", @pos)
                raise ParseError, "unterminated element <#{raw_name}>" if next_lt.nil?

                raw = @src[@pos...next_lt]
                @pos = next_lt
                text = Xml.decode_entities(raw.gsub(/\r\n?/, "\n"))
                children << text unless text.empty?
              end
            end
          end

          El.new(ns: ns, name: name, attrs: attrs, children: children)
        end

        def read_name
          start = @pos
          @pos += 1 while @pos < @len && @src[@pos] =~ /[A-Za-z0-9_:.-]/
          name = @src[start...@pos]
          raise ParseError, "expected an XML name at #{start}" unless NAME_RE.match?(name)

          name
        end

        # Returns [namespace_uri or nil, local_name].
        def resolve(qname, map, attribute: false)
          if qname.include?(":")
            prefix, local = qname.split(":", 2)
            uri = map[prefix]
            raise ParseError, "unbound XML namespace prefix #{prefix.inspect}" if uri.nil?

            [uri, local]
          elsif attribute
            [nil, qname]
          else
            [map[""], qname]
          end
        end

        def expect(char)
          raise ParseError, "expected #{char.inspect} at offset #{@pos}" unless @src[@pos] == char

          @pos += 1
        end
      end
    end

    # -----------------------------------------------------------------------
    # Interpreting the XML tree as an XLIFF 2.2 document.
    # -----------------------------------------------------------------------
    module Interp
      ReadUnit = Struct.new(:id, :notes, :switch, :format, :segments, keyword_init: true)
      ReadSegment = Struct.new(:id, :case_values, :source_parts, :target_parts, keyword_init: true)

      module_function

      def document(xml)
        root = Xml.parse(xml)
        unless root.ns == CORE_NS && root.name == "xliff"
          raise ParseError, "not an XLIFF 2.x document (root is #{root.name.inspect} in namespace #{root.ns.inspect})"
        end

        version = attr(root, nil, "version")
        unless version && SUPPORTED_VERSIONS.include?(version)
          raise UnsupportedError, "unsupported XLIFF version #{version.inspect} (supported: #{SUPPORTED_VERSIONS.join(', ')})"
        end

        units = []
        seen_ids = {}
        core_children(root).each do |child|
          case child.name
          when "file" then file_units(child, units, seen_ids)
          when "notes", "skeleton" then next
          else raise UnsupportedError, "unsupported XLIFF core element <#{child.name}> in <xliff>"
          end
        end

        { units: units, source_language: attr(root, nil, "srcLang"), target_language: attr(root, nil, "trgLang") }
      end

      def core_children(el)
        el.children.select { |c| c.is_a?(Xml::El) && c.ns == CORE_NS }
      end

      def attr(el, ns, name)
        pair = el.attrs.find { |ans, an, _v| ans == ns && an == name }
        pair && pair[2]
      end

      def file_units(file, units, seen_ids)
        core_children(file).each do |child|
          case child.name
          when "unit" then unit(child, units, seen_ids)
          when "group" then file_units(child, units, seen_ids)
          when "notes", "skeleton" then next
          else raise UnsupportedError, "unsupported XLIFF core element <#{child.name}> in <file>"
          end
        end
      end

      def unit(el, units, seen_ids)
        id = attr(el, nil, "id")
        raise ParseError, "<unit> is missing its id attribute" if id.nil? || id.empty?
        raise ParseError, "duplicate unit id #{id.inspect}" if seen_ids[id]

        seen_ids[id] = true
        switch_raw = attr(el, PGS_NS, "switch")
        switch = switch_raw && parse_switch(switch_raw, id)
        format = attr(el, RHOELLA_NS, "format")
        if format && !%w[ftl mf2].include?(format)
          raise UnsupportedError, "unit #{id}: unsupported rh:format #{format.inspect}"
        end

        notes = []
        original_data = {}
        segments = []
        core_children(el).each do |child|
          case child.name
          when "notes" then notes.concat(notes_text(child))
          when "originalData" then original_data.merge!(original_data_map(child))
          when "segment" then segments << segment(child, id, original_data, switch)
          when "ignorable" then raise UnsupportedError, "unit #{id}: <ignorable> is not supported"
          else raise UnsupportedError, "unsupported XLIFF core element <#{child.name}> in <unit>"
          end
        end
        raise ParseError, "unit #{id}: <unit> carries no <segment>" if segments.empty?

        units << ReadUnit.new(
          id: id, notes: notes, switch: switch, format: format,
          segments: segments.map do |s|
            ReadSegment.new(id: s[:id], case_values: s[:case_values],
                            source_parts: s[:source_parts], target_parts: s[:target_parts])
          end
        )
      end

      def parse_switch(raw, unit_id)
        raw.strip.split(/\s+/).map do |item|
          kind, var = item.split(":", 2)
          unless var && !var.empty? && PGS_KINDS.include?(kind.to_s)
            raise ParseError, "unit #{unit_id}: invalid pgs:switch item #{item.inspect} " \
                              "(expected <#{PGS_KINDS.join('|')}>:<variable>)"
          end
          [kind, var]
        end
      end

      def notes_text(notes_el)
        notes_el.children.flat_map do |child|
          if child.is_a?(String)
            raise ParseError, "unexpected text in <notes>" unless child.strip.empty?

            []
          elsif child.ns == CORE_NS && child.name == "note"
            note_text(child)
          elsif child.ns != CORE_NS
            []
          else
            raise UnsupportedError, "unsupported XLIFF core element <#{child.name}> in <notes>"
          end
        end
      end

      def note_text(note_el)
        text = +""
        note_el.children.each do |c|
          if c.is_a?(String)
            text << c
          elsif c.ns != CORE_NS
            next
          else
            raise UnsupportedError, "unsupported markup inside <note>"
          end
        end
        [text.strip]
      end

      def original_data_map(el)
        el.children.each_with_object({}) do |child, out|
          next unless child.is_a?(Xml::El) && child.ns == CORE_NS

          unless child.name == "data"
            raise UnsupportedError, "unsupported XLIFF core element <#{child.name}> in <originalData>"
          end

          id = attr(child, nil, "id")
          raise ParseError, "<data> is missing its id attribute" if id.nil?

          out[id] = text_only(child)
        end
      end

      def text_only(el)
        el.children.map do |c|
          c.is_a?(String) ? c : raise(UnsupportedError, "unsupported element <#{c.name}> in text content")
        end.join
      end

      def segment(el, unit_id, original_data, switch)
        case_raw = attr(el, PGS_NS, "case")
        case_values = case_raw && case_raw.strip.split(/\s+/)
        if case_values && switch.nil?
          raise ParseError, "unit #{unit_id}: a <segment> carries pgs:case but the <unit> has no pgs:switch"
        end
        source = nil
        target = nil
        core_children(el).each do |child|
          case child.name
          when "source"
            raise ParseError, "unit #{unit_id}: duplicate <source> in <segment>" unless source.nil?

            source = parts_of(child, unit_id, original_data)
          when "target"
            raise ParseError, "unit #{unit_id}: duplicate <target> in <segment>" unless target.nil?

            target = parts_of(child, unit_id, original_data)
          else
            raise UnsupportedError, "unsupported XLIFF core element <#{child.name}> in <segment>"
          end
        end
        raise ParseError, "unit #{unit_id}: <segment> has no <source>" if source.nil?

        if case_values && switch && case_values.length != switch.length
          raise ParseError, "unit #{unit_id}: pgs:case has #{case_values.length} value(s) for #{switch.length} selector(s)"
        end

        { id: attr(el, nil, "id"), case_values: case_values, source_parts: source, target_parts: target }
      end

      # The inline content of <source> / <target>: text and <ph> codes.
      def parts_of(el, unit_id, original_data)
        parts = []
        el.children.each do |child|
          if child.is_a?(String)
            Xliff.append_streak(parts, child)
          elsif child.ns != CORE_NS
            next
          elsif child.name == "ph"
            disp = attr(child, nil, "disp")
            data_id = attr(child, nil, "dataRefStart")
            if disp
              parts << [:ph, disp]
            elsif data_id
              code = original_data[data_id]
              raise ParseError, "unit #{unit_id}: dataRefStart #{data_id.inspect} has no matching <data>" if code.nil?

              parts << [:ph, code]
            else
              # A TMS may put the code's text inside <ph>…</ph>.
              parts << [:ph, text_only(child)]
            end
          elsif %w[pc mrk cp ec sc].include?(child.name)
            raise UnsupportedError, "unit #{unit_id}: inline <#{child.name}> codes are not supported (only <ph>)"
          else
            raise UnsupportedError, "unsupported XLIFF core element <#{child.name}> in inline content"
          end
        end
        parts
      end
    end

    # -----------------------------------------------------------------------
    # The Fluent side: export (messages, terms, attributes, comments,
    # placeables, selects → pgs:1.0) and import (back to FTL).
    # -----------------------------------------------------------------------
    module Ftl
      module_function

      def export_units(source, kinds:, losses:)
        sink = []
        messages = Rhoella::Parser.parse(source, errors: sink)
        unless sink.empty?
          raise SyntaxError, "FTL source has parse errors: #{sink.map { |e| "#{e.type}: #{e.desc}" }.join('; ')}"
        end
        notes, orphans = notes_for(source)
        orphans.each do |text|
          losses << Loss.new(severity: :note, category: "comment-dropped",
                             message: "standalone comment not attached to a message: #{text[0, 60].inspect}")
        end
        units = []
        seen_ids = {}
        messages.each do |msg|
          note = notes[msg.id]
          if msg.pattern.nil?
            raise SyntaxError, "message #{msg.id.inspect} has neither a value nor attributes" if msg.attributes.empty?
          elsif msg.pattern.empty?
            losses << Loss.new(severity: :loss, category: "empty-pattern",
                               message: "#{msg.id}: the value has an empty pattern and is not exported")
          else
            switch, segments = plan_pattern(msg.pattern, kinds, losses, msg.id)
            add_unit(units, seen_ids, ExportUnit.new(id: msg.id, note: note, switch: switch, segments: segments))
            note = nil
          end
          msg.attributes.each do |aname, apattern|
            where = "#{msg.id}.#{aname}"
            if apattern.empty?
              losses << Loss.new(severity: :loss, category: "empty-pattern",
                                 message: "#{where}: the attribute has an empty pattern and is not exported")
              next
            end
            switch, segments = plan_pattern(apattern, kinds, losses, where)
            add_unit(units, seen_ids, ExportUnit.new(id: where, note: note, switch: switch, segments: segments))
            note = nil
          end
        end
        units
      end

      # XLIFF unit ids are unique; a duplicate message id (Fluent's
      # Overriding case) cannot be assigned two unit ids, so it is
      # refused loudly rather than emitted as an unimportable document.
      def add_unit(units, seen_ids, unit)
        if seen_ids[unit.id]
          raise UnsupportedError, "duplicate message id #{unit.id.inspect}: XLIFF unit ids must be unique"
        end

        seen_ids[unit.id] = true
        units << unit
      end

      # Doc comments directly above an entry become its note; comments
      # not attached to any entry are returned as orphans.
      def notes_for(source)
        entries = Rhoella::CST.parse(source).entries
        pending = []
        notes = {}
        orphans = []
        entries.each do |entry|
          case entry.kind
          when "comment"
            pending << comment_text(entry.text)
          when "message"
            notes[entry.id] = pending.join("\n") unless pending.empty?
            pending = []
          else
            orphans.concat(pending) unless pending.empty?
            pending = []
          end
        end
        orphans.concat(pending) unless pending.empty?
        [notes, orphans]
      end

      def comment_text(text)
        text.sub(/\A#+/, "").sub(/\A /, "").sub(/\r?\n\z/, "")
      end

      # Plan one value/attribute pattern: expand its selects into the
      # pgs switch + segment table, or keep non-representable selects
      # as opaque <.ph> codes.
      def plan_pattern(elements, kinds, losses, where)
        rows = expand(elements, kinds, losses, where, 0)
        if rows.length > MAX_SEGMENTS
          rows = opaque_rows(elements, losses, where, "pgs-expansion-cap")
        end
        schemas = rows.map { |cases, _parts| cases.map { |var, kind, _v| [kind, var] } }.uniq
        if schemas.length > 1
          rows = opaque_rows(elements, losses, where, "select-tuple-mismatch")
          schemas = rows.map { |cases, _parts| cases.map { |var, kind, _v| [kind, var] } }.uniq
        end
        switch = schemas.first
        if switch.map(&:last).uniq.length != switch.length
          rows = opaque_rows(elements, losses, where, "select-repeated-variable")
          switch = []
        end
        segments = rows.map do |cases, parts|
          [cases.empty? ? nil : cases.map { |_var, _kind, value| value }, parts]
        end
        [switch.empty? ? nil : switch, segments]
      end

      # Expand the pattern's selects: each select arm becomes a case
      # tuple [[var, kind, value], ...]; the elements become parts.
      def expand(elements, kinds, losses, where, _depth)
        rows = [[[], []]]
        elements.each do |el|
          if select_element?(el)
            arms = begin
              expand_select(el, kinds, losses, where)
            rescue ExpansionCap
              losses << Loss.new(severity: :note, category: "pgs-expansion-cap",
                                 message: "#{where}: select kept as an opaque inline code (the pgs:1.0 expansion exceeds #{MAX_SEGMENTS} segments)")
              :opaque
            end
            if arms == :opaque || (arms && rows.length * arms.length > MAX_SEGMENTS)
              if arms != :opaque
                losses << Loss.new(severity: :note, category: "pgs-expansion-cap",
                                   message: "#{where}: select kept as an opaque inline code (the pgs:1.0 expansion exceeds #{MAX_SEGMENTS} segments)")
              end
              disp = select_disp(el)
              rows.each { |row| Rhoella::Xliff.append_streak(row[1], [:ph, disp]) }
            elsif arms.nil?
              losses << Loss.new(severity: :note, category: "select-not-pgs",
                                 message: "#{where}: select kept as an opaque inline code (not representable as a pgs:1.0 switch)")
              disp = select_disp(el)
              rows.each { |row| Rhoella::Xliff.append_streak(row[1], [:ph, disp]) }
            else
              rows = rows.flat_map do |cases, parts|
                arms.map { |acases, aparts| [cases + acases, parts + aparts] }
              end
            end
          else
            part = element_part(el)
            rows.each { |row| Rhoella::Xliff.append_streak(row[1], part) }
          end
        end
        rows
      end

      def select_element?(el)
        el.is_a?(Array) && el[0] == :select
      end

      # One select element → rows of [cases, parts], or nil when it
      # cannot be mapped exactly to a pgs switch.
      def expand_select(el, kinds, losses, where)
        _tag, selector, variants, default = el
        return nil unless selector.is_a?(Array) && selector[0] == :var

        var = selector[1]
        return nil unless FTL_VAR.match?(var)

        keys = variants.map { |key, _els| key }
        return nil unless keys.all? { |key| Rhoella::Xliff.pgs_value?(key) }

        dindex = variants.index { |(_key, els)| els.equal?(default) }
        return nil if dindex.nil?

        dkey = keys[dindex]
        if dkey == "other"
          case_vals = keys
        else
          return nil if keys.include?("other")

          case_vals = keys.dup
          case_vals[dindex] = "other"
        end
        return nil if case_vals.uniq.length != case_vals.length

        kind = Rhoella::Xliff.classify_kind(keys, kinds[var])
        out = []
        variants.each_with_index do |(_key, els), i|
          sub = expand(els, kinds, losses, where, 1)
          raise ExpansionCap if sub.length > MAX_SEGMENTS

          sub.each { |scases, sparts| out << [[[var, kind, case_vals[i]]] + scases, sparts] }
          raise ExpansionCap if out.length > MAX_SEGMENTS
        end
        out
      end

      # The fallback: every select at any depth becomes an opaque ph.
      def opaque_rows(elements, losses, where, category)
        parts = []
        elements.each do |el|
          if select_element?(el)
            Rhoella::Xliff.append_streak(parts, [:ph, select_disp(el)])
          else
            Rhoella::Xliff.append_streak(parts, element_part(el))
          end
        end
        losses << Loss.new(severity: :note, category: category,
                           message: "#{where}: select expression(s) kept as opaque inline code (#{category})")
        [[[], parts]]
      end

      def element_part(el)
        case el[0]
        when :text then el[1]
        when :units then units_text(el[1])
        else [:ph, element_disp(el)]
        end
      end

      def units_text(units)
        units.pack("v*").force_encoding("UTF-16LE").encode("UTF-8")
      rescue StandardError
        units.pack("U*")
      end

      # The expression source (inside the braces) of a placeable.
      def element_disp(el)
        case el[0]
        when :var then "$#{el[1]}"
        when :message_ref then el[1]
        when :message_attr then "#{el[1]}.#{el[2]}"
        when :term_ref then el[1] + args_src(el[2])
        when :term_attr then "#{el[1]}.#{el[2]}" + args_src(el[3])
        when :func_ref then "#{el[1]}(#{args_list(el[2])})"
        else raise UnsupportedError, "unsupported FTL expression #{el[0].inspect}"
        end
      end

      # An expression in selector/argument position (literals included).
      def canonical_expr(el)
        case el[0]
        when :text then el[1]
        when :units then string_literal(el[1])
        else element_disp(el)
        end
      end

      def args_list(args)
        return "" if args.nil?

        named = args[:named] || {}
        positional = args[:positional] || []
        items = positional.map { |v| canonical_expr(v) }
        named.each { |k, v| items << "#{k}: #{canonical_expr(v)}" }
        items.join(", ")
      end

      def args_src(args)
        list = args_list(args)
        list.empty? ? "" : "(#{list})"
      end

      # The whole select as FTL source (with braces) — the disp of an
      # opaque select and the canonical form of nested selects.
      def select_disp(el)
        _tag, selector, variants, default = el
        # The default arm is the pgs fallback whatever its literal key
        # — its key normalizes to other (the pgs `other`, the catch-all
        # for select and the other category for plural; the two select
        # identically). When an explicit [other] arm exists beside a
        # non-other default, the literal key is kept: normalizing would
        # duplicate the [other] key in the emitted Fluent.
        collision = variants.any? { |key, els| !els.equal?(default) && key == "other" }
        arms = variants.map do |key, els|
          star = els.equal?(default) ? "*" : ""
          shown = els.equal?(default) && !collision ? "other" : key
          "#{star}[#{shown}] #{canonical_elements(els)}"
        end
        "{ #{canonical_expr(selector)} -> #{arms.join(' ')} }"
      end

      def canonical_elements(elements)
        last = elements.length - 1
        elements.each_with_index.map do |el, i|
          if el[0] == :text
            ftl_text_source(el[1], at_start: i.zero?, at_end: i == last)
          else
            canonical_element(el)
          end
        end.join
      end

      def canonical_element(el)
        case el[0]
        when :text then ftl_text_source(el[1], at_start: true, at_end: true)
        when :units then string_literal(el[1])
        when :select then select_disp(el)
        else "{ #{element_disp(el)} }"
        end
      end

      # Decoded text → FTL pattern text: braces, brackets, asterisks
      # (the select-arm markers) and line breaks become string literals
      # ({"{"}, {"["}, {"\u000A"}); a leading whitespace run at the
      # start of a pattern and a trailing run at its end are wrapped in
      # a literal so neither the parser's dedent nor the arm scan can
      # eat them.
      def ftl_text_source(str, at_start: false, at_end: false)
        return "" if str.empty?

        out = +""
        body = str
        if at_start
          lead = body[/\A[ \t\r\n]+/]
          if lead
            out << literal(lead)
            body = body[lead.length..]
          end
        end
        trail = nil
        if at_end
          trail = body[/[ \t\r\n]+\z/]
          body = body[0, body.length - trail.length] if trail
        end
        plain = +""
        run = +""
        body.each_char do |ch|
          if ch == "{" || ch == "}" || ch == "[" || ch == "*" || ch == "\n" || ch == "\r"
            unless plain.empty?
              out << plain
              plain = +""
            end
            run << ch
          else
            unless run.empty?
              out << literal(run)
              run = +""
            end
            plain << ch
          end
        end
        out << plain unless plain.empty?
        out << literal(run) unless run.empty?
        out << literal(trail) if trail
        out
      end

      def literal(str)
        %({"#{escape_literal(str)}"})
      end

      def escape_literal(str)
        str.gsub(/[\\"\u0000-\u001F]/) do |ch|
          case ch
          when "\\" then "\\\\"
          when '"' then '\\"'
          else format("\\u%04X", ch.ord)
          end
        end
      end

      # A UTF-16 code unit list → Fluent string literal.
      def string_literal(units)
        out = +'"'
        units.each do |u|
          out << if u == 0x22
            '\\"'
          elsif u == 0x5C
            "\\\\"
          elsif u < 0x20 || u > 0x7E
            format("\\u%04X", u)
          else
            u.chr
          end
        end
        out << '"'
        out
      end

      # --- import -----------------------------------------------------------

      def import_units(units, losses:)
        order = []
        slots = {}
        units.each do |u|
          id = u.id.to_s
          raise UnsupportedError, "unit id #{id.inspect} is not a Fluent message or attribute id" unless UNIT_ID.match?(id)

          base, attr = id.include?(".") ? id.split(".", 2) : [id, nil]
          slot = slots[base]
          if slot.nil?
            slot = { notes: [], value: nil, has_value: false, attrs: [] }
            slots[base] = slot
            order << base
          end
          slot[:notes].concat(u.notes) if u.notes && !u.notes.empty?
          source = unit_pattern_source(u, losses)
          if attr.nil?
            raise ParseError, "duplicate message unit #{base.inspect}" if slot[:has_value]

            slot[:value] = source
            slot[:has_value] = true
          else
            if slot[:attrs].any? { |an, _| an == attr }
              raise ParseError, "duplicate attribute unit #{id.inspect}"
            end
            slot[:attrs] << [attr, source]
          end
        end

        blocks = order.map do |base|
          slot = slots[base]
          lines = []
          slot[:notes].each do |note|
            note.split("\n", -1).each { |line| lines << (line.strip.empty? ? "#" : "# #{line}") }
          end
          if slot[:has_value]
            lines << "#{base} = #{slot[:value]}"
          else
            lines << "#{base} ="
          end
          slot[:attrs].each { |aname, asrc| lines << "    .#{aname} = #{asrc}" }
          lines.join("\n")
        end
        blocks.empty? ? "" : "#{blocks.join("\n\n")}\n"
      end

      def unit_pattern_source(unit, losses)
        ids = unit.segments.map { |s| s.case_values }.compact
        if unit.switch && !unit.switch.empty?
          build_select_source(unit.switch, unit.segments, losses, unit.id)
        else
          unless ids.empty?
            raise ParseError, "unit #{unit.id}: a <segment> carries pgs:case but the <unit> has no pgs:switch"
          end
          parts = unit.segments.flat_map(&:source_parts)
          parts_source_ftl(parts, losses, unit.id)
        end
      end

      def build_select_source(switch, segments, losses, where)
        selectors = switch.map do |kind, var|
          unless PGS_KINDS.include?(kind)
            raise UnsupportedError, "#{where}: unsupported pgs selector keyword #{kind.inspect}"
          end
          unless FTL_VAR.match?(var)
            raise UnsupportedError, "#{where}: pgs variable #{var.inspect} is not a Fluent variable name"
          end

          [kind, var]
        end
        rows = segments.map do |seg|
          vals = seg.case_values
          raise ParseError, "#{where}: segment in a pgs:switch unit has no pgs:case" if vals.nil?
          if vals.length != selectors.length
            raise ParseError, "#{where}: pgs:case has #{vals.length} value(s) for #{selectors.length} selector(s)"
          end
          vals.each do |v|
            unless FTL_VARIANT_KEY.match?(v)
              raise UnsupportedError, "#{where}: pgs:case value #{v.inspect} cannot be a Fluent variant key"
            end
          end
          [vals, seg.source_parts]
        end
        seen = {}
        rows.each do |vals, _parts|
          key = vals.join(" ")
          raise ParseError, "#{where}: duplicate pgs:case #{key.inspect}" if seen[key]

          seen[key] = true
        end
        build_select(selectors, rows, losses, where)
      end

      def build_select(selectors, rows, losses, where)
        _kind, var = selectors.first
        rest = selectors[1..]
        groups = []
        index = {}
        rows.each do |vals, parts|
          value = vals.first
          idx = index[value]
          if idx.nil?
            idx = groups.length
            index[value] = idx
            groups << [value, []]
          end
          groups[idx][1] << [vals[1..], parts]
        end
        arms = groups.map do |value, grows|
          inner = if rest.empty?
            raise ParseError, "#{where}: duplicate pgs:case tuple" if grows.length != 1

            parts_source_ftl(grows.first[1], losses, where)
          else
            build_select(rest, grows, losses, where)
          end
          [value, inner]
        end
        dindex = arms.index { |value, _src| value == "other" }
        if dindex.nil?
          dindex = arms.length - 1
          losses << Loss.new(severity: :note, category: "select-default",
                             message: "#{where}: no pgs:case \"other\" arm for $#{var}; the last arm became the Fluent default")
        end
        body = arms.each_with_index.map do |(value, src), i|
          "#{i == dindex ? '*' : ''}[#{value}] #{src}"
        end.join(" ")
        "{ $#{var} -> #{body} }"
      end

      def parts_source_ftl(parts, losses, where)
        last = parts.length - 1
        parts.each_with_index.map do |part, i|
          if part.is_a?(Array)
            disp = part[1]
            if disp.start_with?("{")
              disp
            else
              "{ #{disp} }"
            end
          else
            ftl_text_source(part, at_start: i.zero?, at_end: i == last)
          end
        end.join
      end
    end

    # -----------------------------------------------------------------------
    # The MessageFormat 2 side: export and import.
    # -----------------------------------------------------------------------
    module Mf2
      module_function

      def export_units(source, kinds:, id:, losses:)
        begin
          msg = Rhoella::MF2.parse(source)
        rescue Rhoella::MF2::SyntaxError, Rhoella::MF2::DataModelError => e
          raise SyntaxError, "MF2 source: #{e.message}"
        end
        case msg.kind
        when :message
          if msg.declarations && !msg.declarations.empty?
            raise UnsupportedError, "MF2 message with .input/.local declarations cannot be represented in XLIFF"
          end
          parts = pattern_parts(msg.pattern)
          [ExportUnit.new(id: id, note: nil, switch: nil, segments: [[nil, parts]])]
        when :select
          [select_unit(msg, id, kinds, losses)]
        else
          raise UnsupportedError, "unsupported MF2 message kind #{msg.kind.inspect}"
        end
      end

      def select_unit(msg, id, kinds, losses)
        declarations = {}
        (msg.declarations || []).each do |d|
          if d.kind == :input
            declarations[d.name] = d
          else
            raise UnsupportedError, "MF2 .local declaration $#{d.name} cannot be represented in XLIFF"
          end
        end
        selectors = msg.selectors.map do |sel|
          unless sel.is_a?(Rhoella::MF2::VariableRef)
            raise UnsupportedError, "MF2 selector #{sel.inspect} is not a variable reference and cannot map to pgs:1.0"
          end
          sel
        end
        vars = selectors.map(&:name)
        if vars.uniq.length != vars.length
          raise UnsupportedError, "MF2 selectors repeat a variable; cannot map to pgs:1.0"
        end
        vars.each do |v|
          raise UnsupportedError, "MF2 variable $#{v} is not a valid pgs switch variable" unless PGS_VALUE.match?(v)
        end
        switch = selectors.map do |sel|
          kind = selector_kind(declarations[sel.name], kinds[sel.name], sel.name)
          [kind, sel.name]
        end
        saw_catchall = Array.new(switch.length, false)
        saw_explicit_other = Array.new(switch.length, false)
        msg.variants.each do |variant|
          if variant.keys.length != switch.length
            raise UnsupportedError, "MF2 variant has #{variant.keys.length} key(s) for #{switch.length} selector(s)"
          end
          variant.keys.each_with_index do |key, i|
            if key == Rhoella::MF2::CATCHALL
              saw_catchall[i] = true
            else
              k = key.to_s
              unless MF2_KEY.match?(k)
                raise UnsupportedError, "MF2 variant key #{k.inspect} is not expressible as a pgs:case value"
              end
              saw_explicit_other[i] = true if k == "other"
            end
          end
        end
        switch.each_with_index do |(_kind, var), i|
          next unless saw_catchall[i] && saw_explicit_other[i]

          raise UnsupportedError,
                "MF2 selector $#{var} uses both the explicit key \"other\" and a * catch-all; " \
                "both map to pgs:case \"other\" (not representable)"
        end
        segments = []
        seen = {}
        msg.variants.each do |variant|
          vals = variant.keys.map { |key| key == Rhoella::MF2::CATCHALL ? "other" : key.to_s }
          tuple = vals.join(" ")
          raise UnsupportedError, "MF2 variants repeat the case tuple #{tuple.inspect}" if seen[tuple]

          seen[tuple] = true
          segments << [vals, pattern_parts(variant.pattern)]
        end
        ExportUnit.new(id: id, note: nil, switch: switch, segments: segments)
      end

      def selector_kind(decl, hint, name)
        return hint if hint
        raise UnsupportedError, "MF2 selector $#{name} has no .input declaration" if decl.nil?

        fn = decl.expr && decl.expr.function
        fname = fn && fn.name
        case fname
        when "number"
          opt = (fn.options || []).find { |o| o.name.to_s == "select" }
          value = opt && (opt.value.respond_to?(:value) ? opt.value.value : opt.value)
          %w[ordinal].include?(value.to_s) ? "ordinal" : "plural"
        when "string", nil
          "select"
        else
          raise UnsupportedError, "MF2 selector function :#{fname} has no pgs:1.0 mapping"
        end
      end

      def pattern_parts(elements)
        parts = []
        (elements || []).each do |el|
          case el[0]
          when :text
            Rhoella::Xliff.append_streak(parts, el[1])
          when :placeholder
            obj = el[1]
            disp = if obj.is_a?(Rhoella::MF2::Expr)
              obj.source
            elsif obj.is_a?(Rhoella::MF2::Markup)
              markup_source(obj)
            else
              raise UnsupportedError, "unsupported MF2 placeholder #{obj.class}"
            end
            parts << [:ph, disp]
          else
            raise UnsupportedError, "unsupported MF2 pattern element #{el[0].inspect}"
          end
        end
        parts
      end

      def markup_source(markup)
        opts = (markup.options || []).map { |o| " #{literal_option(o)}" }.join
        attrs = (markup.attributes || []).map { |a| " #{literal_option(a)}" }.join
        case markup.kind
        when :open then "{##{markup.name}#{opts}#{attrs}}"
        when :close then "{/#{markup.name}}"
        when :standalone then "{##{markup.name}#{opts}#{attrs} /}"
        else raise UnsupportedError, "unsupported MF2 markup kind #{markup.kind.inspect}"
        end
      end

      def literal_option(opt)
        value = opt.value
        unless value.respond_to?(:value) && value.respond_to?(:quoted)
          raise UnsupportedError, "MF2 option #{opt.name.inspect} carries a non-literal value (not supported)"
        end

        if value.quoted
          "#{opt.name}=|#{value.value.to_s.gsub(/[\\|]/) { |c| "\\#{c}" }}|"
        else
          "#{opt.name}=#{value.value}"
        end
      end

      def import_units(units, losses:)
        raise UnsupportedError, "MF2 import expects exactly one <unit> (got #{units.length})" unless units.length == 1

        u = units.first
        if u.switch && !u.switch.empty?
          switch_source(u, losses)
        else
          parts = u.segments.flat_map(&:source_parts)
          "{{#{pattern_source(parts, losses, u.id)}}}"
        end
      end

      def switch_source(u, losses)
        switch = u.switch.map do |kind, var|
          raise UnsupportedError, "unsupported pgs selector keyword #{kind.inspect}" unless PGS_KINDS.include?(kind)
          unless MF2_VAR.match?(var)
            raise UnsupportedError, "pgs variable #{var.inspect} is not a valid MF2 variable name"
          end
          [kind, var]
        end
        rows = u.segments.map do |seg|
          vals = seg.case_values
          raise ParseError, "unit #{u.id}: segment in a pgs:switch unit has no pgs:case" if vals.nil?
          if vals.length != switch.length
            raise ParseError, "unit #{u.id}: pgs:case has #{vals.length} value(s) for #{switch.length} selector(s)"
          end
          vals.each do |v|
            unless v == "other" || MF2_KEY.match?(v)
              raise UnsupportedError, "unit #{u.id}: pgs:case value #{v.inspect} cannot be an MF2 variant key"
            end
          end
          [vals, seg.source_parts]
        end
        keys = rows.map { |vals, _| vals.map { |v| v == "other" ? "*" : v } }
        seen = {}
        keys.each do |ks|
          key = ks.join(" ")
          raise ParseError, "unit #{u.id}: duplicate pgs:case #{key.inspect}" if seen[key]

          seen[key] = true
        end
        # The fallback variant (every selector *) goes last.
        fb = keys.index { |ks| ks.all? { |k| k == "*" } }
        if fb && fb != rows.length - 1
          pair = rows[fb]
          rows = rows[0...fb] + rows[(fb + 1)..] + [pair]
        end
        lines = switch.map { |kind, var| ".input {$#{var} #{input_function(kind)}}" }
        lines << ".match #{switch.map { |_kind, var| "$#{var}" }.join(' ')}"
        rows.each_with_index do |(vals, parts), i|
          ks = vals.map { |v| v == "other" ? "*" : v }.join(" ")
          lines << "#{ks} {{#{pattern_source(parts, losses, u.id)}}}"
        end
        lines.join("\n")
      end

      def input_function(kind)
        case kind
        when "plural" then ":number"
        when "ordinal" then ":number select=ordinal"
        else ":string"
        end
      end

      def pattern_source(parts, losses, where)
        out = +""
        parts.each do |part|
          if part.is_a?(Array)
            disp = part[1]
            out << if disp.start_with?("{")
              disp
            else
              "{#{disp}}"
            end
          else
            out << mf2_text_escape(part)
          end
        end
        out
      end

      def mf2_text_escape(str)
        str.gsub(/[\\{}]/, "\\" => "\\\\", "{" => "\\{", "}" => "\\}")
      end
    end
  end
end
