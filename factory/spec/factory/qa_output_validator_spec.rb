# frozen_string_literal: true

require_relative "../factory_helper"

RSpec.describe Factory::QaOutputValidator do
  subject(:result) { described_class.new(text).validate }

  let(:qa_result) { "PASS" }
  let(:passing_check) { { action: "GET /users/B as A", expected: "404", actual: "404", passed: true } }
  let(:failing_check) { { action: "DELETE /users/B as A", expected: "404", actual: "302", passed: false } }
  let(:checks) { [ passing_check ] }
  let(:output) { { result: qa_result, checks: checks, uncovered_by_notes: [], screenshots: [] } }
  let(:text) { JSON.generate(output) }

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

  context "when there are no checks" do
    let(:checks) { [] }
    let(:expected_error) { "checks must not be empty" }

    it_behaves_like "an invalid output"
  end

  context "when passed is not a boolean" do
    let(:checks) { [ passing_check.merge(passed: "yes") ] }
    let(:expected_error) { "checks[0].passed must be true or false" }

    it_behaves_like "an invalid output"
  end

  context "when screenshots is missing" do
    let(:output) { { result: qa_result, checks: checks, uncovered_by_notes: [] } }
    let(:expected_error) { "output is missing keys: screenshots" }

    it_behaves_like "an invalid output"
  end

  context "when screenshots is not a list of strings" do
    let(:output) { { result: qa_result, checks: checks, uncovered_by_notes: [], screenshots: [ 1 ] } }
    let(:expected_error) { "screenshots must be an array of strings" }

    it_behaves_like "an invalid output"
  end
end
