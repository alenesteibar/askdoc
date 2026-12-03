# frozen_string_literal: true

require_relative "../factory_helper"

# Used for both the plan-reviewer (kind plan_review) and the code reviewer (kind review).
RSpec.describe Factory::ReviewOutputValidator do
  subject(:result) { described_class.new(text).validate }

  let(:suggestion) { { id: "I2", severity: "suggestion", location: "spec/requests/users_spec.rb:72", problem: "Inline value" } }
  let(:blocking) { { id: "I1", severity: "blocking", location: "app/controllers/users_controller.rb:48", problem: "No 404 test" } }
  let(:verdict) { "APPROVED" }
  let(:issues) { [ suggestion ] }
  let(:output) { { verdict: verdict, issues: issues } }
  let(:text) { agent_output(output) }

  it_behaves_like "an output read from its last JSON block"

  context "when it approves with only suggestions" do
    it "proceeds" do
      expect(result).to have_attributes(decision: "APPROVED", valid?: true, proceed?: true)
    end
  end

  context "when it approves with no issues" do
    let(:issues) { [] }

    it "proceeds" do
      expect(result).to have_attributes(decision: "APPROVED", proceed?: true)
    end
  end

  context "when it requests changes with a blocking issue" do
    let(:verdict) { "CHANGES_REQUESTED" }
    let(:issues) { [ blocking, suggestion ] }

    it "is valid but does not proceed" do
      expect(result).to have_attributes(decision: "CHANGES_REQUESTED", valid?: true, proceed?: false)
    end
  end

  context "when a plan-review issue points to a criterion" do
    let(:issues) { [ suggestion.merge(location: "criterion 6") ] }

    it "proceeds" do
      expect(result).to have_attributes(decision: "APPROVED", proceed?: true)
    end
  end

  describe "consistency between verdict and issues" do
    context "when it approves but has a blocking issue" do
      let(:issues) { [ blocking ] }
      let(:expected_error) { "verdict is APPROVED but there are blocking issues" }

      it_behaves_like "an invalid output"
    end

    context "when it requests changes without blocking issues" do
      let(:verdict) { "CHANGES_REQUESTED" }
      let(:expected_error) { "verdict is CHANGES_REQUESTED but there are no blocking issues" }

      it_behaves_like "an invalid output"
    end
  end

  describe "allowed values" do
    context "when the verdict is unknown" do
      let(:verdict) { "LGTM" }
      let(:expected_error) { "verdict must be one of APPROVED, CHANGES_REQUESTED" }

      it_behaves_like "an invalid output"
    end

    context "when an issue has an unknown severity" do
      let(:issues) { [ suggestion.merge(severity: "nit") ] }
      let(:expected_error) { "issues[0].severity must be one of blocking, suggestion" }

      it_behaves_like "an invalid output"
    end

    context "when an issue id does not start with I" do
      let(:issues) { [ suggestion.merge(id: "C1") ] }
      let(:expected_error) { "issues[0].id must look like I1" }

      it_behaves_like "an invalid output"
    end
  end

  describe "required fields" do
    context "when an issue has no id" do
      let(:issues) { [ suggestion.except(:id) ] }
      let(:expected_error) { "issues[0] is missing keys: id" }

      it_behaves_like "an invalid output"
    end

    context "when an issue has an empty location" do
      let(:issues) { [ suggestion.merge(location: "") ] }
      let(:expected_error) { "issues[0].location must be a non-empty string" }

      it_behaves_like "an invalid output"
    end

    context "when an issue has no problem" do
      let(:issues) { [ suggestion.merge(problem: "") ] }
      let(:expected_error) { "issues[0].problem must be a non-empty string" }

      it_behaves_like "an invalid output"
    end

    context "when issues is not an array" do
      let(:issues) { "none" }
      let(:expected_error) { "issues must be an array" }

      it_behaves_like "an invalid output"
    end
  end
end
