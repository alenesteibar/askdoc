# frozen_string_literal: true

require "rails_helper"

RSpec.describe DocumentContextualizer do
  subject(:contextualizer) { described_class.new(document) }

  let(:document)         { create(:document, summary: document_summary) }
  let(:document_summary) { "A contract about software licensing." }
  let(:context_1)  { "Section 3 of the contract; definitions." }
  let(:context_2)  { "Section 4 of the contract; scope." }
  let(:new_vector) { Array.new(1536, 0.5) }
  let(:generator)  { instance_double(ChunkContextGenerator) }
  let(:embedding_model) { "text-embedding-3-small" }

  before do
    allow(ChunkContextGenerator).to receive(:new).and_return(generator)
    allow(generator).to receive(:call).and_return(context_1, context_2)
    allow(RubyLLM).to receive(:embed) do |texts, **|
      instance_double(RubyLLM::Embedding, vectors: texts.map { new_vector })
    end
  end

  describe "#call" do
    context "when document has two pending chunks" do
      let!(:chunk1) { create(:document_chunk, document: document, position: 0) }
      let!(:chunk2) { create(:document_chunk, document: document, position: 1) }

      before { contextualizer.call }

      it "calls ChunkContextGenerator for each chunk" do
        expect(ChunkContextGenerator).to have_received(:new).twice
      end

      it "updates chunk1 with the generated context" do
        expect(chunk1.reload.chunk_context).to eq(context_1)
      end

      it "updates chunk2 with the generated context" do
        expect(chunk2.reload.chunk_context).to eq(context_2)
      end

      it "embeds all contextualized texts in one batched call" do
        expect(RubyLLM).to have_received(:embed)
          .with([ "#{context_1}\n\n#{chunk1.content}", "#{context_2}\n\n#{chunk2.content}" ], model: embedding_model).once
      end

      it "updates the embedding for chunk1" do
        expect(chunk1.reload.embedding).to eq(new_vector)
      end

      it "updates the embedding for chunk2" do
        expect(chunk2.reload.embedding).to eq(new_vector)
      end

      it "passes the generated context of chunk1 as prev_context for chunk2" do
        expect(ChunkContextGenerator).to have_received(:new)
          .with(anything, context_1, chunk1.content, nil, chunk2.content)
      end
    end

    context "when chunks are stored out of insertion order" do
      let!(:chunk2) { create(:document_chunk, document: document, position: 1) }
      let!(:chunk1) { create(:document_chunk, document: document, position: 0) }

      before { contextualizer.call }

      it "processes chunk1 before chunk2 regardless of insertion order" do
        expect(ChunkContextGenerator).to have_received(:new)
          .with(anything, anything, nil, chunk2.content, chunk1.content).ordered
        expect(ChunkContextGenerator).to have_received(:new)
          .with(anything, context_1, chunk1.content, nil, chunk2.content).ordered
      end
    end

    context "when document summary is DocumentSummarizer::SUMMARY_UNAVAILABLE" do
      let(:document_summary) { DocumentSummarizer::SUMMARY_UNAVAILABLE }
      let!(:chunk1) { create(:document_chunk, document: document, position: 0) }

      before { contextualizer.call }

      it "passes an empty summary to ChunkContextGenerator" do
        expect(ChunkContextGenerator).to have_received(:new)
          .with("", anything, anything, anything, anything)
      end
    end

    context "when a preceding chunk already has chunk_context" do
      let(:stored_note) { "stored note from a previous run" }
      let!(:chunk1) { create(:document_chunk, document: document, position: 0, chunk_context: stored_note) }
      let!(:chunk2) { create(:document_chunk, document: document, position: 1) }

      before { contextualizer.call }

      it "skips calling ChunkContextGenerator for the already-processed chunk" do
        expect(ChunkContextGenerator).to have_received(:new).once
      end

      it "passes the stored chunk_context as prev_context for the pending chunk" do
        expect(ChunkContextGenerator).to have_received(:new)
          .with(anything, stored_note, chunk1.content, nil, chunk2.content)
      end

      it "only embeds the newly contextualized chunk" do
        expect(RubyLLM).to have_received(:embed).with([ "#{context_1}\n\n#{chunk2.content}" ], model: embedding_model).once
      end
    end

    context "when a chunk fails but the preceding chunk succeeded" do
      let(:expected_error_message) { "LLM error" }
      let!(:chunk1) { create(:document_chunk, document: document, position: 0) }
      let!(:chunk2) { create(:document_chunk, document: document, position: 1) }
      let!(:chunk3) { create(:document_chunk, document: document, position: 2) }
      let!(:original_embedding) { chunk2.reload.embedding }

      before do
        call_count = 0
        allow(generator).to receive(:call) do
          call_count += 1
          raise StandardError, expected_error_message if call_count == 2

          "note #{call_count}"
        end
      end

      it "continues to process chunk3 after chunk2 fails" do
        contextualizer.call
        expect(chunk3.reload.chunk_context).to eq("note 3")
      end

      it "leaves the failed chunk out of the embed batch" do
        contextualizer.call
        expect(RubyLLM).to have_received(:embed)
          .with([ "note 1\n\n#{chunk1.content}", "note 3\n\n#{chunk3.content}" ], model: embedding_model).once
      end

      it "keeps the failed chunk's embedding" do
        contextualizer.call
        expect(chunk2.reload.embedding).to eq(original_embedding)
      end

      it "leaves the failed chunk without a context" do
        contextualizer.call
        expect(chunk2.reload.chunk_context).to be_blank
      end

      it "passes chunk1's context (not nil) as prev_context for chunk3" do
        received_prev_contexts = []
        allow(ChunkContextGenerator).to receive(:new) do |_summary, prev_context, *|
          received_prev_contexts << prev_context
          generator
        end
        contextualizer.call
        expect(received_prev_contexts[2]).to eq("note 1")
      end

      it "logs the error for the failed chunk" do
        allow(Rails.logger).to receive(:error)
        contextualizer.call
        expect(Rails.logger).to have_received(:error).with(a_string_including(expected_error_message))
      end

      it "does not mark the document as failed" do
        expect { contextualizer.call }.not_to change { document.reload.status }
      end
    end

    context "when every context generation fails" do
      let!(:chunk1) { create(:document_chunk, document: document, position: 0) }

      before { allow(generator).to receive(:call).and_raise(StandardError, "LLM error") }

      it "does not call RubyLLM.embed" do
        contextualizer.call
        expect(RubyLLM).not_to have_received(:embed)
      end
    end

    context "when the batched embed call raises" do
      let(:expected_error_message) { "embed failed" }
      let!(:chunk1) { create(:document_chunk, document: document, position: 0) }
      let!(:chunk2) { create(:document_chunk, document: document, position: 1) }

      before { allow(RubyLLM).to receive(:embed).and_raise(StandardError, expected_error_message) }

      it "re-raises the error" do
        expect { contextualizer.call }.to raise_error(StandardError, expected_error_message)
      end

      it "saves no chunk_context" do
        expect { suppress(StandardError) { contextualizer.call } }
          .not_to change { DocumentChunk.where(document: document).pluck(:chunk_context) }
      end

      it "keeps every embedding" do
        expect { suppress(StandardError) { contextualizer.call } }
          .not_to change { DocumentChunk.where(document: document).order(:position).pluck(:embedding) }
      end
    end

    context "when ChunkContextGenerator raises RubyLLM::RateLimitError" do
      let!(:chunk1) { create(:document_chunk, document: document, position: 0) }

      before { allow(generator).to receive(:call).and_raise(RubyLLM::RateLimitError) }

      it "re-raises the error" do
        expect { contextualizer.call }.to raise_error(RubyLLM::RateLimitError)
      end

      it "saves no chunk_context" do
        expect { suppress(RubyLLM::RateLimitError) { contextualizer.call } }
          .not_to change { chunk1.reload.chunk_context }
      end
    end

    context "when document has no chunks" do
      it "does not call ChunkContextGenerator" do
        contextualizer.call
        expect(ChunkContextGenerator).not_to have_received(:new)
      end
    end
  end
end
