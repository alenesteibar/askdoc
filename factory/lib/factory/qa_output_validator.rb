# frozen_string_literal: true

require_relative "output_validator"

module Factory
  # Live QA: a result plus the checks that were run against localhost.
  class QaOutputValidator < OutputValidator
    RESULTS = %w[PASS FAIL].freeze
    TEXT_LIST_KEYS = %w[uncovered_by_notes screenshots].freeze
    REQUIRED_KEYS = (%w[result checks] + TEXT_LIST_KEYS).freeze
    CHECK_TEXT_KEYS = %w[action expected actual].freeze
    CHECK_KEYS = (CHECK_TEXT_KEYS + %w[passed]).freeze
    NO_CHECKS = "checks must not be empty"
    PASS_WITH_FAILED_CHECKS = "result is PASS but some checks failed"
    FAIL_WITHOUT_FAILED_CHECKS = "result is FAIL but every check passed"

    private

    def extract_decision
      @output = parse_json_object or return
      require_keys(@output, "output", required: REQUIRED_KEYS)
      require_one_of("result", result, RESULTS)
      validate_checks
      TEXT_LIST_KEYS.each { |key| require_text_list(key, @output[key]) }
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
      CHECK_TEXT_KEYS.each { |key| require_text("#{label}.#{key}", check[key]) }
      require_boolean("#{label}.passed", check["passed"])
    end

    def validate_result_matches_checks
      add_error(PASS_WITH_FAILED_CHECKS) if result == "PASS" && !all_checks_passed?
      add_error(FAIL_WITHOUT_FAILED_CHECKS) if result == "FAIL" && all_checks_passed?
    end

    def require_boolean(label, value)
      add_error("#{label} must be true or false") unless [ true, false ].include?(value)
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
