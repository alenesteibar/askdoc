# frozen_string_literal: true

require "rails_helper"

RSpec.describe GenerateChunkContextsJob, type: :job do
  describe "#perform" do
    subject(:perform) { job.perform(document_id) }

    let(:job) { described_class.new }
    let(:document) { create(:document) }
    let(:document_id) { document.id }
    let(:file_content) { "This is a document about software licensing." }
    let(:context) { "This excerpt covers the termination clause in Section 8." }
    let(:new_vector) { Array.new(1536, 0.5) }
    let(:embedding) { instance_double(RubyLLM::Embedding, vectors: new_vector) }
    let(:generator) { instance_double(ChunkContextGenerator, call: context) }

    before do
      document.file.attach(io: StringIO.new(file_content), filename: "doc.txt", content_type: "text/plain")
      allow(ChunkContextGenerator).to receive(:new).and_return(generator)
      allow(RubyLLM).to receive(:embed).and_return(embedding)
    end

    context "when document has chunks without context" do
      let!(:chunk) { create(:document_chunk, document: document) }

      it "calls ChunkContextGenerator with document content and chunk content" do
        perform
        expect(ChunkContextGenerator).to have_received(:new).with(file_content, chunk.content)
      end

      it "embeds the context concatenated with the chunk content" do
        perform
        expect(RubyLLM).to have_received(:embed).with("#{context}\n\n#{chunk.content}")
      end

      it "updates the chunk context" do
        expect { perform }.to change { chunk.reload.chunk_context }.from(nil).to(context)
      end

      it "updates the chunk embedding with the new vector" do
        expect { perform }.to change { chunk.reload.embedding }.to(new_vector)
      end
    end

    context "when chunk already has a chunk_context" do
      let!(:chunk) { create(:document_chunk, document: document, chunk_context: "existing context") }

      it "does not call ChunkContextGenerator" do
        perform
        expect(ChunkContextGenerator).not_to have_received(:new)
      end
    end

    context "when document is not found" do
      let(:document_id) { -1 }

      it "returns without raising" do
        expect { perform }.not_to raise_error
      end

      it "does not call ChunkContextGenerator" do
        perform
        expect(ChunkContextGenerator).not_to have_received(:new)
      end
    end

    context "when document content is blank" do
      let(:file_content) { "" }

      it "returns without raising" do
        expect { perform }.not_to raise_error
      end

      it "does not call ChunkContextGenerator" do
        perform
        expect(ChunkContextGenerator).not_to have_received(:new)
      end

      it "does not mark the document as failed" do
        expect { perform }.not_to change { document.reload.status }
      end
    end

    context "when ChunkContextGenerator raises for one chunk" do
      let!(:chunk1) { create(:document_chunk, document: document, position: 0) }
      let!(:chunk2) { create(:document_chunk, document: document, position: 1) }
      let(:expected_error_message) { "LLM error" }

      before do
        call_count = 0
        allow(generator).to receive(:call) do
          call_count += 1
          raise StandardError, expected_error_message if call_count == 1

          context
        end
      end

      it "continues and processes remaining chunks" do
        perform
        expect(chunk2.reload.chunk_context).to eq(context)
      end

      it "does not mark the document as failed" do
        expect { perform }.not_to change { document.reload.status }
      end

      it "logs the error" do
        allow(Rails.logger).to receive(:error)
        perform
        expect(Rails.logger).to have_received(:error)
          .with(a_string_including(expected_error_message))
      end
    end

    context "when ChunkContextGenerator raises RubyLLM::RateLimitError" do
      let!(:chunk) { create(:document_chunk, document: document) }

      before { allow(generator).to receive(:call).and_raise(RubyLLM::RateLimitError) }

      it "re-raises the error so the job-level retry handler can back off" do
        expect { perform }.to raise_error(RubyLLM::RateLimitError)
      end
    end
  end
end
