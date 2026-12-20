# frozen_string_literal: true

module Rhoella
  # The concrete syntax tree (rhoella/rhoella#271): a lossless,
  # span-carrying view of an FTL resource. Every character of the source
  # belongs to exactly one node:
  #
  #   comment  — a `#` comment line (trivia)
  #   blank    — a whitespace-only line outside a message block (trivia)
  #   message  — a message (or term) block: its id line, continuation
  #              lines, attribute lines and interior blank lines
  #   junk     — any line the parser does not take: an unindented
  #              non-id line, or a line outside any block
  #
  # A parsed source is a Document of Entry records — attribute access
  # (document.entries, entry.kind, entry.span, ...; spans are
  # [start, stop) code-point offsets into the source; line is 1-based;
  # column is 1-based, code points):
  #   Entry: kind, span, line, text (the exact source slice)
  #   message entries add: id, id_span, attributes
  #     Attribute: name, name_span, span
  #
  # `CST.print(document)` concatenates the nodes' slices — the
  # round-trip: parse -> print -> parse is identical.
  #
  # `CST::Stream` is the incremental parser: `feed(chunk)` returns the
  # nodes that have become stable (a chunk boundary never splits a node,
  # whatever the split point; junk recovery crosses chunks), and
  # `finish` returns the rest. The entries of the concatenated feeds
  # equal `CST.parse(source)`.
  #
  # `CST.diagnostics(source)` is the first consumer of the spans: the
  # parser's error records with line/column and the node's span.
  module CST
    ID_LINE = /\A(-?[A-Za-z][A-Za-z0-9_-]*)[ \t]*=[ \t]?(.*)\z/.freeze
    ATTR_LINE = /\A\.([A-Za-z][A-Za-z0-9_-]*)[ \t]*=[ \t]?(.*)\z/.freeze
    COMMENT = /\A#/.freeze

    # A CST node: kind ("message" | "comment" | "blank" | "junk"), span
    # ([start, stop) code-point offsets), 1-based line, and the exact
    # source slice as text. Message nodes add their id, id_span and
    # attributes (Attribute: name, name_span, span).
    Attribute = Struct.new(:name, :name_span, :span, keyword_init: true)
    Entry = Struct.new(:kind, :span, :line, :text, :id, :id_span, :attributes,
                       keyword_init: true) do
      def message?
        kind == "message"
      end
    end

    # A parsed source: the contiguous Entry list.
    Document = Struct.new(:entries)

    # A parser error record with its position and the owning node's span.
    Diagnostic = Struct.new(:type, :message, :line, :column, :span, keyword_init: true)

    module_function

    # Parse a source into a Document: the contiguous Entry list.
    # entries[0].span[0] == 0, each entry starts where the previous
    # ends, and the last ends at the source length (an empty source
    # has no entries).
    def parse(source)
      source = source.to_s
      lines = scan_lines(source)
      entries = []
      i = 0
      n = lines.length
      while i < n
        line = lines[i]
        text = line[:text]
        if (match = ID_LINE.match(text))
          i = parse_block(source, lines, i, match, entries)
        elsif COMMENT.match?(text)
          entries << leaf("comment", line, source)
          i += 1
        elsif text.strip.empty?
          entries << leaf("blank", line, source)
          i += 1
        else
          entries << leaf("junk", line, source)
          i += 1
        end
      end
      Document.new(entries)
    end

    # The round-trip printer: the nodes' source slices, concatenated.
    def print(document)
      document.entries.map(&:text).join
    end

    # The parser's error records with positions — the first consumer of
    # the spans: [{ type, message, line, column, span }, ...].
    def diagnostics(source)
      source = source.to_s
      out = []
      parse(source).entries.each do |entry|
        case entry.kind
        when "junk"
          content = entry.text.sub(/\r?\n\z/, "").sub(/\r\z/, "")
          out << Diagnostic.new(type: "Parser", message: "junk line #{content.inspect}",
                                line: entry.line, column: 1, span: entry.span)
        when "message"
          sink = []
          Rhoella::Parser.parse(entry.text, errors: sink)
          sink.each do |record|
            out << Diagnostic.new(type: record.type, message: record.desc,
                                  line: entry.line, column: 1, span: entry.span)
          end
        end
      end
      out
    end

    # --- internals ---------------------------------------------------------

    def scan_lines(source)
      lines = []
      pos = 0
      len = source.length
      while pos < len
        nl = source.index("\n", pos)
        cr = source.index("\r", pos)
        if nl.nil? && cr.nil?
          lines << { start: pos, stop: len, text: source[pos...len] }
          break
        end
        if cr && (nl.nil? || cr < nl)
          stop = source[cr + 1] == "\n" ? cr + 2 : cr + 1
          lines << { start: pos, stop: stop, text: source[pos...cr] }
          pos = stop
        else
          lines << { start: pos, stop: nl + 1, text: source[pos...nl] }
          pos = nl + 1
        end
      end
      lines.each_with_index { |line, i| line[:line] = i + 1 }
      lines
    end

    def leaf(kind, line, source)
      Entry.new(
        kind: kind,
        span: [line[:start], line[:stop]],
        line: line[:line],
        text: source[line[:start]...line[:stop]]
      )
    end

    def unbalanced?(block)
      raw = (block[:value] + block[:attrs].values.flatten).join("\n")
      open = 0
      in_string = false
      raw.each_char do |ch|
        if in_string
          in_string = false if ch == '"'
        elsif ch == '"'
          in_string = true
        elsif ch == "{"
          open += 1
        elsif ch == "}"
          open -= 1
        end
      end
      open.positive?
    end

    # Parse a message block starting at lines[index] (the id line);
    # returns the index of the first line after the block.
    def parse_block(source, lines, index, match, entries)
      first = lines[index]
      id = match[1]
      block = {
        value: [match[2]],
        attrs: {},
        attr_order: [],
        current: :value
      }
      i = index + 1
      n = lines.length
      while i < n
        line = lines[i]
        text = line[:text]
        break if ID_LINE.match?(text) || COMMENT.match?(text)

        if text.strip.empty?
          j = i + 1
          j += 1 while j < n && lines[j][:text].strip.empty?
          nxt = lines[j]
          if nxt && (nxt[:text] =~ /\A[ \t]/ || unbalanced?(block))
            (i...j).each do
              if block[:current] == :value
                block[:value] << ""
              else
                block[:attrs][block[:current]] << ""
                touch_attr(block, block[:current], lines[j - 1][:stop])
              end
            end
            i = j
            next
          end
          break
        elsif text =~ /\A[ \t]/ && (attr = ATTR_LINE.match(text.strip))
          name = attr[1]
          lead = text.length - text.lstrip.length
          name_start = line[:start] + lead + 1
          record = block[:attr_order].find { |a| a[:name] == name }
          if record
            record[:name_span] = [name_start, name_start + name.length]
            record[:start] = line[:start]
            record[:last_stop] = line[:stop]
          else
            record = { name: name,
                       name_span: [name_start, name_start + name.length],
                       start: line[:start], last_stop: line[:stop] }
            block[:attr_order] << record
          end
          block[:attrs][name] = [attr[2]]
          block[:current] = name
          i += 1
        elsif text =~ /\A[ \t]/ || unbalanced?(block)
          if block[:current] == :value
            block[:value] << text
          else
            block[:attrs][block[:current]] << text
            touch_attr(block, block[:current], line[:stop])
          end
          i += 1
        else
          break
        end
      end

      stop = lines[i - 1][:stop]
      entries << Entry.new(
        kind: "message",
        span: [first[:start], stop],
        line: first[:line],
        text: source[first[:start]...stop],
        id: id,
        id_span: [first[:start], first[:start] + id.length],
        attributes: block[:attr_order].map do |record|
          Attribute.new(name: record[:name], name_span: record[:name_span],
                        span: [record[:start], record[:last_stop]])
        end
      )
      i
    end

    def touch_attr(block, name, stop)
      record = block[:attr_order].find { |a| a[:name] == name }
      record[:last_stop] = stop if record && stop > record[:last_stop]
    end

    # The incremental parser: feed(chunk) returns the entries that have
    # become stable (complete); finish returns the rest. The emitted
    # entries equal CST.parse of the whole input.
    class Stream
      def initialize
        @buffer = +""
        @emitted = 0
      end

      def feed(chunk)
        @buffer << chunk.to_s
        emit(false)
      end

      def finish
        emit(true)
      end

      private

      # An entry is stable when no later input can change it:
      #
      #   * a message block may still grow (an indented line continues
      #     it, an interior blank may still appear) — so everything
      #     from the last message node on is held back;
      #   * a trailing line without a newline is not even a line yet (a
      #     few more characters can turn junk into an id line, a `#`
      #     into a comment, a message id into a longer one) — the entry
      #     holding it is held back too.
      #
      # Everything before both is final: the lines that closed the last
      # message are already decided.
      def emit(final)
        entries = CST.parse(@buffer).entries
        hold_from = entries.length
        unless final
          last_message = entries.rindex(&:message?)
          hold_from = last_message if last_message && last_message < hold_from
          unless @buffer.empty? || @buffer.end_with?("\n")
            hold_from = [hold_from, entries.length - 1].min if entries.any?
          end
        end
        newly = entries[@emitted...hold_from] || []
        @emitted = [@emitted, hold_from].max
        newly
      end
    end
  end
end
