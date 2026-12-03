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
end
