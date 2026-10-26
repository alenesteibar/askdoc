# frozen_string_literal: true

require "rails_helper"

RSpec.describe DocumentContextualizer do
  subject(:contextualizer) { described_class.new(document) }

  let(:document)         { create(:document, summary: document_summary) }
  let(:document_summary) { "A contract about software licensing." }
  let(:new_vector)       { Array.new(1536, 0.5) }
  let(:generator)        { instance_double(ChunkContextGenerator) }

  # Returns an embedding double whose vectors length matches the input array.
  def embed_double(count)
    instance_double(RubyLLM::Embedding, vectors: Array.new(count, new_vector))
  end

  before do
    allow(ChunkContextGenerator).to receive(:new).and_return(generator)
    allow(RubyLLM).to receive(:embed) { |texts| embed_double(texts.length) }
  end

  describe "#call" do
    context "when document has two pending chunks in one slice" do
      let(:contexts) { [ "Section 3; definitions.", "Section 4; scope." ] }

      let!(:chunk1) { create(:document_chunk, document: document, position: 0) }
      let!(:chunk2) { create(:document_chunk, document: document, position: 1) }

      before do
        allow(generator).to receive(:call).and_return(contexts)
        contextualizer.call
      end

      it "calls ChunkContextGenerator once with both excerpts" do
        expect(ChunkContextGenerator).to have_received(:new)
          .with(anything, nil, [ chunk1.content, chunk2.content ])
      end

      it "updates chunk1 with the generated context" do
        expect(chunk1.reload.chunk_context).to eq(contexts[0])
      end

      it "updates chunk2 with the generated context" do
        expect(chunk2.reload.chunk_context).to eq(contexts[1])
      end

      it "makes exactly one embed call with both combined texts" do
        expect(RubyLLM).to have_received(:embed).with(
          [ "#{contexts[0]}\n\n#{chunk1.content}", "#{contexts[1]}\n\n#{chunk2.content}" ]
        ).once
      end

      it "stores the embedding for each chunk" do
        expect(chunk1.reload.embedding).to eq(new_vector)
        expect(chunk2.reload.embedding).to eq(new_vector)
      end
    end

    context "when document has more than BATCH_SIZE chunks" do
      let(:batch_size) { described_class::BATCH_SIZE }
      let!(:chunks)    { (batch_size + 1).times.map { |i| create(:document_chunk, document: document, position: i) } }

      before do
        allow(generator).to receive(:call)
          .and_return(Array.new(batch_size, "note"), [ "note" ])
        contextualizer.call
      end

      it "calls ChunkContextGenerator twice" do
        expect(ChunkContextGenerator).to have_received(:new).twice
      end

      it "passes BATCH_SIZE excerpts to the first generator call" do
        expect(ChunkContextGenerator).to have_received(:new)
          .with(anything, anything, have_attributes(length: batch_size))
      end

      it "makes one embed call per slice" do
        expect(RubyLLM).to have_received(:embed).twice
      end
    end

    context "when a preceding slice is fully processed" do
      let(:batch_size) { described_class::BATCH_SIZE }
      # First slice: all batch_size chunks already have context.
      let!(:first_chunks) do
        batch_size.times.map { |i| create(:document_chunk, document: document, position: i, chunk_context: "note #{i}") }
      end
      let!(:pending_chunk) { create(:document_chunk, document: document, position: batch_size) }
      let(:expected_note)  { "note #{batch_size - 1}" }

      before do
        allow(generator).to receive(:call).and_return([ "new note" ])
        contextualizer.call
      end

      it "does not call ChunkContextGenerator for the fully-processed slice" do
        expect(ChunkContextGenerator).to have_received(:new).once
      end

      it "does not call RubyLLM.embed for the fully-processed slice" do
        expect(RubyLLM).to have_received(:embed).once
      end

      it "passes the last context of the completed slice as previous_note" do
        expect(ChunkContextGenerator).to have_received(:new)
          .with(anything, expected_note, [ pending_chunk.content ])
      end
    end

    context "when a slice is partially processed" do
      let(:contexts) { [ "regenerated note 1", "regenerated note 2" ] }

      let!(:chunk1) { create(:document_chunk, document: document, position: 0, chunk_context: "existing note") }
      let!(:chunk2) { create(:document_chunk, document: document, position: 1) }

      before do
        allow(generator).to receive(:call).and_return(contexts)
        contextualizer.call
      end

      it "regenerates the whole slice" do
        expect(ChunkContextGenerator).to have_received(:new)
          .with(anything, nil, [ chunk1.content, chunk2.content ])
      end

      it "overwrites the existing context with the regenerated value" do
        expect(chunk1.reload.chunk_context).to eq(contexts[0])
      end
    end

    context "when a slice fails with a non-parse error" do
      let(:expected_error_message) { "LLM timeout" }

      let!(:chunk1) { create(:document_chunk, document: document, position: 0) }
      let!(:chunk2) { create(:document_chunk, document: document, position: 1) }

      before { allow(generator).to receive(:call).and_raise(StandardError, expected_error_message) }

      it "leaves the slice without context" do
        contextualizer.call
        expect(chunk1.reload.chunk_context).to be_nil
        expect(chunk2.reload.chunk_context).to be_nil
      end

      it "logs the error" do
        allow(Rails.logger).to receive(:error)
        contextualizer.call
        expect(Rails.logger).to have_received(:error).with(a_string_including(expected_error_message))
      end

      it "does not raise" do
        expect { contextualizer.call }.not_to raise_error
      end
    end

    context "when the generator raises InvalidResponseError on the first batch call but succeeds on retry" do
      let(:contexts) { [ "note 1", "note 2" ] }

      let!(:chunk1) { create(:document_chunk, document: document, position: 0) }
      let!(:chunk2) { create(:document_chunk, document: document, position: 1) }

      before do
        call_count = 0
        allow(generator).to receive(:call) do
          call_count += 1
          raise ChunkContextGenerator::InvalidResponseError, "bad count" if call_count == 1

          contexts
        end
        contextualizer.call
      end

      it "calls the generator twice for the same slice" do
        expect(ChunkContextGenerator).to have_received(:new)
          .with(anything, nil, [ chunk1.content, chunk2.content ]).twice
      end

      it "updates chunk1 with the context from the retry" do
        expect(chunk1.reload.chunk_context).to eq(contexts[0])
      end

      it "updates chunk2 with the context from the retry" do
        expect(chunk2.reload.chunk_context).to eq(contexts[1])
      end
    end

    context "when two batch calls fail with InvalidResponseError and fall back to single chunks" do
      let(:note_1) { "single note 1" }
      let(:note_2) { "single note 2" }

      let!(:chunk1) { create(:document_chunk, document: document, position: 0) }
      let!(:chunk2) { create(:document_chunk, document: document, position: 1) }

      before do
        call_count = 0
        allow(generator).to receive(:call) do
          call_count += 1
          raise ChunkContextGenerator::InvalidResponseError, "bad count" if call_count <= 2

          call_count == 3 ? [ note_1 ] : [ note_2 ]
        end
        allow(Rails.logger).to receive(:info)
        contextualizer.call
      end

      it "logs the fallback" do
        expect(Rails.logger).to have_received(:info).with(a_string_including("fell back to single chunks"))
      end

      it "updates chunk1 with the single-chunk note" do
        expect(chunk1.reload.chunk_context).to eq(note_1)
      end

      it "updates chunk2 with the single-chunk note" do
        expect(chunk2.reload.chunk_context).to eq(note_2)
      end

      it "passes chunk1's note as previous_note for chunk2's single-chunk call" do
        expect(ChunkContextGenerator).to have_received(:new)
          .with(anything, note_1, [ chunk2.content ])
      end
    end

    context "when a single-chunk fallback call fails" do
      let(:note_1) { "single note 1" }
      let(:expected_error_message) { "chunk 2 failed" }

      let!(:chunk1) { create(:document_chunk, document: document, position: 0) }
      let!(:chunk2) { create(:document_chunk, document: document, position: 1) }

      before do
        call_count = 0
        allow(generator).to receive(:call) do
          call_count += 1
          raise ChunkContextGenerator::InvalidResponseError if call_count <= 2
          raise StandardError, expected_error_message if call_count == 4

          [ note_1 ]
        end
        allow(Rails.logger).to receive(:error)
        allow(Rails.logger).to receive(:info)
        contextualizer.call
      end

      it "updates chunk1 with its single-chunk note" do
        expect(chunk1.reload.chunk_context).to eq(note_1)
      end

      it "leaves chunk2 without context" do
        expect(chunk2.reload.chunk_context).to be_nil
      end

      it "logs the error for the failed chunk" do
        expect(Rails.logger).to have_received(:error)
          .with(a_string_including("chunk #{chunk2.id} failed"))
      end
    end

    context "when the first slice fails and a later slice succeeds" do
      let(:batch_size) { described_class::BATCH_SIZE }
      let!(:first_slice) { batch_size.times.map { |i| create(:document_chunk, document: document, position: i) } }
      let!(:last_chunk)  { create(:document_chunk, document: document, position: batch_size) }

      before do
        call_count = 0
        allow(generator).to receive(:call) do
          call_count += 1
          raise StandardError, "first slice failed" if call_count == 1

          [ "note for last chunk" ]
        end
        contextualizer.call
      end

      it "leaves the failed slice without context" do
        expect(first_slice.map { |c| c.reload.chunk_context }).to all(be_nil)
      end

      it "continues to process the later slice" do
        expect(last_chunk.reload.chunk_context).to eq("note for last chunk")
      end
    end

    context "when document summary is DocumentSummarizer::SUMMARY_UNAVAILABLE" do
      let(:document_summary) { DocumentSummarizer::SUMMARY_UNAVAILABLE }
      let!(:chunk1)          { create(:document_chunk, document: document, position: 0) }

      before do
        allow(generator).to receive(:call).and_return([ "note" ])
        contextualizer.call
      end

      it "passes an empty summary to ChunkContextGenerator" do
        expect(ChunkContextGenerator).to have_received(:new).with("", anything, anything)
      end
    end

    context "when ChunkContextGenerator raises RubyLLM::RateLimitError" do
      let!(:chunk1) { create(:document_chunk, document: document, position: 0) }

      before { allow(generator).to receive(:call).and_raise(RubyLLM::RateLimitError) }

      it "re-raises the error" do
        expect { contextualizer.call }.to raise_error(RubyLLM::RateLimitError)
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
