# frozen_string_literal: true

require_relative "output_validator"

module Factory
  # Plan = YAML frontmatter (status, qa, reason) followed by the markdown plan.
  class PlannerOutputValidator < OutputValidator
    STATUSES = %w[PROCEED STOP_NOT_REPRODUCIBLE STOP_NEEDS_CLARIFICATION].freeze
    QA_MODES = %w[none http ui].freeze
    REQUIRED_KEYS = %w[status].freeze
    OPTIONAL_KEYS = %w[qa reason].freeze
    FRONTMATTER = /\A---\n(.*?)\n---(?:\n(.*))?\z/m
    MISSING_FRONTMATTER = "plan must start with a --- frontmatter block"
    FRONTMATTER_NOT_A_MAPPING = "frontmatter must be a mapping"
    EMPTY_PLAN_BODY = "plan body is empty"

    private

    def extract_decision
      return add_error(MISSING_FRONTMATTER) unless plan_parts
      return add_error(FRONTMATTER_NOT_A_MAPPING) unless frontmatter.is_a?(Hash)

      require_keys(frontmatter, "frontmatter", required: REQUIRED_KEYS, optional: OPTIONAL_KEYS)
      require_one_of("status", status, STATUSES)
      proceeding? ? validate_proceed_fields : validate_stop_fields
      status
    end

    def validate_proceed_fields
      require_one_of("qa", frontmatter["qa"], QA_MODES)
      add_error(EMPTY_PLAN_BODY) if plan_body.strip.empty?
    end

    def validate_stop_fields
      require_text("reason", frontmatter["reason"])
    end

    def plan_parts
      @plan_parts ||= FRONTMATTER.match(@text)
    end

    def frontmatter
      @frontmatter ||= YAML.safe_load(plan_parts[1])
    end

    def plan_body = plan_parts[2].to_s
    def status = frontmatter["status"]
    def proceeding? = status == "PROCEED"
  end
end
