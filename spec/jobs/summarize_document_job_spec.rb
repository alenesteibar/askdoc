# frozen_string_literal: true

require "rails_helper"

RSpec.describe SummarizeDocumentJob, type: :job do
  describe "#perform" do
    subject(:perform) { job.perform(document_id) }

    let(:job) { described_class.new }
    let(:document) { create(:document) }
    let(:document_id) { document.id }
    let(:content) { "This is a document about Ruby on Rails." }
    let(:summary) { "A concise summary." }
    let(:summarizer) { instance_double(DocumentSummarizer, call: summary) }
    let(:extractor) { instance_double(DocumentTextExtractor, call: content) }

    before do
      document.file.attach(io: StringIO.new(""), filename: "doc.pdf", content_type: "application/pdf")
      allow(DocumentTextExtractor).to receive(:new).with(document).and_return(extractor)
      allow(DocumentSummarizer).to receive(:new).and_return(summarizer)
    end

    context "when document exists and has a file" do
      it "delegates to DocumentSummarizer with the extracted content" do
        perform
        expect(DocumentSummarizer).to have_received(:new).with(content)
      end

      it "saves the summary to the document" do
        perform
        expect(document.reload.summary).to eq(summary)
      end

      it "enqueues GenerateChunkContextsJob" do
        expect { perform }.to have_enqueued_job(GenerateChunkContextsJob).with(document_id)
      end
    end

    context "when document is not found" do
      let(:document_id) { -1 }

      it "returns without raising" do
        expect { perform }.not_to raise_error
      end

      it "does not call DocumentSummarizer" do
        perform
        expect(DocumentSummarizer).not_to have_received(:new)
      end

      it "does not enqueue GenerateChunkContextsJob" do
        expect { perform }.not_to have_enqueued_job(GenerateChunkContextsJob)
      end
    end

    context "when the file has no content" do
      let(:content) { "" }
      let(:expected_summary) { "Could not generate summary" }

      it "does not call DocumentSummarizer" do
        perform
        expect(DocumentSummarizer).not_to have_received(:new)
      end

      it "sets summary to the unavailable message" do
        perform
        expect(document.reload.summary).to eq(expected_summary)
      end

      it "still enqueues GenerateChunkContextsJob" do
        expect { perform }.to have_enqueued_job(GenerateChunkContextsJob).with(document_id)
      end
    end
  end

  describe "retry exhaustion" do
    subject(:give_up) { described_class::GIVE_UP.call(job_double, RubyLLM::RateLimitError.new) }

    # The test adapter cannot drive :exponential_backoff, so call GIVE_UP directly.
    let(:document) { create(:document, summary: nil) }
    let(:document_id) { document.id }
    let(:job_double) { instance_double(described_class, arguments: [ document_id ]) }
    let(:expected_summary) { "Could not generate summary" }

    it "stores the unavailable summary" do
      give_up
      expect(document.reload.summary).to eq(expected_summary)
    end

    it "still enqueues GenerateChunkContextsJob" do
      expect { give_up }.to have_enqueued_job(GenerateChunkContextsJob).with(document_id)
    end

    context "when the document is missing" do
      let(:document_id) { -1 }

      it "does not raise" do
        expect { give_up }.not_to raise_error
      end

      it "does not enqueue GenerateChunkContextsJob" do
        expect { give_up }.not_to have_enqueued_job(GenerateChunkContextsJob)
      end
    end
  end
end
