# frozen_string_literal: true

module Rhoella
  # A locale-data record: the structured value a locale-data call returns
  # (a JSON object of the sealed package), readable as attributes —
  # `record.first_day`, nested records and arrays of records too —
  # instead of hash key access. A Hash subclass, so `record["first_day"]`,
  # `dig`, `keys` and `to_json` keep working, and a sealed record is
  # frozen.
  #
  # Keys that collide with the record's own Hash methods (`default`,
  # `keys`, `length`, `min`, `max`, `dig`, ...) stay reachable through
  # `[]` and `fetch`.
  class Record < Hash
    def initialize(hash = {})
      super()
      hash.each { |key, value| store(key, Record.wrap(value)) }
      freeze if hash.frozen?
    end

    def method_missing(name, *args)
      if args.empty?
        key = name.to_s
        return self[key] if key?(key)
      end
      super
    end

    def respond_to_missing?(name, include_private = false)
      key?(name.to_s) || super
    end

    def self.wrap(value)
      case value
      when Record then value
      when Hash then new(value)
      when Array
        return value unless value.any? { |item| item.is_a?(Hash) || item.is_a?(Record) }

        wrapped = value.map { |item| wrap(item) }
        wrapped.freeze if value.frozen?
        wrapped
      else value
      end
    end
  end
end
