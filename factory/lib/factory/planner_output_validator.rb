# frozen_string_literal: true

require_relative "output_validator"

module Factory
  # Plan: markdown sections first, then a JSON block with the status, QA mode, mocked boundaries and relevant files.
  class PlannerOutputValidator < OutputValidator
    STATUSES = %w[PROCEED STOP_NOT_REPRODUCIBLE STOP_NEEDS_CLARIFICATION].freeze
    QA_MODES = %w[none http ui].freeze
    REQUIRED_KEYS = %w[status reason relevant_files].freeze
    OPTIONAL_KEYS = %w[qa qa_reason mocked_boundaries].freeze
    REASON_ON_PROCEED = "reason must be \"\" on PROCEED"
    NO_RELEVANT_FILES = "relevant_files must not be empty on PROCEED"
    RELEVANT_FILES_ON_STOP = "relevant_files must be [] on a STOP"
    RELEVANT_FILES_NOT_PATHS = "relevant_files must be an array of non-empty strings"
    MOCKED_BOUNDARIES_NOT_NAMES = "mocked_boundaries must be an array of non-empty strings"
    QA_NONE_WITH_MOCKS = "qa must be http or ui when mocked_boundaries is not empty"

    private

    def extract_decision
      require_keys(@output, "output", required: REQUIRED_KEYS, optional: OPTIONAL_KEYS)
      require_one_of("status", status, STATUSES)
      validate_relevant_files
      proceeding? ? validate_proceed_fields : validate_stop_fields
      status
    end

    def validate_proceed_fields
      require_one_of("qa", @output["qa"], QA_MODES)
      require_text("qa_reason", @output["qa_reason"])
      validate_mocked_boundaries
      add_error(REASON_ON_PROCEED) unless reason == ""
      add_error(NO_RELEVANT_FILES) if relevant_files.empty?
    end

    def validate_stop_fields
      require_text("reason", reason)
      add_error(RELEVANT_FILES_ON_STOP) if relevant_files.any?
    end

    def validate_relevant_files
      add_error(RELEVANT_FILES_NOT_PATHS) unless relevant_files.all? { |path| present_text?(path) }
    end

    # Code that calls something mocked in specs (LLM, embeddings, PDF parsing) needs live QA.
    def validate_mocked_boundaries
      add_error(MOCKED_BOUNDARIES_NOT_NAMES) unless mocked_boundaries.all? { |name| present_text?(name) }
      add_error(QA_NONE_WITH_MOCKS) if @output["qa"] == "none" && mocked_boundaries.any?
    end

    def mocked_boundaries
      @mocked_boundaries ||= array_or_empty("mocked_boundaries", @output["mocked_boundaries"])
    end

    def relevant_files
      @relevant_files ||= array_or_empty("relevant_files", @output["relevant_files"])
    end

    def status = @output["status"]
    def reason = @output["reason"]
    def proceeding? = status == "PROCEED"
  end
end
