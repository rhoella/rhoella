# frozen_string_literal: true

# Deterministic pretty JSON across the json gem's versions. Newer json
# (Ruby 3.4+) renders empty objects/arrays inline ("{}", "[]") while older
# releases break them onto two lines; the committed oracle files use the
# inline form, and the multi-Ruby CI requires a byte-identical regeneration.
require "json"

module StableJson
  module_function

  def pretty(value, depth = 0)
    pad = "  " * depth
    inner = "  " * (depth + 1)
    case value
    when Hash
      return "{}" if value.empty?

      body = value.map do |key, item|
        "#{inner}#{JSON.generate(key.to_s)}: #{pretty(item, depth + 1)}"
      end.join(",\n")
      "{\n#{body}\n#{pad}}"
    when Array
      return "[]" if value.empty?

      body = value.map { |item| "#{inner}#{pretty(item, depth + 1)}" }.join(",\n")
      "[\n#{body}\n#{pad}]"
    else
      JSON.generate(value)
    end
  end
end
