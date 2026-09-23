# frozen_string_literal: true

require "rails_helper"

RSpec.describe MessageCitation, type: :model do
  subject(:citation) { build(:message_citation) }

  it { is_expected.to be_valid }

  describe ".with_document" do
    let(:message) { create(:message) }
    let(:chunks) { create_list(:document_chunk, 2) }

    before do
      create(:message_citation, message: message, document_chunk: chunks[1], position: 2)
      create(:message_citation, message: message, document_chunk: chunks[0], position: 1)
    end

    subject(:results) { message.message_citations.with_document }

    it "returns citations ordered by position" do
      expect(results.map(&:position)).to eq([ 1, 2 ])
    end

    it "eager-loads document_chunk and document" do
      expect(results.first.association(:document_chunk)).to be_loaded
      expect(results.first.document_chunk.association(:document)).to be_loaded
    end
  end

  describe "#message" do
    context "when absent" do
      subject(:citation) { build(:message_citation, message: nil) }

      let(:expected_error) { "must exist" }

      it "includes a blank error" do
        citation.valid?
        expect(citation.errors[:message]).to include(expected_error)
      end
    end
  end

  describe "#document_chunk" do
    context "when absent" do
      subject(:citation) { build(:message_citation, document_chunk: nil) }

      let(:expected_error) { "must exist" }

      it "includes a blank error" do
        citation.valid?
        expect(citation.errors[:document_chunk]).to include(expected_error)
      end
    end

    context "when already cited in the same message" do
      let(:message) { create(:message) }
      let(:chunk) { create(:document_chunk) }
      let(:expected_error) { "has already been taken" }

      before { create(:message_citation, message: message, document_chunk: chunk) }

      subject(:citation) { build(:message_citation, message: message, document_chunk: chunk) }

      it "includes a uniqueness error" do
        citation.valid?
        expect(citation.errors[:document_chunk_id]).to include(expected_error)
      end
    end

    context "when the same chunk is cited in a different message" do
      let(:chunk) { create(:document_chunk) }

      before { create(:message_citation, document_chunk: chunk) }

      subject(:citation) { build(:message_citation, document_chunk: chunk) }

      it { is_expected.to be_valid }
    end
  end

  describe "#position" do
    subject(:citation) { build(:message_citation, position: position) }

    let(:position) { 1 }

    context "when absent" do
      let(:position) { nil }
      let(:expected_error) { "can't be blank" }

      it "includes a blank error" do
        citation.valid?
        expect(citation.errors[:position]).to include(expected_error)
      end
    end

    context "when duplicated within the same message" do
      let(:message) { create(:message) }
      let(:expected_error) { "has already been taken" }

      before { create(:message_citation, message: message, position: 1) }

      subject(:citation) { build(:message_citation, message: message, position: 1) }

      it "includes a uniqueness error" do
        citation.valid?
        expect(citation.errors[:position]).to include(expected_error)
      end
    end

    context "when the same position exists in a different message" do
      before { create(:message_citation, position: 1) }

      subject(:citation) { build(:message_citation, position: 1) }

      it { is_expected.to be_valid }
    end
  end
end
