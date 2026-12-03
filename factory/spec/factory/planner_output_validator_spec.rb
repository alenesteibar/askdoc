# frozen_string_literal: true

require_relative "../factory_helper"

RSpec.describe Factory::PlannerOutputValidator do
  subject(:result) { described_class.new(text).validate }

  let(:frontmatter) { "status: PROCEED\nqa: http" }
  let(:body) { "## Problem\napp/controllers/users_controller.rb:12 - no ownership check" }
  let(:text) { "---\n#{frontmatter}\n---\n#{body}\n" }

  context "when the plan proceeds with a QA mode and a body" do
    it "proceeds" do
      expect(result).to have_attributes(decision: "PROCEED", valid?: true, proceed?: true)
    end
  end

  context "when the planner stops with a reason" do
    let(:frontmatter) { "status: STOP_NOT_REPRODUCIBLE\nreason: Already fixed in #219" }
    let(:body) { "" }

    it "is valid but does not proceed" do
      expect(result).to have_attributes(decision: "STOP_NOT_REPRODUCIBLE", valid?: true, proceed?: false)
    end
  end

  context "when the planner stops without a reason" do
    let(:frontmatter) { "status: STOP_NEEDS_CLARIFICATION" }
    let(:expected_error) { "reason must be a non-empty string" }

    it_behaves_like "an invalid output"
  end

  context "when the frontmatter is missing" do
    let(:text) { "STATUS: PROCEED\n#{body}" }
    let(:expected_error) { "plan must start with a --- frontmatter block" }

    it_behaves_like "an invalid output"
  end

  context "when the status is unknown" do
    let(:frontmatter) { "status: APPROVED\nqa: http" }
    let(:expected_error) { "status must be one of" }

    it_behaves_like "an invalid output"
  end

  context "when the QA mode is missing" do
    let(:frontmatter) { "status: PROCEED" }
    let(:expected_error) { "qa must be one of" }

    it_behaves_like "an invalid output"
  end

  context "when the plan body is empty" do
    let(:body) { "  " }
    let(:expected_error) { "plan body is empty" }

    it_behaves_like "an invalid output"
  end

  context "when the frontmatter has an unknown key" do
    let(:frontmatter) { "status: PROCEED\nqa: http\nmerge: true" }
    let(:expected_error) { "frontmatter has unknown keys: merge" }

    it_behaves_like "an invalid output"
  end

  context "when the frontmatter is not a mapping" do
    let(:frontmatter) { "- PROCEED" }
    let(:expected_error) { "frontmatter must be a mapping" }

    it_behaves_like "an invalid output"
  end

  context "when the frontmatter is not valid YAML" do
    let(:frontmatter) { "status: [PROCEED" }
    let(:expected_error) { "unparseable output" }

    it_behaves_like "an invalid output"
  end
end
