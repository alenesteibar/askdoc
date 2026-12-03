# frozen_string_literal: true

require_relative "output_validator"

module Factory
  # Live QA: a result plus the checks that were run against localhost.
  class QaOutputValidator < OutputValidator
    RESULTS = %w[PASS FAIL].freeze
    REQUIRED_KEYS = %w[result checks].freeze
    CHECK_TEXT_KEYS = %w[name expected actual].freeze
    CHECK_KEYS = (%w[id passed] + CHECK_TEXT_KEYS).freeze
    CHECK_ID_PREFIX = "C"
    NO_CHECKS = "checks must not be empty"
    PASS_WITH_FAILED_CHECKS = "result is PASS but some checks failed"
    FAIL_WITHOUT_FAILED_CHECKS = "result is FAIL but every check passed"

    private

    def extract_decision
      require_keys(@output, "output", required: REQUIRED_KEYS)
      require_one_of("result", result, RESULTS)
      validate_checks
      validate_result_matches_checks
      result
    end

    def validate_checks
      add_error(NO_CHECKS) if checks.empty?
      each_with_label("checks", checks) { |check, label| validate_check(check, label) }
    end

    def validate_check(check, label)
      return unless require_object(label, check)

      require_keys(check, label, required: CHECK_KEYS)
      require_id("#{label}.id", check["id"], CHECK_ID_PREFIX)
      CHECK_TEXT_KEYS.each { |key| require_text("#{label}.#{key}", check[key]) }
      require_boolean("#{label}.passed", check["passed"])
    end

    def validate_result_matches_checks
      add_error(PASS_WITH_FAILED_CHECKS) if result == "PASS" && !all_checks_passed?
      add_error(FAIL_WITHOUT_FAILED_CHECKS) if result == "FAIL" && all_checks_passed?
    end

    def result = @output["result"]

    def checks
      @checks ||= array_or_empty("checks", @output["checks"])
    end

    def all_checks_passed?
      checks.all? { |check| check.is_a?(Hash) && check["passed"] == true }
    end
  end
end
