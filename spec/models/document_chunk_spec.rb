# frozen_string_literal: true

require "rails_helper"

RSpec.describe DocumentChunk, type: :model do
  subject(:document_chunk) { build(:document_chunk) }

  it { is_expected.to be_valid }

  describe "#content" do
    subject(:document_chunk) { build(:document_chunk, content: content) }

    let(:content) { "Some chunk content" }

    context "when absent" do
      let(:content) { nil }
      let(:expected_error) { "can't be blank" }

      it "includes a blank error" do
        document_chunk.valid?
        expect(document_chunk.errors[:content]).to include(expected_error)
      end
    end
  end

  describe "#position" do
    subject(:document_chunk) { build(:document_chunk, position: position) }

    let(:position) { 1 }

    context "when absent" do
      let(:position) { nil }
      let(:expected_error) { "can't be blank" }

      it "includes a blank error" do
        document_chunk.valid?
        expect(document_chunk.errors[:position]).to include(expected_error)
      end
    end
  end

  describe "#document" do
    context "when absent" do
      subject(:document_chunk) { build(:document_chunk, document: nil) }

      let(:expected_error) { "must exist" }

      it "includes a blank error" do
        document_chunk.valid?
        expect(document_chunk.errors[:document]).to include(expected_error)
      end
    end
  end

  describe "#embedding" do
    it "responds to nearest_neighbors" do
      expect(document_chunk).to respond_to(:nearest_neighbors)
    end
  end

  describe "default scope" do
    let(:document) { create(:document) }
    let(:expected_positions) { [ 1, 2, 3 ] }

    before do
      create(:document_chunk, document: document, position: 3)
      create(:document_chunk, document: document, position: 1)
      create(:document_chunk, document: document, position: 2)
    end

    it "orders chunks by position" do
      expect(document.document_chunks.map(&:position)).to eq(expected_positions)
    end
  end
end
