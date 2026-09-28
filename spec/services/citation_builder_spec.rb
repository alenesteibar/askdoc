# frozen_string_literal: true

require "rails_helper"

RSpec.describe CitationBuilder do
  subject(:builder) { described_class.new(raw_content, chunks) }

  let(:document) { build_stubbed(:document) }
  let(:chunks) { build_stubbed_list(:document_chunk, 2, document: document) }
  let(:raw_content) { "The policy is X. [1]" }

  describe "#call" do
    subject(:result) { builder.call }

    let(:citations) { result.citations }
    let(:content) { result.content }

    context "when the content references a single chunk" do
      it "returns one citation pair" do
        expect(citations.length).to eq(1)
      end

      it "assigns position 1 to the referenced chunk" do
        expect(citations.first).to eq([ 1, chunks.first ])
      end

      it "returns the content unchanged" do
        expect(content).to eq(raw_content)
      end
    end

    context "when no chunks are referenced in the content" do
      let(:raw_content) { "No citations here." }

      it "returns an empty citations array" do
        expect(citations).to be_empty
      end

      it "returns the content unchanged" do
        expect(content).to eq(raw_content)
      end
    end

    context "when multiple chunks are referenced" do
      let(:chunks) { build_stubbed_list(:document_chunk, 3, document: document) }
      let(:raw_content) { "A [1], B [2], C [3]." }
      let(:expected_positions) { [ 1, 2, 3 ] }

      it "returns one citation pair per referenced chunk" do
        expect(citations.length).to eq(3)
      end

      it "assigns sequential positions in order of first appearance" do
        expect(citations.map(&:first)).to eq(expected_positions)
      end

      it "returns the content unchanged when citations are already sequential" do
        expect(content).to eq(raw_content)
      end
    end

    context "when the only referenced chunk is not at position 1" do
      let(:chunks) { build_stubbed_list(:document_chunk, 3, document: document) }
      let(:raw_content) { "X [3]." }
      let(:expected_content) { "X [1]." }

      it "renumbers the citation to position 1" do
        expect(citations.map(&:first)).to eq([ 1 ])
      end

      it "points the citation to the correct chunk" do
        expect(citations.first[1]).to eq(chunks[2])
      end

      it "renumbers the citation reference in the content" do
        expect(content).to eq(expected_content)
      end
    end

    context "when chunks are referenced out of their original order" do
      let(:second_document) { build_stubbed(:document) }
      let(:chunk_uncited) { build_stubbed(:document_chunk, document: document) }
      let(:chunk_doc_a) { build_stubbed(:document_chunk, document: document) }
      let(:chunk_doc_b) { build_stubbed(:document_chunk, document: second_document) }
      let(:chunks) { [ chunk_uncited, chunk_doc_a, chunk_doc_b ] }
      let(:raw_content) { "A [3] and B [2]." }
      let(:expected_content) { "A [1] and B [2]." }
      let(:expected_positions) { [ 1, 2 ] }

      it "returns one citation pair per referenced chunk" do
        expect(citations.length).to eq(2)
      end

      it "assigns sequential positions in order of first appearance in content" do
        expect(citations.map(&:first)).to eq(expected_positions)
      end

      it "renumbers citation references in the content to match" do
        expect(content).to eq(expected_content)
      end
    end

    context "when the same chunk is cited more than once consecutively" do
      let(:raw_content_with_adjacent_dupes) { "X [1][1] and Y [1] [1]." }
      let(:expected_content) { "X [1] and Y [1]." }

      subject(:result) { described_class.new(raw_content_with_adjacent_dupes, chunks).call }

      it "returns a single citation pair" do
        expect(citations.length).to eq(1)
      end

      it "deduplicates adjacent citation markers with or without spaces" do
        expect(content).to eq(expected_content)
      end
    end

    context "when citations are interleaved across chunks (A B A pattern)" do
      let(:second_document) { build_stubbed(:document) }
      let(:chunk_a1) { build_stubbed(:document_chunk, document: document) }
      let(:chunk_b) { build_stubbed(:document_chunk, document: second_document) }
      let(:chunk_a2) { build_stubbed(:document_chunk, document: document) }
      let(:chunks) { [ chunk_a1, chunk_b, chunk_a2 ] }
      let(:raw_content) { "X [3] and Y [2] and Z [1]." }
      let(:expected_content) { "X [1] and Y [2] and Z [3]." }
      let(:expected_positions) { [ 1, 2, 3 ] }

      it "returns one citation pair per referenced chunk" do
        expect(citations.length).to eq(3)
      end

      it "assigns positions strictly in order of first appearance in the text" do
        expect(citations.map(&:first)).to eq(expected_positions)
      end

      it "renumbers citation references in the content to match" do
        expect(content).to eq(expected_content)
      end
    end
  end
end
