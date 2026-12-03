# frozen_string_literal: true

require_relative "../factory_helper"

RSpec.describe Factory::ReviewOutputValidator do
  subject(:result) { described_class.new(text).validate }

  let(:suggestion) { { severity: "suggestion", location: "spec/requests/users_spec.rb:72", problem: "Inline value" } }
  let(:blocking) { { severity: "blocking", location: "app/controllers/users_controller.rb:48", problem: "No 404 test" } }

  it_behaves_like "a review verdict"

  context "when an issue has no location" do
    let(:text) { JSON.generate(verdict: "APPROVED", issues: [ suggestion.merge(location: "") ]) }
    let(:expected_error) { "issues[0].location must be a non-empty string" }

    it_behaves_like "an invalid output"
  end

  context "when an issue uses a criterion instead of a location" do
    let(:text) { JSON.generate(verdict: "APPROVED", issues: [ { severity: "suggestion", criterion: 6, problem: "Simpler" } ]) }
    let(:expected_error) { "issues[0] is missing keys: location" }

    it_behaves_like "an invalid output"
  end
end
