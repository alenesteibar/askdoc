# frozen_string_literal: true

require_relative "../factory_helper"

RSpec.describe Factory::PlannerOutputValidator do
  subject(:result) { described_class.new(text).validate }

  let(:proceed_output) do
    {
      status: "PROCEED",
      reason: "",
      qa: "http",
      qa_reason: "Ownership check in a controller; the full request stack matters.",
      relevant_files: [ "app/controllers/users_controller.rb", "spec/requests/users_spec.rb" ]
    }
  end
  let(:stop_output) { { status: "STOP_NOT_REPRODUCIBLE", reason: "Already fixed in #219", relevant_files: [] } }
  let(:output) { proceed_output }
  let(:text) { agent_output(output) }

  it_behaves_like "an output read from its last JSON block"

  context "when the plan proceeds with every field" do
    it "proceeds" do
      expect(result).to have_attributes(decision: "PROCEED", valid?: true, proceed?: true)
    end
  end

  context "when the planner stops with a reason" do
    let(:output) { stop_output }

    it "is valid but does not proceed" do
      expect(result).to have_attributes(decision: "STOP_NOT_REPRODUCIBLE", valid?: true, proceed?: false)
    end
  end

  describe "required fields on PROCEED" do
    context "when qa is missing" do
      let(:output) { proceed_output.except(:qa) }
      let(:expected_error) { "qa must be one of none, http, ui, got nil" }

      it_behaves_like "an invalid output"
    end

    context "when qa_reason is missing" do
      let(:output) { proceed_output.except(:qa_reason) }
      let(:expected_error) { "qa_reason must be a non-empty string" }

      it_behaves_like "an invalid output"
    end

    context "when reason is missing" do
      let(:output) { proceed_output.except(:reason) }
      let(:expected_error) { "output is missing keys: reason" }

      it_behaves_like "an invalid output"
    end

    context "when reason is not empty" do
      let(:output) { proceed_output.merge(reason: "Looks easy") }
      let(:expected_error) { "reason must be \"\" on PROCEED" }

      it_behaves_like "an invalid output"
    end

    context "when relevant_files is empty" do
      let(:output) { proceed_output.merge(relevant_files: []) }
      let(:expected_error) { "relevant_files must not be empty on PROCEED" }

      it_behaves_like "an invalid output"
    end
  end

  describe "required fields on a STOP" do
    context "when reason is empty" do
      let(:output) { stop_output.merge(status: "STOP_NEEDS_CLARIFICATION", reason: "") }
      let(:expected_error) { "reason must be a non-empty string" }

      it_behaves_like "an invalid output"
    end

    context "when reason is missing" do
      let(:output) { stop_output.except(:reason) }
      let(:expected_error) { "output is missing keys: reason" }

      it_behaves_like "an invalid output"
    end

    context "when relevant_files is not empty" do
      let(:output) { stop_output.merge(relevant_files: [ "app/models/user.rb" ]) }
      let(:expected_error) { "relevant_files must be [] on a STOP" }

      it_behaves_like "an invalid output"
    end
  end

  describe "allowed values" do
    context "when the status is unknown" do
      let(:output) { proceed_output.merge(status: "APPROVED") }
      let(:expected_error) { "status must be one of PROCEED, STOP_NOT_REPRODUCIBLE, STOP_NEEDS_CLARIFICATION" }

      it_behaves_like "an invalid output"
    end

    context "when the QA mode is unknown" do
      let(:output) { proceed_output.merge(qa: "manual") }
      let(:expected_error) { "qa must be one of none, http, ui, got \"manual\"" }

      it_behaves_like "an invalid output"
    end

    context "when relevant_files is not a list of paths" do
      let(:output) { proceed_output.merge(relevant_files: [ "app/models/user.rb", "" ]) }
      let(:expected_error) { "relevant_files must be an array of non-empty strings" }

      it_behaves_like "an invalid output"
    end
  end
end
