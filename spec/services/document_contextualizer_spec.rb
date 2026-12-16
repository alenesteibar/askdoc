# frozen_string_literal: true

require "rails_helper"

RSpec.describe DocumentContextualizer do
  subject(:contextualizer) { described_class.new(document) }

  let(:document) do
    create(:document, summary: document_summary, document_type: document_type, entities: entities, key_points: key_points)
  end
  let(:document_summary) { "A contract about software licensing." }
  let(:document_type) { "contract" }
  let(:entities) { [ "Acme Corp", "Widget 2.0" ] }
  let(:key_points) { [ "Licensing terms", "Payment schedule" ] }
  let(:new_vector) { Array.new(1536, 0.5) }
  let(:embedding_model) { "gemini-embedding-001" }
  let(:embedding_dimensions) { 1536 }
  let(:window_size) { 8 }
  # Maps a window's texts to the generator's answer; contexts override it.
  let(:generator_answer) { ->(texts) { Array.new(texts.size, "ctx") } }

  before do
    allow(ChunkContextGenerator).to receive(:new) do |_context, _preceding, texts|
      instance_double(ChunkContextGenerator, call: generator_answer.call(texts))
    end
    allow(RubyLLM).to receive(:embed) do |texts, **|
      instance_double(RubyLLM::Embedding, vectors: texts.map { new_vector })
    end
  end

  describe "#call" do
    context "when document has 20 chunks" do
      let!(:chunks) { (0...20).map { |i| create(:document_chunk, document: document, position: i) } }

      before { contextualizer.call }

      it "makes one generator call per window" do
        expect(ChunkContextGenerator).to have_received(:new).exactly(3).times
      end

      it "sends two full windows of 8 texts" do
        expect(ChunkContextGenerator).to have_received(:new).with(anything, anything, have_attributes(size: window_size)).twice
      end

      it "sends the remaining 4 chunks in the last window" do
        expect(ChunkContextGenerator).to have_received(:new).with(anything, anything, have_attributes(size: 4)).once
      end

      it "gives every chunk a context" do
        expect(chunks.map { |chunk| chunk.reload.chunk_context }).to all(eq("ctx"))
      end

      it "embeds each full window in one call" do
        expect(RubyLLM).to have_received(:embed).with(have_attributes(size: window_size), model: embedding_model, dimensions: embedding_dimensions).twice
      end

      it "embeds the last window in one call" do
        expect(RubyLLM).to have_received(:embed).with(have_attributes(size: 4), model: embedding_model, dimensions: embedding_dimensions).once
      end

      it "updates the embeddings" do
        expect(chunks.map { |chunk| chunk.reload.embedding }).to all(eq(new_vector))
      end
    end

    context "when the document has two windows" do
      let(:expected_preceding_text) { chunks[6..7].map(&:content).join("\n\n") }
      let!(:chunks) { (0...9).map { |i| create(:document_chunk, document: document, position: i) } }

      before { contextualizer.call }

      it "passes no preceding text to the first window" do
        expect(ChunkContextGenerator).to have_received(:new)
          .with(anything, nil, chunks.first(8).map(&:content))
      end

      it "passes the raw trailing chunks of the first window to the second" do
        expect(ChunkContextGenerator).to have_received(:new)
          .with(anything, expected_preceding_text, [ chunks[8].content ])
      end
    end

    context "when chunks are stored out of insertion order" do
      let!(:chunk2) { create(:document_chunk, document: document, position: 1) }
      let!(:chunk1) { create(:document_chunk, document: document, position: 0) }

      before { contextualizer.call }

      it "sends the texts in position order" do
        expect(ChunkContextGenerator).to have_received(:new)
          .with(anything, anything, [ chunk1.content, chunk2.content ])
      end
    end

    context "when a chunk already has chunk_context" do
      let!(:chunk1) { create(:document_chunk, document: document, position: 0, chunk_context: "stored note") }
      let!(:chunk2) { create(:document_chunk, document: document, position: 1) }

      before { contextualizer.call }

      it "does not send it again" do
        expect(ChunkContextGenerator).to have_received(:new).with(anything, anything, [ chunk2.content ])
      end

      it "embeds only the newly contextualized chunk" do
        expect(RubyLLM).to have_received(:embed).with([ "ctx\n\n#{chunk2.content}" ], model: embedding_model, dimensions: embedding_dimensions).once
      end
    end

    describe "document context" do
      let!(:chunk1) { create(:document_chunk, document: document, position: 0) }
      let(:expected_context) do
        "Document type: contract\n\nKey entities: Acme Corp, Widget 2.0\n\n" \
          "Summary: A contract about software licensing.\n\nKey points:\n- Licensing terms\n- Payment schedule"
      end

      before { contextualizer.call }

      it "passes the labelled type, entities, summary and key points" do
        expect(ChunkContextGenerator).to have_received(:new).with(expected_context, anything, anything)
      end

      context "when there are no entities" do
        let(:entities) { [] }

        it "omits the entities section" do
          expect(ChunkContextGenerator).not_to have_received(:new).with(a_string_including("Key entities:"), anything, anything)
        end
      end

      context "when the document type is nil" do
        let(:document_type) { nil }

        it "omits the type section" do
          expect(ChunkContextGenerator).not_to have_received(:new).with(a_string_including("Document type:"), anything, anything)
        end
      end

      context "when document summary is DocumentSummarizer::SUMMARY_UNAVAILABLE" do
        let(:document_summary) { "Could not generate summary" }
        let(:expected_context) do
          "Document type: contract\n\nKey entities: Acme Corp, Widget 2.0\n\nKey points:\n- Licensing terms\n- Payment schedule"
        end

        it "omits the summary but keeps the other sections" do
          expect(ChunkContextGenerator).to have_received(:new).with(expected_context, anything, anything)
        end
      end

      context "when every field is blank" do
        let(:document_summary) { nil }
        let(:document_type) { nil }
        let(:entities) { [] }
        let(:key_points) { [] }

        it "passes an empty context" do
          expect(ChunkContextGenerator).to have_received(:new).with("", anything, anything)
        end
      end
    end

    context "when a window returns the wrong number of contexts twice" do
      let(:generator_answer) { ->(texts) { texts.size == window_size ? [ "only one" ] : [ "ctx" ] } }
      let!(:chunks) { (0...9).map { |i| create(:document_chunk, document: document, position: i) } }
      let!(:original_embedding) { chunks.first.reload.embedding }

      before do
        allow(Rails.logger).to receive(:warn)
        contextualizer.call
      end

      it "retries the window once and then continues with the next window" do
        expect(ChunkContextGenerator).to have_received(:new).exactly(3).times
      end

      it "leaves the skipped chunks without context" do
        expect(chunks.first(8).map { |chunk| chunk.reload.chunk_context }).to all(be_blank)
      end

      it "keeps the original embedding of skipped chunks" do
        expect(chunks.first.reload.embedding).to eq(original_embedding)
      end

      it "contextualizes the next window" do
        expect(chunks.last.reload.chunk_context).to eq("ctx")
      end

      it "logs a warning" do
        expect(Rails.logger).to have_received(:warn).twice
      end
    end

    context "when the first attempt has the wrong count and the retry is correct" do
      let(:answers) { [ [], [ "fixed" ] ] }
      let(:generator_answer) { ->(_texts) { answers.shift } }
      let!(:chunk1) { create(:document_chunk, document: document, position: 0) }

      before { contextualizer.call }

      it "saves the retried context" do
        expect(chunk1.reload.chunk_context).to eq("fixed")
      end
    end

    context "when the generator raises a StandardError" do
      let(:expected_error_message) { "LLM error" }
      let!(:chunk1) { create(:document_chunk, document: document, position: 0) }

      before do
        allow(Rails.logger).to receive(:error)
        allow(ChunkContextGenerator).to receive(:new).and_raise(StandardError, expected_error_message)
      end

      it "does not raise" do
        expect { contextualizer.call }.not_to raise_error
      end

      it "logs the error" do
        contextualizer.call
        expect(Rails.logger).to have_received(:error).with(a_string_including(expected_error_message)).twice
      end

      it "does not call RubyLLM.embed" do
        contextualizer.call
        expect(RubyLLM).not_to have_received(:embed)
      end

      it "does not mark the document as failed" do
        expect { contextualizer.call }.not_to change { document.reload.status }
      end
    end

    context "when embedding raises" do
      let(:expected_error_message) { "embed failed" }
      let!(:chunk1) { create(:document_chunk, document: document, position: 0) }

      before { allow(RubyLLM).to receive(:embed).and_raise(StandardError, expected_error_message) }

      it "re-raises the error" do
        expect { contextualizer.call }.to raise_error(StandardError, expected_error_message)
      end

      it "saves no chunk_context" do
        expect { suppress(StandardError) { contextualizer.call } }
          .not_to change { chunk1.reload.chunk_context }
      end
    end

    context "when the generator raises RubyLLM::RateLimitError" do
      let!(:chunk1) { create(:document_chunk, document: document, position: 0) }

      before { allow(ChunkContextGenerator).to receive(:new).and_raise(RubyLLM::RateLimitError) }

      it "re-raises the error" do
        expect { contextualizer.call }.to raise_error(RubyLLM::RateLimitError)
      end

      it "does not retry inside the service" do
        suppress(RubyLLM::RateLimitError) { contextualizer.call }
        expect(ChunkContextGenerator).to have_received(:new).once
      end

      it "saves no chunk_context" do
        expect { suppress(RubyLLM::RateLimitError) { contextualizer.call } }
          .not_to change { chunk1.reload.chunk_context }
      end
    end

    context "when a later window raises RubyLLM::RateLimitError" do
      let(:calls) { [ 0 ] }
      let(:generator_answer) do
        lambda do |texts|
          calls[0] += 1
          raise RubyLLM::RateLimitError if calls[0] == 2

          Array.new(texts.size, "ctx")
        end
      end
      let!(:chunks) { (0...6).map { |i| create(:document_chunk, document: document, position: i) } }

      before do
        stub_const("DocumentContextualizer::WINDOW_SIZE", 2)
        stub_const("DocumentContextualizer::MAX_CONCURRENCY", 1)
      end

      it "re-raises the error" do
        expect { contextualizer.call }.to raise_error(RubyLLM::RateLimitError)
      end

      context "when the rate limit is rescued" do
        before { suppress(RubyLLM::RateLimitError) { contextualizer.call } }

        it "persists the first window's contexts" do
          expect(chunks.first(2).map { |chunk| chunk.reload.chunk_context }).to all(eq("ctx"))
        end

        it "persists the first window's embeddings" do
          expect(chunks.first(2).map { |chunk| chunk.reload.embedding }).to all(eq(new_vector))
        end

        it "leaves the other chunks without context" do
          expect(chunks.last(4).map { |chunk| chunk.reload.chunk_context }).to all(be_blank)
        end

        context "when retried" do
          let(:expected_preceding_text) { chunks[0..1].map(&:content).join("\n\n") }

          before { described_class.new(document).call }

          it "skips persisted windows" do
            expect(ChunkContextGenerator).to have_received(:new).with(anything, anything, chunks[0..1].map(&:content)).once
          end

          it "passes the persisted window's trailing chunks as preceding text" do
            expect(ChunkContextGenerator).to have_received(:new)
              .with(anything, expected_preceding_text, chunks[2..3].map(&:content)).twice
          end

          it "contextualizes every chunk" do
            expect(chunks.map { |chunk| chunk.reload.chunk_context }).to all(eq("ctx"))
          end
        end
      end
    end

    context "when a middle window already has chunk_context" do
      let(:expected_preceding_text) { chunks[2..3].map(&:content).join("\n\n") }
      let!(:chunks) do
        (0...6).map do |i|
          context_value = (2..3).cover?(i) ? "stored note" : nil
          create(:document_chunk, document: document, position: i, chunk_context: context_value)
        end
      end

      before do
        stub_const("DocumentContextualizer::WINDOW_SIZE", 2)
        contextualizer.call
      end

      it "passes the adjacent persisted chunks as preceding text for the window after the gap" do
        expect(ChunkContextGenerator).to have_received(:new)
          .with(anything, expected_preceding_text, chunks[4..5].map(&:content)).once
      end
    end

    context "when embedding fails for a later window" do
      let(:expected_error_message) { "embed failed" }
      let(:embed_calls) { [ 0 ] }
      let!(:chunks) { (0...4).map { |i| create(:document_chunk, document: document, position: i) } }

      before do
        stub_const("DocumentContextualizer::WINDOW_SIZE", 2)
        stub_const("DocumentContextualizer::MAX_CONCURRENCY", 1)
        allow(RubyLLM).to receive(:embed) do |texts, **|
          raise StandardError, expected_error_message if (embed_calls[0] += 1) == 2

          instance_double(RubyLLM::Embedding, vectors: texts.map { new_vector })
        end
        suppress(StandardError) { contextualizer.call }
      end

      it "persists the first window" do
        expect(chunks.first(2).map { |chunk| chunk.reload.chunk_context }).to all(eq("ctx"))
      end

      it "saves nothing for the failing window" do
        expect(chunks.last(2).map { |chunk| chunk.reload.chunk_context }).to all(be_blank)
      end
    end

    context "when saving a window fails midway" do
      let!(:chunks) { (0...2).map { |i| create(:document_chunk, document: document, position: i) } }

      before do
        allow(RubyLLM).to receive(:embed).and_return(instance_double(RubyLLM::Embedding, vectors: [ new_vector, [ 0.1 ] ]))
      end

      it "raises ActiveRecord::RecordInvalid" do
        expect { contextualizer.call }.to raise_error(ActiveRecord::RecordInvalid)
      end

      it "rolls back the chunks saved earlier in the window" do
        suppress(ActiveRecord::RecordInvalid) { contextualizer.call }
        expect(chunks.first.reload.chunk_context).to be_blank
      end
    end

    context "when the generator raises RubyLLM::RateLimitError on a multi-window document" do
      let!(:chunks) { (0...9).map { |i| create(:document_chunk, document: document, position: i) } }

      before { allow(ChunkContextGenerator).to receive(:new).and_raise(RubyLLM::RateLimitError) }

      it "re-raises the error" do
        expect { contextualizer.call }.to raise_error(RubyLLM::RateLimitError)
      end

      it "saves no chunk_context" do
        expect { suppress(RubyLLM::RateLimitError) { contextualizer.call } }
          .not_to change { chunks.map { |chunk| chunk.reload.chunk_context } }
      end
    end

    context "when a rate limit hits the first window while others are queued" do
      let!(:chunks) { (0...6).map { |i| create(:document_chunk, document: document, position: i) } }

      before do
        stub_const("DocumentContextualizer::WINDOW_SIZE", 2)
        stub_const("DocumentContextualizer::MAX_CONCURRENCY", 1)
        allow(ChunkContextGenerator).to receive(:new).and_raise(RubyLLM::RateLimitError)
        suppress(RubyLLM::RateLimitError) { contextualizer.call }
      end

      it "does not request the queued windows" do
        expect(ChunkContextGenerator).to have_received(:new).once
      end
    end

    context "when embedding raises RubyLLM::RateLimitError while other windows are queued" do
      let!(:chunks) { (0...6).map { |i| create(:document_chunk, document: document, position: i) } }

      before do
        stub_const("DocumentContextualizer::WINDOW_SIZE", 2)
        stub_const("DocumentContextualizer::MAX_CONCURRENCY", 1)
        allow(RubyLLM).to receive(:embed).and_raise(RubyLLM::RateLimitError)
        suppress(RubyLLM::RateLimitError) { contextualizer.call }
      end

      it "does not request the queued windows" do
        expect(ChunkContextGenerator).to have_received(:new).once
      end
    end

    context "when there are more windows than the concurrency limit" do
      let(:max_concurrency) { 4 }
      let(:lock) { Mutex.new }
      let(:in_flight) { [ 0 ] }
      let(:peak) { [ 0 ] }
      let(:generator_answer) do
        lambda do |texts|
          lock.synchronize { peak[0] = [ peak[0], in_flight[0] += 1 ].max }
          sleep 0.05
          lock.synchronize { in_flight[0] -= 1 }
          Array.new(texts.size, "ctx")
        end
      end
      let!(:chunks) { (0...12).map { |i| create(:document_chunk, document: document, position: i) } }

      before do
        stub_const("DocumentContextualizer::WINDOW_SIZE", 1)
        contextualizer.call
      end

      it "runs windows concurrently" do
        expect(peak[0]).to be > 1
      end

      it "never exceeds the concurrency limit" do
        expect(peak[0]).to be <= max_concurrency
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
