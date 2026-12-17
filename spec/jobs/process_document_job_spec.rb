# frozen_string_literal: true

require "rails_helper"

RSpec.describe ProcessDocumentJob, type: :job do
  subject(:perform) { job.perform_now }

  let(:job) { described_class.new(document_id, blob_id) }
  let(:document) { create(:document) }
  let(:document_id) { document.id }
  let(:blob_id) { document.file.blob.id }
  let(:content) { "First paragraph.\n\nSecond paragraph." }
  let(:chunks) { [ "First paragraph.", "Second paragraph." ] }
  let(:chunk_text) { "First paragraph.\n\nSecond paragraph." }
  let(:vectors) { [ Array.new(1536, 0.1), Array.new(1536, 0.2) ] }
  let(:embedding_model) { "gemini-embedding-001" }
  let(:embedding_dimensions) { 1536 }
  let(:summary) { "A concise summary." }
  let(:key_points) { [ "First point", "Second point" ] }
  let(:document_type) { "technical manual" }
  let(:entities) { [ "Acme Corp" ] }
  let(:summary_result) { { summary: summary, key_points: key_points, document_type: document_type, entities: entities } }
  let(:fallback_summary) { "Could not generate summary" }
  let(:extractor) { instance_double(DocumentTextExtractor, call: content) }
  let(:summarizer) { instance_double(DocumentSummarizer, call: summary_result) }
  let(:contextualizer) { instance_double(DocumentContextualizer, call: nil) }
  let(:standard_error_key) { "[StandardError]" }
  let(:rate_limit_key) { "[RubyLLM::RateLimitError]" }
  let(:expected_failure_reason) { "processing_error" }
  let(:processing_status) { "processing" }

  before do
    document.file.attach(io: StringIO.new(""), filename: "doc.pdf", content_type: "application/pdf")
    allow(DocumentTextExtractor).to receive(:new).and_return(extractor)
    allow(TextChunker).to receive(:new).and_return(instance_double(TextChunker, call: chunks))
    allow(RubyLLM).to receive(:embed).and_return(instance_double(RubyLLM::Embedding, vectors: vectors))
    allow(DocumentSummarizer).to receive(:new).and_return(summarizer)
    allow(DocumentContextualizer).to receive(:new).and_return(contextualizer)
  end

  describe "#perform" do
    context "when the document is processed end to end" do
      it "saves the chunks in order" do
        perform
        expect(document.document_chunks.order(:position).map(&:content)).to eq(chunks)
      end

      it "assigns zero-indexed positions" do
        perform
        expect(document.document_chunks.order(:position).map(&:position)).to eq([ 0, 1 ])
      end

      it "saves the embedding of each chunk" do
        perform
        expect(document.document_chunks.order(:position).map(&:embedding)).to eq(vectors)
      end

      it "embeds all chunks in a single batch call" do
        perform
        expect(RubyLLM).to have_received(:embed).with(chunks, model: embedding_model, dimensions: embedding_dimensions).once
      end

      it "marks the document processed" do
        expect { perform }.to change { document.reload.status }.from("pending").to("processed")
      end

      it "keeps the document processing while summarizing" do
        observed = nil
        allow(summarizer).to receive(:call) do
          observed = document.reload.status
          summary_result
        end
        perform
        expect(observed).to eq(processing_status)
      end

      it "keeps the document processing while contextualizing" do
        observed = nil
        allow(contextualizer).to receive(:call) { observed = document.reload.status }
        perform
        expect(observed).to eq(processing_status)
      end

      it "saves the summary" do
        perform
        expect(document.reload.summary).to eq(summary)
      end

      it "saves the key points" do
        perform
        expect(document.reload.key_points).to eq(key_points)
      end

      it "saves the document type" do
        perform
        expect(document.reload.document_type).to eq(document_type)
      end

      it "saves the entities" do
        perform
        expect(document.reload.entities).to eq(entities)
      end

      it "summarizes the persisted chunk text" do
        perform
        expect(DocumentSummarizer).to have_received(:new).with(chunk_text)
      end

      it "parses the file only once" do
        perform
        expect(DocumentTextExtractor).to have_received(:new).once
      end

      it "contextualizes the document" do
        perform
        expect(contextualizer).to have_received(:call)
      end
    end

    context "when the job runs twice" do
      before { described_class.perform_now(document_id, blob_id) }

      it "does not duplicate chunks" do
        expect { perform }.not_to change { document.document_chunks.count }
      end
    end

    context "when the document is not found" do
      let(:document_id) { -1 }
      let(:blob_id) { 0 }

      it "does not raise" do
        expect { perform }.not_to raise_error
      end

      it "does not embed" do
        perform
        expect(RubyLLM).not_to have_received(:embed)
      end
    end

    shared_examples "a document without text" do
      let(:expected_reason) { "no_text" }

      it "marks the document failed with no_text" do
        perform
        expect(document.reload).to have_attributes(status: "failed", failure_reason: expected_reason)
      end

      it "does not embed" do
        perform
        expect(RubyLLM).not_to have_received(:embed)
      end

      it "does not summarize" do
        perform
        expect(DocumentSummarizer).not_to have_received(:new)
      end

      it "does not contextualize" do
        perform
        expect(DocumentContextualizer).not_to have_received(:new)
      end
    end

    context "when the extracted text is blank" do
      let(:content) { "" }

      it_behaves_like "a document without text"
    end

    context "when the chunker returns no chunks" do
      let(:chunks) { [] }

      it_behaves_like "a document without text"
    end

    context "when summarizing fails" do
      before { allow(summarizer).to receive(:call).and_raise(StandardError, "llm down") }

      it "stores the fallback summary" do
        perform
        expect(document.reload.summary).to eq(fallback_summary)
      end

      it "leaves the key points empty" do
        perform
        expect(document.reload.key_points).to eq([])
      end

      it "leaves the entities empty" do
        perform
        expect(document.reload.entities).to eq([])
      end

      it "leaves the document type empty" do
        perform
        expect(document.reload.document_type).to be_nil
      end

      it "still contextualizes the document" do
        perform
        expect(contextualizer).to have_received(:call)
      end

      it "marks the document processed" do
        perform
        expect(document.reload.status).to eq("processed")
      end
    end
  end

  describe "chunking retries" do
    let(:embed_error) { StandardError.new("embedding failed") }

    before { allow(RubyLLM).to receive(:embed).and_raise(embed_error) }

    context "when a StandardError is raised" do
      it "enqueues a retry" do
        expect { perform }.to have_enqueued_job(described_class)
      end

      it "keeps the document processing" do
        perform
        expect(document.reload.status).to eq(processing_status)
      end
    end

    context "when it is the last StandardError attempt" do
      before { job.exception_executions = { standard_error_key => 2 } }

      it "marks the document failed with processing_error" do
        suppress(StandardError) { perform }
        expect(document.reload).to have_attributes(status: "failed", failure_reason: expected_failure_reason)
      end

      context "when the document already has chunks from a previous upload" do
        let!(:existing_chunk) { document.document_chunks.create!(content: "Old", embedding: Array.new(1536, 0.3), position: 0) }

        it "marks the document failed with processing_error" do
          suppress(StandardError) { perform }
          expect(document.reload).to have_attributes(status: "failed", failure_reason: expected_failure_reason)
        end
      end
    end

    context "when it is the last rate limit attempt" do
      let(:embed_error) { RubyLLM::RateLimitError.new }

      before { job.exception_executions = { standard_error_key => 2, rate_limit_key => 4 } }

      it "marks the document failed with processing_error" do
        suppress(RubyLLM::RateLimitError) { perform }
        expect(document.reload).to have_attributes(status: "failed", failure_reason: expected_failure_reason)
      end
    end
  end

  describe "contextualization failure" do
    before { allow(contextualizer).to receive(:call).and_raise(StandardError, "context failed") }

    # The first execution resumes after advancing; retries then run in resumed executions until discarded.
    it "marks the document processed" do
      suppress(Minitest::UnexpectedError) { perform_enqueued_jobs { perform } }
      expect(document.reload.status).to eq("processed")
    end

    it "does not set a failure reason" do
      suppress(Minitest::UnexpectedError) { perform_enqueued_jobs { perform } }
      expect(document.reload.failure_reason).to be_nil
    end

    it "keeps the chunks" do
      suppress(Minitest::UnexpectedError) { perform_enqueued_jobs { perform } }
      expect(document.document_chunks.count).to eq(chunks.size)
    end

    it "retries contextualization until attempts are exhausted" do
      suppress(Minitest::UnexpectedError) { perform_enqueued_jobs { perform } }
      expect(contextualizer).to have_received(:call).at_least(:twice)
    end
  end

  describe "stale blob" do
    let(:blob_id) { document.file.blob.id + 1 }
    let!(:existing_chunk) { document.document_chunks.create!(content: "Old", embedding: Array.new(1536, 0.3), position: 0) }

    before { document.update_columns(status: "processed", summary: "Old summary") }

    it "leaves the status unchanged" do
      expect { perform }.not_to change { document.reload.status }
    end

    it "leaves the summary unchanged" do
      expect { perform }.not_to change { document.reload.summary }
    end

    it "leaves the chunks unchanged" do
      perform
      expect(document.document_chunks.map(&:content)).to eq([ existing_chunk.content ])
    end

    it "does not embed" do
      perform
      expect(RubyLLM).not_to have_received(:embed)
    end

    it "does not summarize" do
      perform
      expect(DocumentSummarizer).not_to have_received(:new)
    end

    it "does not contextualize" do
      perform
      expect(DocumentContextualizer).not_to have_received(:new)
    end

    context "when the document is pending and retries are exhausted" do
      before do
        document.update_columns(status: "pending")
        allow(RubyLLM).to receive(:embed).and_raise(StandardError, "embedding failed")
        job.exception_executions = { standard_error_key => 2 }
      end

      it "does not mark the document failed" do
        suppress(StandardError) { perform }
        expect(document.reload.status).to eq("pending")
      end
    end

    context "when the file is replaced during embedding" do
      let(:blob_id) { document.file.blob.id }
      let(:new_file) { { io: StringIO.new(""), filename: "new.pdf", content_type: "application/pdf" } }

      before do
        allow(RubyLLM).to receive(:embed) do
          document.file.attach(new_file)
          instance_double(RubyLLM::Embedding, vectors: vectors)
        end
      end

      it "leaves the chunks unchanged" do
        perform
        expect(document.document_chunks.reload.map(&:content)).to eq([ existing_chunk.content ])
      end

      it "does not mark the document processed" do
        perform
        expect(document.reload.status).to eq("pending")
      end

      it "does not summarize" do
        perform
        expect(DocumentSummarizer).not_to have_received(:new)
      end

      it "does not contextualize" do
        perform
        expect(DocumentContextualizer).not_to have_received(:new)
      end
    end

    context "when the file is replaced during contextualization" do
      let(:blob_id) { document.file.blob.id }
      let(:new_file) { { io: StringIO.new(""), filename: "new.pdf", content_type: "application/pdf" } }
      let(:replace_file) { -> { document.file.attach(new_file) } }

      before do
        allow(contextualizer).to receive(:call) { replace_file.call }
      end

      it "does not mark the document processed" do
        perform
        expect(document.reload.status).to eq("pending")
      end

      context "when contextualization then fails until retries are exhausted" do
        before do
          allow(contextualizer).to receive(:call) do
            replace_file.call
            raise StandardError, "context failed"
          end
        end

        it "does not mark the document processed or failed" do
          suppress(Minitest::UnexpectedError) { perform_enqueued_jobs { perform } }
          expect(document.reload.status).to eq("pending")
        end
      end
    end

    context "when the file is replaced while summarizing" do
      let(:blob_id) { document.file.blob.id }
      let(:new_file) { { io: StringIO.new(""), filename: "new.pdf", content_type: "application/pdf" } }

      before do
        allow(summarizer).to receive(:call) do
          document.file.attach(new_file)
          summary_result
        end
      end

      it "does not overwrite the summary" do
        perform
        expect(document.reload.summary).to be_nil
      end

      it "does not overwrite the key points" do
        perform
        expect(document.reload.key_points).to eq([])
      end

      it "does not contextualize" do
        perform
        expect(DocumentContextualizer).not_to have_received(:new)
      end
    end
  end

  describe "extraction fallback" do
    let(:extraction_error) { StandardError.new("LLM down") }
    let(:plain_text_extractor) { instance_double(PdfPlainTextExtractor, call: content) }

    before do
      allow(extractor).to receive(:call).and_raise(extraction_error)
      allow(PdfPlainTextExtractor).to receive(:new).and_return(plain_text_extractor)
    end

    context "when markdown extraction fails before retries are exhausted" do
      it "enqueues a retry of markdown extraction" do
        expect { perform }.to have_enqueued_job(described_class)
      end

      it "keeps the document processing" do
        perform
        expect(document.reload.status).to eq(processing_status)
      end
    end

    context "when markdown extraction exhausts StandardError retries" do
      before { job.exception_executions = { standard_error_key => 2 } }

      it "enqueues a plain-text fallback job instead of failing" do
        expect { suppress(StandardError) { perform } }
          .to have_enqueued_job(described_class).with(document_id, blob_id, extraction: described_class::PLAIN_TEXT_EXTRACTION)
      end

      it "keeps the document processing" do
        suppress(StandardError) { perform }
        expect(document.reload.status).to eq(processing_status)
      end
    end

    context "when running in plain-text fallback mode" do
      let(:job) { described_class.new(document_id, blob_id, extraction: described_class::PLAIN_TEXT_EXTRACTION) }

      it "uses PdfPlainTextExtractor and completes processing" do
        perform
        expect(PdfPlainTextExtractor).to have_received(:new).with(document).once
        expect(document.reload.status).to eq("processed")
      end

      context "when plain-text fallback also exhausts retries" do
        before do
          allow(plain_text_extractor).to receive(:call).and_raise(extraction_error)
          job.exception_executions = { standard_error_key => 2 }
        end

        it "marks the document failed with processing_error" do
          suppress(StandardError) { perform }
          expect(document.reload).to have_attributes(status: "failed", failure_reason: expected_failure_reason)
        end
      end
    end
  end

  describe "document broadcasts" do
    let(:observed_statuses) { [] }
    let(:events) { [] }

    before do
      allow(DocumentBroadcaster).to receive(:status) { observed_statuses << document.reload.status }
      allow(DocumentBroadcaster).to receive(:summary) { events << :summary }
      allow(contextualizer).to receive(:call) { events << :contextualize }
    end

    context "when the document is processed end to end" do
      it "broadcasts processing then processed after each commit" do
        perform
        expect(observed_statuses).to eq(%w[processing processed])
      end

      it "broadcasts the summary before contextualizing" do
        perform
        expect(events).to eq(%i[summary contextualize])
      end
    end

    context "when the extracted text is blank" do
      let(:content) { "" }
      let(:chunks) { [] }

      it "broadcasts processing then failed" do
        perform
        expect(observed_statuses).to eq(%w[processing failed])
      end

      it "broadcasts the summary so the placeholder disappears" do
        perform
        expect(events).to eq(%i[summary])
      end
    end

    context "when the document is not found" do
      let(:document_id) { -1 }
      let(:blob_id) { 0 }

      it "does not broadcast" do
        perform
        expect(DocumentBroadcaster).not_to have_received(:status)
      end
    end

    context "when the blob is stale" do
      let(:blob_id) { document.file.blob.id + 1 }

      it "does not broadcast" do
        perform
        expect(DocumentBroadcaster).not_to have_received(:status)
      end
    end

    context "when the job is discarded after chunking" do
      before { allow(contextualizer).to receive(:call).and_raise(StandardError, "context failed") }

      it "broadcasts the document as processed" do
        suppress(Minitest::UnexpectedError) { perform_enqueued_jobs { perform } }
        expect(observed_statuses.last).to eq("processed")
      end
    end

    context "when the job is discarded before chunking" do
      before do
        allow(RubyLLM).to receive(:embed).and_raise(StandardError, "embedding failed")
        job.exception_executions = { standard_error_key => 2 }
      end

      it "broadcasts the document as failed" do
        suppress(StandardError) { perform }
        expect(observed_statuses.last).to eq("failed")
      end

      it "broadcasts the summary so the placeholder disappears" do
        suppress(StandardError) { perform }
        expect(events).to eq(%i[summary])
      end
    end

    context "when markdown extraction falls back to plain text" do
      before do
        allow(extractor).to receive(:call).and_raise(StandardError, "LLM down")
        job.exception_executions = { standard_error_key => 2 }
      end

      it "broadcasts nothing beyond the processing start" do
        suppress(StandardError) { perform }
        expect(observed_statuses).to eq(%w[processing])
      end
    end
  end

  describe "concurrency limit" do
    it "limits concurrency to one job per document" do
      expect(described_class.concurrency_limit).to eq(1)
    end

    it "keys concurrency by document id" do
      expect(job.concurrency_key).to eq("#{described_class.name}/#{document_id}")
    end
  end
end
