# frozen_string_literal: true

# Expects `result` and `expected_error` to be defined by the including spec.
RSpec.shared_examples "an invalid output" do
  let(:invalid_decision) { "INVALID" }

  it "returns the INVALID decision" do
    expect(result).to have_attributes(decision: invalid_decision, valid?: false, proceed?: false)
  end

  it "explains what is wrong" do
    expect(result.errors).to include(a_string_including(expected_error))
  end
end
