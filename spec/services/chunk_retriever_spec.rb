# frozen_string_literal: true

require "rails_helper"

RSpec.describe ChunkRetriever do
  subject(:retriever) { described_class.new(user, question) }

  let(:user) { create(:user) }
  let(:document) { create(:document, user: user, status: :processed) }
  let(:query_vector) { Array.new(1536, 0.1) }
  let(:question) { "What is this document about?" }
  let(:embedding_model) { "gemini-embedding-001" }
  let(:embedding_dimensions) { 1536 }

  before do
    allow(RubyLLM).to receive(:embed).with(question, model: embedding_model, dimensions: embedding_dimensions).and_return(
      instance_double(RubyLLM::Embedding, vectors: query_vector)
    )
  end

  describe "constants" do
    it "defines CHUNK_LIMIT as 5" do
      expect(described_class::CHUNK_LIMIT).to eq(5)
    end

    it "defines DISTANCE as :cosine" do
      expect(described_class::DISTANCE).to eq(:cosine)
    end
  end

  describe "#call" do
    context "when the user has chunks with embeddings" do
      let!(:chunks) { create_list(:document_chunk, 3, document: document, embedding: query_vector) }

      it "embeds the question" do
        retriever.call
        expect(RubyLLM).to have_received(:embed).with(question, model: embedding_model, dimensions: embedding_dimensions)
      end

      it "returns an array of DocumentChunks" do
        result = retriever.call
        expect(result).to all(be_a(DocumentChunk))
      end

      it "returns the user's chunks" do
        result = retriever.call
        expect(result).to match_array(chunks)
      end
    end

    context "when the user has more than CHUNK_LIMIT chunks with embeddings" do
      let(:limit) { described_class::CHUNK_LIMIT }
      let!(:chunks) { create_list(:document_chunk, limit + 2, document: document, embedding: query_vector) }

      it "returns at most CHUNK_LIMIT chunks" do
        result = retriever.call
        expect(result.size).to eq(limit)
      end
    end

    context "when some chunks have no embedding" do
      let!(:chunk_with_embedding) { create(:document_chunk, document: document, embedding: query_vector) }
      let!(:chunk_without_embedding) { create(:document_chunk, document: document) }

      it "excludes chunks with nil embedding" do
        result = retriever.call
        expect(result).not_to include(chunk_without_embedding)
      end

      it "includes chunks with an embedding" do
        result = retriever.call
        expect(result).to include(chunk_with_embedding)
      end
    end

    context "when another user has chunks with the same embedding" do
      let(:other_user) { create(:user) }
      let(:other_document) { create(:document, user: other_user) }
      let!(:user_chunk) { create(:document_chunk, document: document, embedding: query_vector) }
      let!(:other_chunk) { create(:document_chunk, document: other_document, embedding: query_vector) }

      it "does not return the other user's chunks" do
        result = retriever.call
        expect(result).not_to include(other_chunk)
      end

      it "returns the querying user's chunks" do
        result = retriever.call
        expect(result).to include(user_chunk)
      end
    end

    context "when the user has no embedded chunks" do
      it "returns an empty array" do
        result = retriever.call
        expect(result).to eq([])
      end
    end

    context "when a document is still processing" do
      let!(:processing_document) { create(:document, user: user, status: :processing) }
      let!(:processing_chunk) { create(:document_chunk, document: processing_document, embedding: query_vector) }

      it "does not return chunks of the processing document" do
        result = retriever.call
        expect(result).not_to include(processing_chunk)
      end

      context "and the user also has a processed document" do
        let!(:processed_chunk) { create(:document_chunk, document: document, embedding: query_vector) }

        it "returns chunks of the processed document" do
          result = retriever.call
          expect(result).to include(processed_chunk)
        end
      end
    end

    describe "hybrid ranking" do
      let(:near_vector) { Array.new(1536, 0.1) }
      let(:far_vector) { Array.new(1536) { |i| i.even? ? 0.1 : -0.1 } }

      context "when only one of two near-identical chunks has the keyword" do
        let(:question) { "parking rules" }
        let!(:plain_chunk) { create(:document_chunk, document: document, embedding: near_vector, content: "cleaning") }
        let!(:keyword_chunk) { create(:document_chunk, document: document, embedding: far_vector, content: "parking rules") }

        it "ranks the keyword chunk first" do
          expect(retriever.call.first).to eq(keyword_chunk)
        end
      end

      context "when multiple chunks share a hyphenated code prefix" do
        let(:question) { "ALM-114" }
        let!(:other_alarms) do
          (101..106).map do |num|
            create(:document_chunk, document: document, embedding: near_vector, content: "Alarma ALM-#{num}: otro fallo")
          end
        end
        let!(:target_alarm) { create(:document_chunk, document: document, embedding: far_vector, content: "Alarma ALM-114: tiempo excedido") }

        it "ranks the exact hyphenated code first" do
          expect(retriever.call.first).to eq(target_alarm)
        end
      end

      context "when a chunk is only found by the lexical branch" do
        let(:question) { "parking" }
        let!(:vector_chunks) do
          create_list(:document_chunk, described_class::CANDIDATE_LIMIT, document: document, embedding: near_vector, content: "other")
        end
        let!(:keyword_chunk) { create(:document_chunk, document: document, embedding: far_vector, content: "parking") }

        it "returns the lexical-only chunk" do
          expect(retriever.call).to include(keyword_chunk)
        end
      end

      context "when no chunk matches the question lexically" do
        let(:question) { "¿De qué trata este documento?" }
        let!(:far_chunk) { create(:document_chunk, document: document, embedding: far_vector, content: "english text", position: 1) }
        let!(:near_chunk) { create(:document_chunk, document: document, embedding: near_vector, content: "more text", position: 2) }

        it "keeps the vector order" do
          expect(retriever.call).to eq([ near_chunk, far_chunk ])
        end
      end

      context "when the question is punctuation only" do
        let(:question) { "???" }
        let!(:far_chunk) { create(:document_chunk, document: document, embedding: far_vector, position: 1) }
        let!(:near_chunk) { create(:document_chunk, document: document, embedding: near_vector, position: 2) }

        it "keeps the vector order without raising" do
          expect(retriever.call).to eq([ near_chunk, far_chunk ])
        end
      end

      context "when the question is stopwords only" do
        let(:question) { "what is the" }
        let!(:far_chunk) { create(:document_chunk, document: document, embedding: far_vector, content: "what is the", position: 1) }
        let!(:near_chunk) { create(:document_chunk, document: document, embedding: near_vector, position: 2) }

        it "keeps the vector order without raising" do
          expect(retriever.call).to eq([ near_chunk, far_chunk ])
        end
      end

      context "when scores tie" do
        let(:question) { "parking pool" }
        let!(:vector_first) { create(:document_chunk, document: document, embedding: near_vector, content: "parking") }
        let!(:lexical_first) { create(:document_chunk, document: document, embedding: far_vector, content: "parking pool") }

        it "puts the better vector rank first" do
          expect(retriever.call).to eq([ vector_first, lexical_first ])
        end
      end

      context "when a keyword chunk is out of scope" do
        let(:question) { "parking" }
        let(:other_document) { create(:document, status: :processing, user: user) }
        let(:foreign_document) { create(:document, status: :processed) }
        let!(:processing_chunk) { create(:document_chunk, document: other_document, embedding: near_vector, content: "parking") }
        let!(:foreign_chunk) { create(:document_chunk, document: foreign_document, embedding: near_vector, content: "parking") }
        let!(:unembedded_chunk) { create(:document_chunk, document: document, embedding: nil, content: "parking") }

        it "returns none of them" do
          expect(retriever.call).to be_empty
        end
      end
    end
  end
end
