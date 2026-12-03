# frozen_string_literal: true

require "json"
require "yaml"

module Factory
  # Base class for checking a subagent's output. Subclasses implement extract_decision;
  # any error recorded along the way makes the output INVALID (fail closed).
  class OutputValidator
    PROCEED_DECISIONS = %w[PROCEED APPROVED PASS].freeze
    INVALID_DECISION = "INVALID"
    UNPARSEABLE_OUTPUT = "unparseable output"
    CODE_FENCE = /\A```(?:json)?\n(.*)\n```\z/m

    Result = Data.define(:decision, :errors) do
      def valid? = errors.empty?
      def proceed? = valid? && PROCEED_DECISIONS.include?(decision)
    end

    def initialize(text)
      @text = text.to_s.strip
      @errors = []
    end

    def validate
      decision = extract_decision
      @errors.empty? ? Result.new(decision: decision, errors: []) : invalid_result(@errors)
    rescue JSON::ParserError, Psych::Exception => e
      invalid_result([ "#{UNPARSEABLE_OUTPUT}: #{e.message}" ])
    end

    private

    def extract_decision
      raise NotImplementedError, "#{self.class} must implement extract_decision"
    end

    def invalid_result(errors)
      Result.new(decision: INVALID_DECISION, errors: errors)
    end

    def parse_json_object
      output = JSON.parse(without_code_fence)
      output if require_object("output", output)
    end

    # Models often wrap JSON in a ``` fence; that is transport, not content.
    def without_code_fence
      fenced = CODE_FENCE.match(@text)
      fenced ? fenced[1] : @text
    end

    # Every required key must be present, and nothing outside required + optional.
    def require_keys(hash, label, required:, optional: [])
      missing = required - hash.keys
      unknown = hash.keys - required - optional
      add_error("#{label} is missing keys: #{missing.join(', ')}") if missing.any?
      add_error("#{label} has unknown keys: #{unknown.join(', ')}") if unknown.any?
    end

    def require_object(label, value)
      return true if value.is_a?(Hash)

      add_error("#{label} must be an object")
      false
    end

    def require_one_of(label, value, allowed)
      return if allowed.include?(value)

      add_error("#{label} must be one of #{allowed.join(', ')}, got #{value.inspect}")
    end

    def require_text(label, value)
      add_error("#{label} must be a non-empty string") unless present_text?(value)
    end

    def require_text_list(label, value)
      add_error("#{label} must be an array of strings") unless value.is_a?(Array) && value.all?(String)
    end

    # Returns the array, or [] after recording an error, so callers can keep iterating.
    def array_or_empty(label, value)
      return value if value.is_a?(Array)

      add_error("#{label} must be an array")
      []
    end

    # Yields each item with a label like "issues[0]" for error messages.
    def each_with_label(name, items)
      items.each_with_index { |item, index| yield item, "#{name}[#{index}]" }
    end

    def present_text?(value)
      value.is_a?(String) && !value.strip.empty?
    end

    # Returns nil so callers can write `return add_error(...)`.
    def add_error(message)
      @errors << message
      nil
    end
  end
end
