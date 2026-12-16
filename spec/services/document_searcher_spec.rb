# frozen_string_literal: true

require "rails_helper"

RSpec.describe DocumentSearcher do
  subject(:searcher) { described_class.new(user, query) }

  let(:user) { create(:user) }
  let(:query) { "machine learning" }
  let(:query_vector) { Array.new(1536, 0.1) }
  let(:embedding_model) { "gemini-embedding-001" }
  let(:embedding_dimensions) { 1536 }

  before do
    allow(RubyLLM).to receive(:embed)
      .and_return(instance_double(RubyLLM::Embedding, vectors: query_vector))
  end

  describe "#call" do
    context "when no chunks match" do
      it "returns an empty array" do
        expect(searcher.call).to eq([])
      end
    end

    context "when matching chunks exist" do
      let!(:document) do
        doc = create(:document, user: user)
        create(:document_chunk, document: doc, embedding: Array.new(1536, 0.9))
        doc
      end

      it "embeds the query string" do
        searcher.call
        expect(RubyLLM).to have_received(:embed).with(query, model: embedding_model, dimensions: embedding_dimensions)
      end

      it "returns the matching documents" do
        expect(searcher.call).to include(document)
      end

      it "attaches a best_chunk to each returned document" do
        result = searcher.call
        expect(result.first.best_chunk).to be_a(DocumentChunk)
      end
    end

    context "when another user has matching chunks" do
      let!(:other_document) do
        doc = create(:document, user: create(:user))
        create(:document_chunk, document: doc, embedding: Array.new(1536, 0.9))
        doc
      end

      it "does not include the other user's documents" do
        expect(searcher.call).not_to include(other_document)
      end
    end

    context "when results exceed DOCUMENT_RESULT_LIMIT" do
      let(:limit) { described_class::DOCUMENT_RESULT_LIMIT }
      let(:query_vector) { [ 1.0 ] + Array.new(1535, 0.0) }

      before do
        (limit + 2).times do
          doc = create(:document, user: user)
          create(:document_chunk, document: doc, embedding: [ 1.0 ] + Array.new(1535, 0.0))
        end
      end

      it "returns at most DOCUMENT_RESULT_LIMIT documents" do
        expect(searcher.call.size).to eq(limit)
      end
    end

    context "when multiple documents have chunks at different distances" do
      let(:query_vector) { [ 1.0 ] + Array.new(1535, 0.0) }
      let!(:closer) do
        doc = create(:document, user: user)
        create(:document_chunk, document: doc, embedding: [ 1.0 ] + Array.new(1535, 0.0))
        doc
      end
      let!(:farther) do
        doc = create(:document, user: user)
        create(:document_chunk, document: doc, embedding: [ 0.0, 1.0 ] + Array.new(1534, 0.0))
        doc
      end

      it "returns closer documents before farther ones" do
        result = searcher.call
        expect(result.index(closer)).to be < result.index(farther)
      end
    end

    context "when a document only has chunks with nil embeddings" do
      let!(:document_without_embeddings) do
        doc = create(:document, user: user)
        create(:document_chunk, document: doc, embedding: nil)
        doc
      end

      it "excludes the document from results" do
        expect(searcher.call).not_to include(document_without_embeddings)
      end
    end

    context "when a document has multiple chunks at different distances" do
      let(:query_vector) { [ 1.0 ] + Array.new(1535, 0.0) }
      let(:closer_chunk_embedding) { [ 1.0 ] + Array.new(1535, 0.0) }
      let(:farther_chunk_embedding) { [ 0.0, 1.0 ] + Array.new(1534, 0.0) }
      let!(:document) { create(:document, user: user) }
      let!(:closer_chunk) { create(:document_chunk, document: document, embedding: closer_chunk_embedding) }

      before { create(:document_chunk, document: document, embedding: farther_chunk_embedding) }

      it "attaches the closest chunk as best_chunk" do
        result = searcher.call
        expect(result.first.best_chunk).to eq(closer_chunk)
      end
    end
  end
end
