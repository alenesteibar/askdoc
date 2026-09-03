# frozen_string_literal: true

require "rails_helper"

RSpec.describe Message, type: :model do
  subject(:message) { build(:message) }

  it { is_expected.to be_valid }

  describe "#role" do
    subject(:message) { build(:message, role: role) }

    let(:role) { "user" }

    context "when absent" do
      let(:role) { nil }
      let(:expected_error) { "is not included in the list" }

      it "includes an inclusion error" do
        message.valid?
        expect(message.errors[:role]).to include(expected_error)
      end
    end

    context "when set to an invalid value" do
      let(:role) { "invalid" }
      let(:expected_error) { "is not included in the list" }

      it "includes an inclusion error" do
        message.valid?
        expect(message.errors[:role]).to include(expected_error)
      end
    end

    %w[user assistant].each do |value|
      context "when set to #{value}" do
        let(:role) { value }

        it { is_expected.to be_valid }
      end
    end
  end

  describe "#content" do
    context "when absent" do
      subject(:message) { build(:message, content: nil) }

      let(:expected_error) { "can't be blank" }

      it "includes a blank error" do
        message.valid?
        expect(message.errors[:content]).to include(expected_error)
      end
    end
  end

  describe "#conversation" do
    context "when absent" do
      subject(:message) { build(:message, conversation: nil) }

      let(:expected_error) { "must exist" }

      it "includes a blank error" do
        message.valid?
        expect(message.errors[:conversation]).to include(expected_error)
      end
    end
  end
end
