# frozen_string_literal: true

require "rails_helper"

RSpec.describe Conversation, type: :model do
  subject(:conversation) { build(:conversation) }

  it { is_expected.to be_valid }

  describe "#user" do
    context "when absent" do
      subject(:conversation) { build(:conversation, user: nil) }

      let(:expected_error) { "must exist" }

      it "includes a blank error" do
        conversation.valid?
        expect(conversation.errors[:user]).to include(expected_error)
      end
    end
  end
end
