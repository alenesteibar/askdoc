# frozen_string_literal: true

require_relative "factory/output_validator"
require_relative "factory/planner_output_validator"
require_relative "factory/review_output_validator"
require_relative "factory/plan_review_output_validator"
require_relative "factory/qa_output_validator"

module Factory
  # Maps the kind the orchestrator passes on the command line to its validator.
  OUTPUT_VALIDATORS = {
    "planner" => PlannerOutputValidator,
    "plan_review" => PlanReviewOutputValidator,
    "review" => ReviewOutputValidator,
    "qa" => QaOutputValidator
  }.freeze
end
