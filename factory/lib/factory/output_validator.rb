# frozen_string_literal: true

require "json"

module Factory
  # Base class for checking a subagent's output. Agents analyse in markdown first and end with
  # exactly one ```json block; only that last block is read. Subclasses implement extract_decision;
  # any error recorded along the way makes the output INVALID (fail closed).
  class OutputValidator
    PROCEED_DECISIONS = %w[PROCEED APPROVED PASS].freeze
    INVALID_DECISION = "INVALID"
    JSON_FENCE_OPENING = "```json\n"
    JSON_BLOCK = /\A```json\n(.*?)\n```\z/m
    MISSING_JSON_BLOCK = "output must end with a ```json block"
    TEXT_AFTER_JSON_BLOCK = "the ```json block must be the last thing in the output"
    UNPARSEABLE_OUTPUT = "unparseable JSON block"

    Result = Data.define(:decision, :errors, :output) do
      def valid? = errors.empty?
      def proceed? = valid? && PROCEED_DECISIONS.include?(decision)
    end

    def initialize(text)
      @text = dedent(text.to_s).strip
      @errors = []
    end

    def validate
      @output = parse_json_block
      decision = extract_decision if @output
      @errors.empty? ? Result.new(decision: decision, errors: [], output: @output) : invalid_result(@errors)
    rescue JSON::ParserError => e
      invalid_result([ "#{UNPARSEABLE_OUTPUT}: #{e.message}" ])
    end

    private

    def extract_decision
      raise NotImplementedError, "#{self.class} must implement extract_decision"
    end

    def invalid_result(errors)
      Result.new(decision: INVALID_DECISION, errors: errors, output: nil)
    end

    def parse_json_block
      block = last_json_block or return
      output = JSON.parse(block)
      output if require_object("output", output)
    end

    # Strips uniform leading spaces (e.g. 2-space subagent harness indentation).
    def dedent(text)
      lines = text.lines
      indent = lines.filter_map { |line| line[/\A +/].to_s.length unless line.strip.empty? }.min || 0
      return text if indent.zero?

      lines.map { |line| line.sub(/\A {0,#{indent}}/, "") }.join
    end

    # The text from the last ```json fence onwards must be that block and nothing else.
    def last_json_block
      start = @text.rindex(JSON_FENCE_OPENING)
      return add_error(MISSING_JSON_BLOCK) unless start

      block = JSON_BLOCK.match(@text[start..])
      block ? block[1] : add_error(TEXT_AFTER_JSON_BLOCK)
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

    def require_boolean(label, value)
      add_error("#{label} must be true or false") unless [ true, false ].include?(value)
    end

    # Ids look like "I1" or "C2": a fixed prefix followed by a number.
    def require_id(label, value, prefix)
      add_error("#{label} must look like #{prefix}1, got #{value.inspect}") unless value.is_a?(String) && value.match?(/\A#{prefix}\d+\z/)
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
