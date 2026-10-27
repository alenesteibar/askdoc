# frozen_string_literal: true

require "rails_helper"

RSpec.describe GenerateChunkContextsJob, type: :job do
  describe "#perform" do
    subject(:perform) { job.perform(document_id) }

    let(:job)         { described_class.new }
    let(:document)    { create(:document, summary: document_summary) }
    let(:document_id) { document.id }
    let(:document_summary) { "A real summary." }
    let(:contextualizer) { instance_double(DocumentContextualizer, call: nil) }

    before do
      allow(DocumentContextualizer).to receive(:new).and_return(contextualizer)
    end

    context "when document is not found" do
      let(:document_id) { -1 }

      it "returns without raising" do
        expect { perform }.not_to raise_error
      end

      it "does not call DocumentContextualizer" do
        perform
        expect(DocumentContextualizer).not_to have_received(:new)
      end
    end

    context "when document summary is nil" do
      let(:document_summary) { nil }

      it "raises SummaryNotReadyError" do
        expect { perform }.to raise_error(described_class::SummaryNotReadyError)
      end
    end

    context "when document summary is an empty string" do
      let(:document_summary) { "" }

      it "raises SummaryNotReadyError" do
        expect { perform }.to raise_error(described_class::SummaryNotReadyError)
      end
    end

    context "when document summary equals SUMMARY_UNAVAILABLE" do
      let(:document_summary) { DocumentSummarizer::SUMMARY_UNAVAILABLE }

      it "does not raise SummaryNotReadyError" do
        expect { perform }.not_to raise_error
      end

      it "calls DocumentContextualizer" do
        perform
        expect(DocumentContextualizer).to have_received(:new).with(document)
      end

      it "marks the document processed" do
        perform
        expect(document.reload.status).to eq("processed")
      end
    end

    context "when document summary is present" do
      it "calls DocumentContextualizer with the document" do
        perform
        expect(DocumentContextualizer).to have_received(:new).with(document)
      end

      it "marks the document processed" do
        perform
        expect(document.reload.status).to eq("processed")
      end
    end
  end

  describe "retry exhaustion" do
    let(:expected_status) { "processed" }

    context "when SummaryNotReadyError retries are exhausted" do
      let(:document) { create(:document, status: :processing, summary: nil) }

      it "marks the document processed" do
        perform_enqueued_jobs do
          described_class.perform_later(document.id)
        end
        expect(document.reload.status).to eq(expected_status)
      end
    end

    context "when RubyLLM::RateLimitError retries are exhausted" do
      # perform_enqueued_jobs cannot drive this path: the test adapter raises
      # "Couldn't determine a delay based on :exponential_backoff" when it tries
      # to re-enqueue the job with an exponential delay. Call GIVE_UP directly
      # instead — it is the lambda passed to the retry_on block.
      let(:document) { create(:document, status: :processing, summary: "A real summary.") }
      let(:job_double) { instance_double(described_class, arguments: [ document.id ]) }

      it "marks the document processed" do
        described_class::GIVE_UP.call(job_double, RubyLLM::RateLimitError.new)
        expect(document.reload.status).to eq(expected_status)
      end
    end
  end
end
