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

  describe "#status" do
    context "when nil" do
      subject(:message) { build(:message) }

      it { is_expected.to be_valid }
    end

    %i[pending streaming complete failed].each do |trait|
      context "when #{trait}" do
        subject(:message) { build(:message, trait) }

        it { is_expected.to be_valid }
      end
    end
  end

  describe "#content" do
    [ nil, "" ].each do |blank|
      context "when #{blank.inspect} and status is nil" do
        subject(:message) { build(:message, content: blank) }

        let(:expected_error) { "can't be blank" }

        it "includes a blank error" do
          message.valid?
          expect(message.errors[:content]).to include(expected_error)
        end
      end
    end

    context "when blank and status is pending" do
      subject(:message) { build(:message, :pending) }

      it { is_expected.to be_valid }
    end

    context "when blank and status is streaming" do
      subject(:message) { build(:message, :streaming) }

      it { is_expected.to be_valid }
    end

    context "when blank and status is complete" do
      subject(:message) { build(:message, :complete, content: "") }

      let(:expected_error) { "can't be blank" }

      it "includes a blank error" do
        message.valid?
        expect(message.errors[:content]).to include(expected_error)
      end
    end

    context "when blank and status is failed" do
      subject(:message) { build(:message, :failed) }

      it { is_expected.to be_valid }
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

  describe "#message_citations" do
    subject(:message) { create(:message) }

    let!(:citation) { create(:message_citation, message: message) }

    it "returns the message's citations" do
      expect(message.message_citations).to include(citation)
    end

    context "when the message is destroyed" do
      it "destroys its message_citations" do
        expect { message.destroy }.to change(MessageCitation, :count).by(-1)
      end
    end
  end

  describe "#cited_chunks" do
    subject(:message) { create(:message) }

    let(:chunk) { create(:document_chunk) }
    let!(:citation) { create(:message_citation, message: message, document_chunk: chunk) }

    it "returns the cited document chunks" do
      expect(message.cited_chunks).to include(chunk)
    end
  end

  describe "FAILURE_REASONS" do
    let(:expected_reasons) { { timeout: "timeout", llm_error: "llm_error" } }

    it "defines the expected codes" do
      expect(Message::FAILURE_REASONS).to eq(expected_reasons)
    end
  end

  describe "#mark_failed!" do
    subject(:message) { create(:message, :pending) }

    context "with :timeout" do
      let(:expected_failure_reason) { "timeout" }

      it "sets status to failed" do
        message.mark_failed!(:timeout)
        expect(message.reload.status).to eq("failed")
      end

      it "sets failure_reason to the timeout code" do
        message.mark_failed!(:timeout)
        expect(message.reload.failure_reason).to eq(expected_failure_reason)
      end
    end

    context "with :llm_error" do
      let(:expected_failure_reason) { "llm_error" }

      it "sets status to failed" do
        message.mark_failed!(:llm_error)
        expect(message.reload.status).to eq("failed")
      end

      it "sets failure_reason to the llm_error code" do
        message.mark_failed!(:llm_error)
        expect(message.reload.failure_reason).to eq(expected_failure_reason)
      end
    end

    context "with an unknown reason" do
      it "raises KeyError" do
        expect { message.mark_failed!(:unknown_code) }.to raise_error(KeyError)
      end
    end
  end

  describe "#failure_reason auto-clear (before_save)" do
    subject(:message) { create(:message, :failed, failure_reason: "llm_error") }

    context "when status transitions to streaming" do
      it "clears failure_reason" do
        message.streaming!
        expect(message.reload.failure_reason).to be_nil
      end
    end

    context "when status transitions to complete" do
      it "clears failure_reason" do
        message.update!(status: :complete, content: "answer")
        expect(message.reload.failure_reason).to be_nil
      end
    end

    context "when status stays failed" do
      it "does not clear failure_reason" do
        message.update_columns(failure_reason: "timeout")
        expect(message.reload.failure_reason).to eq("timeout")
      end
    end
  end

  describe "#failure_text" do
    subject(:text) { build(:message, :failed, failure_reason: failure_reason).failure_text }

    let(:failure_reason) { "timeout" }
    let(:expected_timeout) { "The answer took too long. Please try asking again." }
    let(:expected_llm_error) { "Something went wrong. Please try again." }
    let(:expected_default) { "Something went wrong." }

    it { is_expected.to eq(expected_timeout) }

    context "when failure_reason is llm_error" do
      let(:failure_reason) { "llm_error" }

      it { is_expected.to eq(expected_llm_error) }
    end

    context "when failure_reason is nil" do
      let(:failure_reason) { nil }

      it { is_expected.to eq(expected_default) }
    end

    context "when failure_reason is an unrecognized value" do
      let(:failure_reason) { "unknown" }

      it { is_expected.to eq(expected_default) }
    end
  end

  describe "#cite!" do
    subject(:message) { create(:message) }

    let(:chunks) { create_list(:document_chunk, 3) }
    let(:citations) { [ [ 1, chunks[0] ], [ 3, chunks[1] ], [ 5, chunks[2] ] ] }

    it "creates a citation for each pair" do
      expect { message.cite!(citations) }.to change { message.message_citations.count }.by(3)
    end

    it "stores the given positions" do
      message.cite!(citations)
      expect(message.message_citations.order(:position).pluck(:position)).to eq([ 1, 3, 5 ])
    end

    it "associates each citation with the correct chunk" do
      message.cite!(citations)
      expect(message.message_citations.order(:position).map(&:document_chunk)).to eq(chunks)
    end

    context "when citations is empty" do
      it "does not create any citations" do
        expect { message.cite!([]) }.not_to change { message.message_citations.count }
      end
    end
  end
end
