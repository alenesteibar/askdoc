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

  describe "#page_number" do
    subject(:document_chunk) { build(:document_chunk, page_number: page_number) }

    let(:page_number) { 3 }

    it { is_expected.to be_valid }

    context "when absent" do
      let(:page_number) { nil }

      it { is_expected.to be_valid }
    end

    context "when zero" do
      let(:page_number) { 0 }
      let(:expected_error) { "must be greater than 0" }

      it "includes a greater than error" do
        document_chunk.valid?
        expect(document_chunk.errors[:page_number]).to include(expected_error)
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

  describe "#message_citations" do
    subject(:document_chunk) { create(:document_chunk) }

    let!(:citation) { create(:message_citation, document_chunk: document_chunk) }

    it "returns the citations referencing this chunk" do
      expect(document_chunk.message_citations).to include(citation)
    end

    context "when the document_chunk is destroyed" do
      it "destroys its message_citations" do
        expect { document_chunk.destroy }.to change(MessageCitation, :count).by(-1)
      end
    end
  end

  describe "#messages" do
    subject(:document_chunk) { create(:document_chunk) }

    let(:message) { create(:message) }
    let!(:citation) { create(:message_citation, document_chunk: document_chunk, message: message) }

    it "returns the messages that cited this chunk" do
      expect(document_chunk.messages).to include(message)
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

  describe "#search_vector" do
    let!(:chunk) { create(:document_chunk, chunk_context: "alpha", content: "beta") }
    let(:matches) { DocumentChunk.where("search_vector @@ to_tsquery('simple', ?)", term) }

    context "when the term is in chunk_context" do
      let(:term) { "alpha" }

      it { expect(matches).to include(chunk) }
    end

    context "when the term is in content" do
      let(:term) { "beta" }

      it { expect(matches).to include(chunk) }
    end

    context "when the term is in neither" do
      let(:term) { "gamma" }

      it { expect(matches).to be_empty }
    end

    context "when content has a hyphenated numeric code" do
      let!(:code_chunk) { create(:document_chunk, content: "Alarma ALM-114: fallo") }
      let(:term) { "alm <-> 114" }

      it { expect(matches).to include(code_chunk) }
    end

    context "when ranking chunk_context against content" do
      let!(:content_chunk) { create(:document_chunk, chunk_context: "other", content: "parking") }
      let!(:context_chunk) { create(:document_chunk, chunk_context: "parking", content: "other") }
      let(:ranked) do
        DocumentChunk
          .where("search_vector @@ to_tsquery('simple', ?)", "parking")
          .reorder(Arel.sql("ts_rank(search_vector, to_tsquery('simple', 'parking')) DESC"))
      end

      it "ranks a chunk_context match above a content match" do
        expect(ranked.to_a).to eq([ context_chunk, content_chunk ])
      end
    end
  end
end
