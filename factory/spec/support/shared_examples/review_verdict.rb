# frozen_string_literal: true

# Shared by both review validators. Expects `result`, `suggestion` and `blocking` to be defined.
RSpec.shared_examples "a review verdict" do
  let(:verdict) { "APPROVED" }
  let(:issues) { [ suggestion ] }
  let(:output) { { verdict: verdict, issues: issues } }
  let(:text) { JSON.generate(output) }

  context "when it approves with only suggestions" do
    it "proceeds" do
      expect(result).to have_attributes(decision: "APPROVED", valid?: true, proceed?: true)
    end
  end

  context "when it requests changes with a blocking issue" do
    let(:verdict) { "CHANGES_REQUESTED" }
    let(:issues) { [ blocking, suggestion ] }

    it "is valid but does not proceed" do
      expect(result).to have_attributes(decision: "CHANGES_REQUESTED", valid?: true, proceed?: false)
    end
  end

  context "when the JSON is wrapped in a code fence" do
    let(:text) { "```json\n#{JSON.generate(output)}\n```" }

    it "proceeds" do
      expect(result).to have_attributes(decision: "APPROVED", proceed?: true)
    end
  end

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

  context "when the verdict is unknown" do
    let(:verdict) { "LGTM" }
    let(:expected_error) { "verdict must be one of" }

    it_behaves_like "an invalid output"
  end

  context "when an issue has an unknown severity" do
    let(:issues) { [ suggestion.merge(severity: "nit") ] }
    let(:expected_error) { "issues[0].severity must be one of" }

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

  context "when the output has an unknown key" do
    let(:output) { { verdict: verdict, issues: issues, merge: true } }
    let(:expected_error) { "output has unknown keys: merge" }

    it_behaves_like "an invalid output"
  end

  context "when the output is free text" do
    let(:text) { "VERDICT: APPROVED\n1. [suggestion] looks fine" }
    let(:expected_error) { "unparseable output" }

    it_behaves_like "an invalid output"
  end

  context "when the output is a JSON array" do
    let(:text) { "[]" }
    let(:expected_error) { "output must be an object" }

    it_behaves_like "an invalid output"
  end
end
