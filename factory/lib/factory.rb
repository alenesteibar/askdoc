# frozen_string_literal: true

require_relative "factory/output_validator"
require_relative "factory/planner_output_validator"
require_relative "factory/review_output_validator"
require_relative "factory/qa_output_validator"
require_relative "factory/pr_body_builder"
require_relative "factory/protected_paths_checker"

module Factory
  # Maps the kind the orchestrator passes on the command line to its validator.
  # Plan reviews and code reviews share the same JSON block.
  OUTPUT_VALIDATORS = {
    "planner" => PlannerOutputValidator,
    "plan_review" => ReviewOutputValidator,
    "review" => ReviewOutputValidator,
    "qa" => QaOutputValidator
  }.freeze

  # Strips uniform leading spaces (e.g. 2-space subagent harness indentation).
  def self.dedent(text)
    lines = text.to_s.lines
    indent = lines.filter_map { |line| line[/\A +/].to_s.length unless line.strip.empty? }.min || 0
    return text.to_s if indent.zero?

    lines.map { |line| line.sub(/\A {0,#{indent}}/, "") }.join
  end
end
