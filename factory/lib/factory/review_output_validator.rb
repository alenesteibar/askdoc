# frozen_string_literal: true

require_relative "output_validator"

module Factory
  # Code review: a verdict plus issues that each reference a file:line location.
  class ReviewOutputValidator < OutputValidator
    VERDICTS = %w[APPROVED CHANGES_REQUESTED].freeze
    SEVERITIES = %w[blocking suggestion].freeze
    REQUIRED_KEYS = %w[verdict issues].freeze
    APPROVED_WITH_BLOCKING = "verdict is APPROVED but there are blocking issues"
    CHANGES_WITHOUT_BLOCKING = "verdict is CHANGES_REQUESTED but there are no blocking issues"

    private

    def extract_decision
      @output = parse_json_object or return
      require_keys(@output, "output", required: REQUIRED_KEYS)
      require_one_of("verdict", verdict, VERDICTS)
      each_with_label("issues", issues) { |issue, label| validate_issue(issue, label) }
      validate_verdict_matches_issues
      verdict
    end

    def validate_issue(issue, label)
      return unless require_object(label, issue)

      require_keys(issue, label, required: [ "severity", reference_key, "problem" ])
      require_one_of("#{label}.severity", issue["severity"], SEVERITIES)
      require_text("#{label}.problem", issue["problem"])
      require_reference("#{label}.#{reference_key}", issue[reference_key])
    end

    def validate_verdict_matches_issues
      add_error(APPROVED_WITH_BLOCKING) if verdict == "APPROVED" && blocking_issues?
      add_error(CHANGES_WITHOUT_BLOCKING) if verdict == "CHANGES_REQUESTED" && !blocking_issues?
    end

    # Where an issue points to. PlanReviewOutputValidator overrides both methods.
    def reference_key = "location"

    def require_reference(label, value)
      require_text(label, value)
    end

    def verdict = @output["verdict"]

    def issues
      @issues ||= array_or_empty("issues", @output["issues"])
    end

    def blocking_issues?
      issues.any? { |issue| issue.is_a?(Hash) && issue["severity"] == "blocking" }
    end
  end
end
