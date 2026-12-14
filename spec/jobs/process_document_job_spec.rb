# frozen_string_literal: true

require "rails_helper"

RSpec.describe ProcessDocumentJob, type: :job do
  subject(:perform) { job.perform_now }

  let(:job) { described_class.new(document_id) }
  let(:document) { create(:document) }
  let(:document_id) { document.id }
  let(:content) { "First paragraph.\n\nSecond paragraph." }
  let(:chunks) { [ "First paragraph.", "Second paragraph." ] }
  let(:chunk_text) { "First paragraph.\n\nSecond paragraph." }
  let(:vectors) { [ Array.new(1536, 0.1), Array.new(1536, 0.2) ] }
  let(:embedding_model) { "text-embedding-3-small" }
  let(:summary) { "A concise summary." }
  let(:fallback_summary) { "Could not generate summary" }
  let(:extractor) { instance_double(DocumentTextExtractor, call: content) }
  let(:summarizer) { instance_double(DocumentSummarizer, call: summary) }
  let(:contextualizer) { instance_double(DocumentContextualizer, call: nil) }
  let(:standard_error_key) { "[StandardError]" }
  let(:rate_limit_key) { "[RubyLLM::RateLimitError]" }
  let(:expected_failure_reason) { "processing_error" }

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
        expect(RubyLLM).to have_received(:embed).with(chunks, model: embedding_model).once
      end

      it "marks the document processed" do
        expect { perform }.to change { document.reload.status }.from("pending").to("processed")
      end

      it "saves the summary" do
        perform
        expect(document.reload.summary).to eq(summary)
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
      before { described_class.perform_now(document_id) }

      it "does not duplicate chunks" do
        expect { perform }.not_to change { document.document_chunks.count }
      end
    end

    context "when the document is not found" do
      let(:document_id) { -1 }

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

      it "still contextualizes the document" do
        perform
        expect(contextualizer).to have_received(:call)
      end

      it "keeps the document processed" do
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
        expect(document.reload.status).to eq("processing")
      end
    end

    context "when it is the last StandardError attempt" do
      before { job.exception_executions = { standard_error_key => 2 } }

      it "marks the document failed with processing_error" do
        suppress(StandardError) { perform }
        expect(document.reload).to have_attributes(status: "failed", failure_reason: expected_failure_reason)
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
    it "does not downgrade a processed document" do
      suppress(Minitest::UnexpectedError) { perform_enqueued_jobs { perform } }
      expect(document.reload.status).to eq("processed")
    end

    it "retries contextualization until attempts are exhausted" do
      suppress(Minitest::UnexpectedError) { perform_enqueued_jobs { perform } }
      expect(contextualizer).to have_received(:call).at_least(:twice)
    end
  end
end
