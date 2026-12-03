# frozen_string_literal: true

require_relative "review_output_validator"

module Factory
  # Same rules as a code review, but issues reference a plan-reviewer criterion (1-8).
  class PlanReviewOutputValidator < ReviewOutputValidator
    CRITERIA = (1..8)

    private

    def reference_key = "criterion"

    def require_reference(label, value)
      return if CRITERIA.include?(value)

      add_error("#{label} must be an integer from #{CRITERIA.min} to #{CRITERIA.max}")
    end
  end
end
