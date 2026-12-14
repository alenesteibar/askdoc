# frozen_string_literal: true

require "rails_helper"

RSpec.describe ChunkDocumentJob, type: :job do
  describe "#perform" do
    subject(:perform) { job.perform(document_id) }

    let(:job) { described_class.new }
    let(:document) { create(:document) }
    let(:document_id) { document.id }
    let(:content) { "First paragraph.\n\nSecond paragraph." }
    let(:chunks) { [ "First paragraph.", "Second paragraph." ] }
    let(:vectors) { [ Array.new(1536, 0.1), Array.new(1536, 0.2) ] }
    let(:embedding) { instance_double(RubyLLM::Embedding, vectors: vectors) }
    let(:embedding_model) { "text-embedding-3-small" }
    let(:extractor) { instance_double(DocumentTextExtractor, call: content) }

    before do
      document.file.attach(io: StringIO.new(""), filename: "doc.pdf", content_type: "application/pdf")
      allow(DocumentTextExtractor).to receive(:new).with(document).and_return(extractor)
      allow(TextChunker).to receive(:new).with(content).and_return(instance_double(TextChunker, call: chunks))
      allow(RubyLLM).to receive(:embed).with(chunks, model: embedding_model).and_return(embedding)
    end

    context "when document exists and has a file" do
      it "enqueues SummarizeDocumentJob after processing" do
        expect { perform }.to have_enqueued_job(SummarizeDocumentJob).with(document_id)
      end

      it "does not enqueue GenerateChunkContextsJob directly" do
        expect { perform }.not_to have_enqueued_job(GenerateChunkContextsJob)
      end

      it "embeds all chunks in a single batch call" do
        perform
        expect(RubyLLM).to have_received(:embed).with(chunks, model: embedding_model).once
      end

      it "creates a document chunk for each piece of content" do
        perform
        expect(document.document_chunks.count).to eq(chunks.length)
      end

      it "saves chunks with the correct content" do
        perform
        expect(document.document_chunks.map(&:content)).to eq(chunks)
      end

      it "assigns zero-indexed positions in order" do
        perform
        expect(document.document_chunks.map(&:position)).to eq([ 0, 1 ])
      end

      it "saves the embedding vector for each chunk" do
        perform
        expect(document.document_chunks.map(&:embedding)).to eq(vectors)
      end

      it "marks the document processed" do
        expect { perform }.to change { document.reload.status }.from("pending").to("processed")
      end
    end

    context "when the job runs twice" do
      before { perform }

      it "replaces existing chunks rather than duplicating them" do
        expect { perform }.not_to change { document.document_chunks.count }
      end

      it "leaves the same chunk content after the second run" do
        perform
        expect(document.document_chunks.map(&:content)).to eq(chunks)
      end
    end

    context "when document is not found" do
      let(:document_id) { -1 }

      it "returns without raising" do
        expect { perform }.not_to raise_error
      end

      it "does not call RubyLLM.embed" do
        perform
        expect(RubyLLM).not_to have_received(:embed)
      end
    end

    context "when the file has no content" do
      let(:content) { "" }
      let(:expected_failure_reason) { "no_text" }

      it "returns without calling RubyLLM.embed" do
        perform
        expect(RubyLLM).not_to have_received(:embed)
      end

      it "does not create any chunks" do
        perform
        expect(document.document_chunks).to be_empty
      end

      it "sets status to failed" do
        expect { perform }.to change { document.reload.status }.from("pending").to("failed")
      end

      it "sets failure_reason to no_text" do
        perform
        expect(document.reload.failure_reason).to eq(expected_failure_reason)
      end

      it "does not enqueue SummarizeDocumentJob" do
        expect { perform }.not_to have_enqueued_job(SummarizeDocumentJob)
      end
    end

    context "when TextChunker returns no chunks" do
      let(:expected_failure_reason) { "no_text" }

      before do
        allow(TextChunker).to receive(:new).with(content).and_return(instance_double(TextChunker, call: []))
      end

      it "returns without calling RubyLLM.embed" do
        perform
        expect(RubyLLM).not_to have_received(:embed)
      end

      it "does not create any chunks" do
        perform
        expect(document.document_chunks).to be_empty
      end

      it "sets status to failed" do
        expect { perform }.to change { document.reload.status }.from("pending").to("failed")
      end

      it "sets failure_reason to no_text" do
        perform
        expect(document.reload.failure_reason).to eq(expected_failure_reason)
      end

      it "does not enqueue SummarizeDocumentJob" do
        expect { perform }.not_to have_enqueued_job(SummarizeDocumentJob)
      end
    end

    context "when RubyLLM raises a StandardError" do
      before { allow(RubyLLM).to receive(:embed).and_raise(StandardError, "embedding failed") }

      it "re-raises the error" do
        expect { perform }.to raise_error(StandardError, "embedding failed")
      end

      it "does not enqueue SummarizeDocumentJob" do
        suppress(StandardError) { perform }
        expect(SummarizeDocumentJob).not_to have_been_enqueued
      end
    end
  end

  describe "retries" do
    subject(:perform_now) { job.perform_now }

    let(:job) { described_class.new(document.id) }
    let(:document) { create(:document) }
    let(:chunks) { [ "First paragraph." ] }
    let(:standard_error_key) { "[StandardError]" }
    let(:rate_limit_key) { "[RubyLLM::RateLimitError]" }
    let(:expected_error_message) { "embedding failed" }
    let(:embed_error) { StandardError.new(expected_error_message) }
    let(:expected_failure_reason) { "processing_error" }

    before do
      allow(DocumentTextExtractor).to receive(:new).and_return(instance_double(DocumentTextExtractor, call: "First paragraph."))
      allow(TextChunker).to receive(:new).and_return(instance_double(TextChunker, call: chunks))
      allow(RubyLLM).to receive(:embed).and_raise(embed_error)
    end

    context "when a StandardError is raised" do
      it "enqueues a retry of the job" do
        expect { perform_now }.to have_enqueued_job(described_class)
      end

      it "keeps the document processing while a retry is pending" do
        perform_now
        expect(document.reload.status).to eq("processing")
      end

      context "when it is the last attempt" do
        before { job.exception_executions = { standard_error_key => 2 } }

        it "re-raises the error" do
          expect { perform_now }.to raise_error(StandardError, expected_error_message)
        end

        it "marks the document failed with processing_error" do
          suppress(StandardError) { perform_now }
          expect(document.reload).to have_attributes(status: "failed", failure_reason: expected_failure_reason)
        end
      end
    end

    context "when a rate limit error is raised" do
      let(:embed_error) { RubyLLM::RateLimitError.new }

      before { job.exception_executions = { standard_error_key => 2, rate_limit_key => rate_limit_executions } }

      context "when retries remain" do
        let(:rate_limit_executions) { 2 }

        it "enqueues a retry of the job" do
          expect { perform_now }.to have_enqueued_job(described_class)
        end

        it "does not mark the document failed" do
          perform_now
          expect(document.reload.status).to eq("processing")
        end
      end

      context "when it is the last attempt" do
        let(:rate_limit_executions) { 4 }

        it "marks the document failed with processing_error" do
          suppress(RubyLLM::RateLimitError) { perform_now }
          expect(document.reload).to have_attributes(status: "failed", failure_reason: expected_failure_reason)
        end
      end
    end

    context "when the document is missing from a collaborator" do
      let(:embed_error) { ActiveRecord::RecordNotFound.new }

      it "discards the job without raising" do
        expect { perform_now }.not_to raise_error
      end

      it "does not enqueue a retry" do
        expect { perform_now }.not_to have_enqueued_job(described_class)
      end

      it "marks the document failed with processing_error" do
        perform_now
        expect(document.reload).to have_attributes(status: "failed", failure_reason: expected_failure_reason)
      end
    end
  end
end
