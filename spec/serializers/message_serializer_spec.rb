# frozen_string_literal: true

require "rails_helper"

RSpec.describe MessageSerializer do
  let(:message) { build(:message) }

  subject(:serializer) { described_class.new(message) }

  describe "#as_json" do
    it "includes the message id" do
      expect(serializer.as_json[:id]).to eq(message.id)
    end

    it "includes the role" do
      expect(serializer.as_json[:role]).to eq(message.role)
    end

    it "includes the content" do
      expect(serializer.as_json[:content]).to eq(message.content)
    end

    it "includes the status" do
      expect(serializer.as_json[:status]).to eq(message.status)
    end

    context "when failure_reason is nil" do
      it "includes failure_reason as nil" do
        expect(serializer.as_json[:failure_reason]).to be_nil
      end
    end

    context "when failure_reason is set" do
      let(:expected_failure_reason) { "llm_error" }
      let(:message) { build(:message, :failed, failure_reason: "llm_error") }

      it "includes the failure_reason" do
        expect(serializer.as_json[:failure_reason]).to eq(expected_failure_reason)
      end
    end

    context "when failure_reason is timeout" do
      let(:expected_failure_reason) { "timeout" }
      let(:message) { build(:message, :failed, failure_reason: "timeout") }

      it "includes the failure_reason" do
        expect(serializer.as_json[:failure_reason]).to eq(expected_failure_reason)
      end
    end
  end
end
