# frozen_string_literal: true

require_relative "../factory_helper"

RSpec.describe Factory::PlanReviewOutputValidator do
  subject(:result) { described_class.new(text).validate }

  let(:suggestion) { { severity: "suggestion", criterion: 6, problem: "A plain guard is simpler" } }
  let(:blocking) { { severity: "blocking", criterion: 3, problem: "DocumentsController is not covered" } }

  it_behaves_like "a review verdict"

  context "when an issue points to a criterion that does not exist" do
    let(:text) { JSON.generate(verdict: "APPROVED", issues: [ suggestion.merge(criterion: 9) ]) }
    let(:expected_error) { "issues[0].criterion must be an integer from 1 to 8" }

    it_behaves_like "an invalid output"
  end

  context "when an issue uses a location instead of a criterion" do
    let(:text) { JSON.generate(verdict: "APPROVED", issues: [ { severity: "suggestion", location: "a.rb:1", problem: "Simpler" } ]) }
    let(:expected_error) { "issues[0] is missing keys: criterion" }

    it_behaves_like "an invalid output"
  end
end
