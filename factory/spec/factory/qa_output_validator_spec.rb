# frozen_string_literal: true

require_relative "../factory_helper"

RSpec.describe Factory::QaOutputValidator do
  subject(:result) { described_class.new(text, mode: mode).validate }

  let(:mode) { nil }
  let(:qa_result) { "PASS" }
  let(:passing_check) { { id: "C1", name: "GET /users/B as A", passed: true, expected: "404", actual: "404" } }
  let(:failing_check) { { id: "C2", name: "DELETE /users/B as A", passed: false, expected: "404", actual: "302" } }
  let(:checks) { [ passing_check ] }
  let(:output) { { result: qa_result, checks: checks } }
  let(:text) { agent_output(output) }

  it_behaves_like "an output read from its last JSON block"

  context "when every check passed" do
    it "proceeds" do
      expect(result).to have_attributes(decision: "PASS", valid?: true, proceed?: true)
    end
  end

  context "when it fails with a failing check" do
    let(:qa_result) { "FAIL" }
    let(:checks) { [ passing_check, failing_check ] }

    it "is valid but does not proceed" do
      expect(result).to have_attributes(decision: "FAIL", valid?: true, proceed?: false)
    end
  end

  describe "consistency between result and checks" do
    context "when it passes but a check failed" do
      let(:checks) { [ passing_check, failing_check ] }
      let(:expected_error) { "result is PASS but some checks failed" }

      it_behaves_like "an invalid output"
    end

    context "when it fails but every check passed" do
      let(:qa_result) { "FAIL" }
      let(:expected_error) { "result is FAIL but every check passed" }

      it_behaves_like "an invalid output"
    end
  end

  describe "allowed values" do
    context "when the result is unknown" do
      let(:qa_result) { "OK" }
      let(:expected_error) { "result must be one of PASS, FAIL" }

      it_behaves_like "an invalid output"
    end

    context "when passed is not a boolean" do
      let(:checks) { [ passing_check.merge(passed: "yes") ] }
      let(:expected_error) { "checks[0].passed must be true or false" }

      it_behaves_like "an invalid output"
    end

    context "when a check id does not start with C" do
      let(:checks) { [ passing_check.merge(id: "I1") ] }
      let(:expected_error) { "checks[0].id must look like C1" }

      it_behaves_like "an invalid output"
    end
  end

  describe "required fields" do
    context "when there are no checks" do
      let(:checks) { [] }
      let(:expected_error) { "checks must not be empty" }

      it_behaves_like "an invalid output"
    end

    context "when a check has no name" do
      let(:checks) { [ passing_check.except(:name) ] }
      let(:expected_error) { "checks[0] is missing keys: name" }

      it_behaves_like "an invalid output"
    end

    context "when a check has an empty actual value" do
      let(:checks) { [ passing_check.merge(actual: " ") ] }
      let(:expected_error) { "checks[0].actual must be a non-empty string" }

      it_behaves_like "an invalid output"
    end
  end

  describe "QA mode" do
    let(:ui_check) { { id: "C2", name: "ui: alert shown on page", passed: true, expected: "visible", actual: "visible" } }

    context "when mode is ui and it passes without any ui: check" do
      let(:mode) { "ui" }
      let(:expected_error) { "ui mode requires at least one check starting with 'ui:'" }

      it_behaves_like "an invalid output"
    end

    context "when mode is ui and it passes with a ui: check" do
      let(:mode) { "ui" }
      let(:checks) { [ passing_check, ui_check ] }

      it "proceeds" do
        expect(result).to have_attributes(decision: "PASS", valid?: true, proceed?: true)
      end
    end

    context "when mode is ui and it fails before reaching UI checks" do
      let(:mode) { "ui" }
      let(:qa_result) { "FAIL" }
      let(:checks) { [ failing_check ] }

      it "is valid but does not proceed" do
        expect(result).to have_attributes(decision: "FAIL", valid?: true, proceed?: false)
      end
    end

    context "when mode is http and it passes with only http checks" do
      let(:mode) { "http" }

      it "proceeds" do
        expect(result).to have_attributes(decision: "PASS", valid?: true, proceed?: true)
      end
    end
  end
end
