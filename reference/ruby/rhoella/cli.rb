# frozen_string_literal: true

require "json"

module Rhoella
  # The `rhoella` command line (rhoella/rhoella#267): catalog lint and
  # cross-reference validation over FTL resources, and the sealed-package
  # checks. The engine boundary holds: lint/validate never render, and a
  # formatter is a CST concern (not part of this surface).
  module CLI
    USAGE = <<~TEXT
      Usage: rhoella <command> [options] [files...]

      Commands:
        lint FILE...                 parse FTL resources; report the parser's errors (exit 1 on errors)
        validate FILE... [--locale LOCALE] [--cldr PATH]
                                     cross-reference checks: undefined message / term / attribute
                                     references, duplicate ids, and select keys against the sealed
                                     CLDR plural categories (when a locale and the package are given)
        qa --source FILE --target FILE --source-locale L --target-locale L [--json]
                                     compare a translation catalog with its source: missing/extra messages and
                                     attributes, variables, terms, plural arms, values identical to the source
        diff OLD NEW [--json]        list the changes between two catalog versions (entries, values, attributes,
                                     variables, terms, plural arms)
        migrate icu-mf1 FILE... [--format mf2|ftl] [--id ID] [--locale LOCALE] [--out FILE] [--json]
                                     convert ICU MessageFormat 1 messages to MessageFormat 2 (default)
                                     or Fluent; loss records and the summary go to standard error
        xliff export FILE [--format ftl|mf2] [--source-locale L] [--target-locale L] [--out FILE] [--json]
                                     write an XLIFF 2.2 document (Core + the Plural, Gender, and Select
                                     module pgs:1.0) from FTL (default) or MessageFormat 2 source
        xliff import FILE [--format ftl|mf2] [--out FILE] [--source] [--json]
                                     read an XLIFF 2.2 document back into FTL (default) or MessageFormat 2
                                     source (a segment's <target> when present, else <source>)
        cldr verify [PATH]           verify the sealed CLDR data package (every artifact's seal)
        cldr locales [PATH]          list the sealed package's locales and its release
        doctor                       print the engine, native-extension and CLDR package diagnostics
        version                      print the version
        help                         this text
    TEXT

    NUMERIC_KEY = /\A-?\d+(?:\.\d+)?\z/.freeze

    module_function

    def run(argv, out: $stdout, err: $stderr)
      command = argv.first
      rest = argv.drop(1)
      case command
      when "lint" then lint(rest, out: out, err: err)
      when "validate" then validate(rest, out: out, err: err)
      when "qa" then qa(rest, out: out, err: err)
      when "diff" then diff(rest, out: out, err: err)
      when "migrate" then migrate(rest, out: out, err: err)
      when "xliff" then xliff(rest, out: out, err: err)
      when "cldr" then cldr(rest, out: out, err: err)
      when "doctor" then doctor(out: out)
      when "version", "--version", "-v" then out.puts "rhoella #{Rhoella::VERSION}"; 0
      when "help", "--help", "-h" then out.puts USAGE; 0
      when nil
        err.puts USAGE
        1
      else
        err.puts "rhoella: unknown command #{command.inspect}"
        err.puts USAGE
        2
      end
    end

    # lint FILE... — parse every file and report the parser's error
    # records (junk lines, degenerate entries, broken attributes).
    def lint(files, out:, err:)
      return usage_error(err, "lint needs at least one FILE") if files.empty?

      errors = 0
      files.each do |file|
        source = read_file(file, err)
        return 2 if source.nil?

        sink = []
        Rhoella::Parser.parse(source, errors: sink)
        sink.each do |record|
          errors += 1
          out.puts "#{file}: #{record.type}: #{record.desc}"
        end
      end
      out.puts "lint: #{files.length} file(s), #{errors} error(s)"
      errors.zero? ? 0 : 1
    end

    # validate FILE... [--locale LOCALE] [--cldr PATH] — cross-reference
    # checks: undefined message / term / attribute references, duplicate
    # ids, and — with a locale and the sealed package — select keys
    # against the CLDR plural categories.
    def validate(args, out:, err:)
      locale = nil
      files = []
      i = 0
      while i < args.length
        case args[i]
        when "--locale"
          locale = args[i + 1]
          i += 2
        when "--cldr"
          Rhoella::Cldr.data_path = args[i + 1]
          i += 2
        else
          files << args[i]
          i += 1
        end
      end
      return usage_error(err, "validate needs at least one FILE") if files.empty?

      entries = []
      errors = []
      files.each do |file|
        source = read_file(file, err)
        return 2 if source.nil?

        sink = []
        Rhoella::Parser.parse(source, errors: sink).each { |message| entries << [file, message] }
        sink.each { |record| errors << "#{file}: #{record.type}: #{record.desc}" }
      end

      by_id = {}
      seen_in = {}
      entries.each do |file, message|
        if by_id.key?(message.id)
          errors << "#{file}: duplicate id #{message.id.inspect} (also in #{seen_in[message.id]})"
        else
          by_id[message.id] = message
          seen_in[message.id] = file
        end
      end

      context = { by_id: by_id, errors: errors }
      plural_key_checks(context, locale)
      entries.each do |file, message|
        where = "#{file}:#{message.id}"
        walk_elements(message.pattern, context, where) if message.pattern
        message.attributes.each { |name, elements| walk_elements(elements, context, "#{where}.#{name}") }
      end

      errors.each { |line| out.puts line }
      out.puts "validate: #{files.length} file(s), #{entries.length} message(s), #{errors.length} error(s)"
      errors.empty? ? 0 : 1
    end

    def plural_key_checks(context, locale)
      return unless locale

      rules = Rhoella::Cldr.plural_rules(locale)
      return unless rules

      context[:locale] = locale
      context[:plural_categories] = (rules.keys + ["other"]).uniq
    rescue Rhoella::CldrError
      nil
    end

    def walk_elements(elements, context, where)
      return unless elements.is_a?(Array)

      elements.each do |element|
        case element[0]
        when :message_ref
          check_target(element[1], nil, context, where, "message")
        when :message_attr
          check_target(element[1], element[2], context, where, "message")
        when :term_ref
          check_target(element[1], nil, context, where, "term")
          walk_args(element[2], context, where) if element.length > 2
        when :term_attr
          check_target(element[1], element[2], context, where, "term")
          walk_args(element[3], context, where) if element.length > 3
        when :func_ref
          walk_args(element[2], context, where)
        when :select
          walk_elements([element[1]], context, where)
          if number_selector?(element[1]) && context[:plural_categories]
            check_plural_select(element, context, where)
          end
          element[2].each { |(_key, arm)| walk_elements(arm, context, where) }
          walk_elements(element[3], context, where)
        end
      end
    end

    def check_target(id, attribute, context, where, kind)
      target = context[:by_id][id]
      if target.nil?
        context[:errors] << "#{where}: undefined #{kind} #{id.inspect}"
      elsif attribute && !target.attributes.key?(attribute)
        context[:errors] << "#{where}: #{kind} #{id.inspect} has no attribute .#{attribute}"
      end
    end

    def number_selector?(selector)
      selector.is_a?(Array) && selector[0] == :func_ref && selector[1] == "NUMBER"
    end

    def check_plural_select(element, context, where)
      keys = element[2].map(&:first)
      return if keys.empty?

      keys.each do |key|
        next if NUMERIC_KEY.match?(key)
        next if context[:plural_categories].include?(key)

        context[:errors] << "#{where}: plural key [#{key}] is not a CLDR plural category for " \
                           "#{context[:locale]} (valid: #{context[:plural_categories].join(', ')})"
      end
    end

    def walk_args(args, context, where)
      return unless args.is_a?(Hash)

      (args[:positional] || []).each { |value| walk_value(value, context, where) }
      (args[:named] || {}).each_value { |value| walk_value(value, context, where) }
    end

    def walk_value(value, context, where)
      return if value.nil?

      if value.is_a?(Array) && value.first.is_a?(Symbol)
        walk_elements([value], context, where)
      elsif value.is_a?(Array)
        walk_elements(value, context, where)
      end
    end


    # qa --source FILE --target FILE --source-locale L --target-locale L
    # [--json] — compare a translation catalog with its source
    # (rhoella/rhoella#497): the findings of Rhoella.qa_catalog, one
    # line each, then "qa: N finding(s)". --json prints one JSON document
    # ("source", "target", "findings", "summary") instead of the text.
    # Exit 1 when there is at least one finding, 0 clean, 2 on a usage
    # error or a missing file.
    def qa(args, out:, err:)
      source_file = nil
      target_file = nil
      source_locale = nil
      target_locale = nil
      json = false
      i = 0
      while i < args.length
        case args[i]
        when "--source" then source_file = args[i + 1]; i += 2
        when "--target" then target_file = args[i + 1]; i += 2
        when "--source-locale" then source_locale = args[i + 1]; i += 2
        when "--target-locale" then target_locale = args[i + 1]; i += 2
        when "--json" then json = true; i += 1
        else
          return usage_error(err, "unknown option #{args[i]}") if args[i].start_with?("--")

          return usage_error(err, "qa takes no positional arguments: #{args[i]}")
        end
      end
      return usage_error(err, "qa needs --source FILE") if source_file.nil?
      return usage_error(err, "qa needs --target FILE") if target_file.nil?
      return usage_error(err, "qa needs --source-locale LOCALE") if source_locale.nil?
      return usage_error(err, "qa needs --target-locale LOCALE") if target_locale.nil?

      source = read_file(source_file, err)
      return 2 if source.nil?

      target = read_file(target_file, err)
      return 2 if target.nil?

      findings = Rhoella.qa_catalog(source, target,
                                    source_locale: source_locale, target_locale: target_locale)
      if json
        doc = {
          "source" => source_file,
          "target" => target_file,
          "findings" => findings.map do |finding|
            { "code" => finding["code"], "entry" => finding["entry"],
              "attribute" => finding["attribute"], "detail" => finding["detail"],
              "side" => finding["side"] }
          end,
          "summary" => { "findings" => findings.length }
        }
        out.puts JSON.pretty_generate(doc)
      else
        findings.each { |finding| out.puts finding_line(finding) }
        out.puts "qa: #{findings.length} finding(s)"
      end
      findings.empty? ? 0 : 1
    end

    # diff OLD NEW [--json] — the changes between two FTL catalog
    # versions (rhoella/rhoella#497): one line per change of
    # Rhoella.diff_catalog, then "diff: N change(s)". --json prints one
    # JSON document ("old", "new", "changes", "summary"). Exit 0 (a diff
    # is informational), 2 on a usage error or a missing file.
    def diff(args, out:, err:)
      json = false
      files = []
      args.each do |arg|
        if arg == "--json"
          json = true
        elsif arg.start_with?("--")
          return usage_error(err, "unknown option #{arg}")
        else
          files << arg
        end
      end
      return usage_error(err, "diff needs OLD and NEW files") unless files.length == 2

      old_source = read_file(files[0], err)
      return 2 if old_source.nil?

      new_source = read_file(files[1], err)
      return 2 if new_source.nil?

      changes = Rhoella.diff_catalog(old_source, new_source)
      if json
        doc = {
          "old" => files[0],
          "new" => files[1],
          "changes" => changes.map do |change|
            { "code" => change["code"], "entry" => change["entry"],
              "attribute" => change["attribute"], "detail" => change["detail"] }
          end,
          "summary" => { "changes" => changes.length }
        }
        out.puts JSON.pretty_generate(doc)
      else
        changes.each { |change| out.puts finding_line(change) }
        out.puts "diff: #{changes.length} change(s)"
      end
      0
    end

    # One finding/change line: "CODE: entry[.attribute]" plus " (detail)"
    # when the detail is non-empty; a parse-error renders as
    # "parse-error: side: message".
    def finding_line(record)
      if record["code"] == "parse-error"
        return "parse-error: #{record['side']}: #{record['detail']}"
      end

      subject = record["entry"].to_s
      subject += ".#{record['attribute']}" if record["attribute"]
      detail = record["detail"].to_s
      detail.empty? ? "#{record['code']}: #{subject}" : "#{record['code']}: #{subject} (#{detail})"
    end

    # migrate icu-mf1 FILE... [--format mf2|ftl] [--id ID] [--locale LOCALE]
    # [--out FILE] [--json] — convert ICU MessageFormat 1 messages to
    # MessageFormat 2 (default) or Fluent (FTL). The converted text goes
    # to standard output (or --out FILE); loss records and the summary go
    # to standard error. Exit 0 when every file converted (losses are
    # reported, not failures), 1 when a file could not be parsed or
    # converted, 2 on a usage error or a missing file.
    def migrate(args, out:, err:)
      unless args.first == "icu-mf1"
        return usage_error(err, "migrate needs a subcommand: icu-mf1")
      end

      format = "mf2"
      id = nil
      locale = nil
      out_file = nil
      json = false
      files = []
      i = 1
      while i < args.length
        case args[i]
        when "--format"
          format = args[i + 1].to_s
          return usage_error(err, "--format must be mf2 or ftl") unless %w[mf2 ftl].include?(format)

          i += 2
        when "--id"
          id = args[i + 1]
          i += 2
        when "--locale"
          locale = args[i + 1]
          i += 2
        when "--out"
          out_file = args[i + 1]
          i += 2
        when "--json"
          json = true
          i += 1
        else
          return usage_error(err, "unknown option #{args[i]}") if args[i].start_with?("--")

          files << args[i]
          i += 1
        end
      end
      return usage_error(err, "migrate icu-mf1 needs at least one FILE") if files.empty?

      records = []
      errors = 0
      total_losses = 0
      files.each do |file|
        source = read_file(file, err)
        return 2 if source.nil?

        msg_id = id || (format == "ftl" ? ftl_id_for(file) : "m")
        begin
          result = Rhoella::Migrate.icu_mf1(source, format: format, id: msg_id, locale: locale)
        rescue Rhoella::Migrate::Error, ArgumentError => e
          errors += 1
          err.puts "#{file}: #{e.message}"
          next
        end
        total_losses += result.losses.length
        result.losses.each do |loss|
          err.puts "#{file}: #{loss.severity} [#{loss.category}]: #{loss.message}"
        end
        records << [file, result]
      end

      if json
        doc = {
          "files" => records.map do |file, result|
            {
              "path" => file,
              "format" => result.format.to_s,
              "id" => result.id,
              "text" => result.text,
              "arguments" => result.arguments,
              "losses" => result.losses.map do |loss|
                { "severity" => loss.severity.to_s, "category" => loss.category, "message" => loss.message }
              end
            }
          end,
          "summary" => { "files" => files.length, "errors" => errors, "losses" => total_losses }
        }
        out.puts JSON.pretty_generate(doc)
      else
        text = records.map do |file, result|
          body = result.text.end_with?("\n") ? result.text : "#{result.text}\n"
          files.length > 1 ? "# #{file}\n#{body}" : body
        end.join
        if out_file
          File.write(out_file, text)
          err.puts "migrate: wrote #{out_file}"
        else
          out.print(text)
        end
      end
      err.puts "migrate: #{files.length} file(s), #{total_losses} loss(es), #{errors} error(s)"
      errors.zero? ? 0 : 1
    end

    def ftl_id_for(file)
      base = File.basename(file).sub(/\.[^.]*\z/, "")
      base = base.gsub(/[^A-Za-z0-9_-]+/, "_").sub(/\A[^A-Za-z]+/, "")
      base.empty? ? "message" : base
    end

    # xliff export FILE [--format ftl|mf2] [--source-locale L]
    # [--target-locale L] [--out FILE] [--json] — write an XLIFF 2.2
    # document (Core + the Plural, Gender, and Select module pgs:1.0)
    # from FTL (default) or MessageFormat 2 source. The XML goes to
    # standard output (or --out FILE); loss records and the summary go
    # to standard error. Exit 0 on success (losses are reported, not
    # failures), 1 when the source could not be exported, 2 on a usage
    # error or a missing file.
    def xliff(args, out:, err:)
      sub = args.first
      case sub
      when "export" then xliff_export(args.drop(1), out: out, err: err)
      when "import" then xliff_import(args.drop(1), out: out, err: err)
      else usage_error(err, "xliff needs a subcommand: export | import")
      end
    end

    def xliff_export(args, out:, err:)
      format = "ftl"
      source_locale = "en"
      target_locale = nil
      out_file = nil
      json = false
      files = []
      i = 0
      while i < args.length
        case args[i]
        when "--format"
          format = args[i + 1].to_s
          return usage_error(err, "--format must be ftl or mf2") unless %w[ftl mf2].include?(format)

          i += 2
        when "--source-locale"
          source_locale = args[i + 1].to_s
          i += 2
        when "--target-locale"
          target_locale = args[i + 1].to_s
          i += 2
        when "--out"
          out_file = args[i + 1]
          i += 2
        when "--json"
          json = true
          i += 1
        else
          return usage_error(err, "unknown option #{args[i]}") if args[i].start_with?("--")

          files << args[i]
          i += 1
        end
      end
      return usage_error(err, "xliff export needs exactly one FILE") unless files.length == 1

      file = files.first
      source = read_file(file, err)
      return 2 if source.nil?

      begin
        result = Rhoella::Xliff.export(source, format: format, source_language: source_locale,
                                               target_language: target_locale)
      rescue Rhoella::Xliff::Error, ArgumentError => e
        err.puts "#{file}: #{e.message}"
        err.puts "xliff export: 1 file(s), 0 loss(es), 1 error(s)"
        return 1
      end
      result.losses.each do |loss|
        err.puts "#{file}: #{loss.severity} [#{loss.category}]: #{loss.message}"
      end
      if json
        doc = {
          "files" => [{
            "path" => file, "format" => result.format.to_s, "id" => result.id, "text" => result.text,
            "losses" => result.losses.map do |loss|
              { "severity" => loss.severity.to_s, "category" => loss.category, "message" => loss.message }
            end
          }],
          "summary" => { "files" => 1, "errors" => 0, "losses" => result.losses.length }
        }
        out.puts JSON.pretty_generate(doc)
      elsif out_file
        File.write(out_file, result.text)
        err.puts "xliff export: wrote #{out_file}"
      else
        out.print(result.text)
      end
      err.puts "xliff export: 1 file(s), #{result.losses.length} loss(es), 0 error(s)"
      0
    end

    def xliff_import(args, out:, err:)
      format = "ftl"
      out_file = nil
      json = false
      source = false
      files = []
      i = 0
      while i < args.length
        case args[i]
        when "--format"
          format = args[i + 1].to_s
          return usage_error(err, "--format must be ftl or mf2") unless %w[ftl mf2].include?(format)

          i += 2
        when "--out"
          out_file = args[i + 1]
          i += 2
        when "--json"
          json = true
          i += 1
        when "--source"
          source = true
          i += 1
        else
          return usage_error(err, "unknown option #{args[i]}") if args[i].start_with?("--")

          files << args[i]
          i += 1
        end
      end
      return usage_error(err, "xliff import needs exactly one FILE") unless files.length == 1

      file = files.first
      xml = read_file(file, err)
      return 2 if xml.nil?

      begin
        result = Rhoella::Xliff.import(xml, format: format, translation: source ? :source : :target)
      rescue Rhoella::Xliff::Error, ArgumentError => e
        err.puts "#{file}: #{e.message}"
        err.puts "xliff import: 1 file(s), 0 loss(es), 1 error(s)"
        return 1
      end
      result.losses.each do |loss|
        err.puts "#{file}: #{loss.severity} [#{loss.category}]: #{loss.message}"
      end
      if json
        doc = {
          "files" => [{
            "path" => file, "format" => result.format.to_s, "id" => result.id, "text" => result.text,
            "losses" => result.losses.map do |loss|
              { "severity" => loss.severity.to_s, "category" => loss.category, "message" => loss.message }
            end
          }],
          "summary" => { "files" => 1, "errors" => 0, "losses" => result.losses.length }
        }
        out.puts JSON.pretty_generate(doc)
      elsif out_file
        File.write(out_file, result.text)
        err.puts "xliff import: wrote #{out_file}"
      else
        out.print(result.text)
      end
      err.puts "xliff import: 1 file(s), #{result.losses.length} loss(es), 0 error(s)"
      0
    end

    def cldr(args, out:, err:)
      sub = args.first
      path = args[1]
      case sub
      when "verify", "locales"
        if path && !File.file?(File.join(File.expand_path(path), "manifest.json"))
          err.puts "rhoella: #{path} carries no manifest.json - not a sealed package"
          return 1
        end
        Rhoella::Cldr.data_path = path if path
        begin
          if sub == "verify"
            Rhoella::Cldr.verify!
            out.puts "cldr: verified #{Rhoella::Cldr.locales.length} locales, " \
                     "release #{Rhoella::Cldr.release}"
          else
            out.puts Rhoella::Cldr.locales.join(" ")
          end
          0
        rescue Rhoella::CldrError => e
          err.puts "cldr: #{e.message}"
          1
        end
      else
        usage_error(err, "cldr needs a subcommand: verify | locales")
      end
    end

    # doctor — the engine/data diagnostics: Ruby and engine selection, the
    # native extension's load state (with the recorded load error when it did
    # not load), the resolved CLDR package directory and the seal check.
    def doctor(out:)
      native = Rhoella::Native
      out.puts "rhoella #{Rhoella::VERSION}"
      out.puts "ruby #{RUBY_VERSION} (#{RUBY_PLATFORM})"
      out.puts "engine: #{native.engine} (native extension: #{native.available? ? "loaded" : "not loaded"})"
      out.puts "native load error: #{native.load_error}" unless native.available? || native.load_error.nil?
      if (build = native.build_info)
        out.puts "native build: rustc #{build.rustc} (commit #{build.rustc_commit}, #{build.rustc_date}); " \
                 "target #{build.target}; profile #{build.profile}; core rhoella #{build.core}; " \
                 "magnus #{build.magnus}#{" (vendored)" if build.magnus_vendored}"
      end
      status = 0
      begin
        dir = Rhoella::Cldr.resolved_package_dir
      rescue Rhoella::CldrError => e
        out.puts "cldr package: #{e.message}"
        return 1
      end
      if dir
        out.puts "cldr package: #{dir}"
        begin
          Rhoella::Cldr.verify!
          out.puts "seal: verified (#{Rhoella::Cldr.release}, #{Rhoella::Cldr.locales.length} locales)"
        rescue Rhoella::CldrError => e
          out.puts "seal: FAILED — #{e.message}"
          status = 1
        end
      else
        out.puts "cldr package: none (install rhoella-cldr or set RHOELLA_CLDR_DATA)"
      end
      status
    end

    def read_file(file, err)
      File.read(file)
    rescue Errno::ENOENT
      err.puts "rhoella: no such file #{file}"
      nil
    end

    def usage_error(err, message)
      err.puts "rhoella: #{message}"
      err.puts USAGE
      2
    end
  end
end
