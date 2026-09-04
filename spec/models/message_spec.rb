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
    context "when absent" do
      subject(:message) { build(:message, content: nil) }

      let(:expected_error) { "can't be blank" }

      it "includes a blank error" do
        message.valid?
        expect(message.errors[:content]).to include(expected_error)
      end
    end

    context "when blank and status is nil (user message)" do
      subject(:message) { build(:message, content: "") }

      let(:expected_error) { "can't be blank" }

      it "includes a blank error" do
        message.valid?
        expect(message.errors[:content]).to include(expected_error)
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

  describe "#cite!" do
    subject(:message) { create(:message) }

    let(:chunks) { create_list(:document_chunk, 3) }

    it "creates a citation for each chunk" do
      expect { message.cite!(chunks) }.to change { message.message_citations.count }.by(3)
    end

    it "assigns positions starting at 1" do
      message.cite!(chunks)
      expect(message.message_citations.order(:position).pluck(:position)).to eq([ 1, 2, 3 ])
    end

    it "associates each citation with the chunk at that position" do
      message.cite!(chunks)
      ordered_chunks = message.message_citations.order(:position).map(&:document_chunk)
      expect(ordered_chunks).to eq(chunks)
    end

    context "when chunks is empty" do
      it "does not create any citations" do
        expect { message.cite!([]) }.not_to change { message.message_citations.count }
      end
    end
  end
end
