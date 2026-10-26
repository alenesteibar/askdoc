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
    end

    context "when document summary is present" do
      it "calls DocumentContextualizer with the document" do
        perform
        expect(DocumentContextualizer).to have_received(:new).with(document)
      end
    end
  end
end
