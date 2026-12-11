# frozen_string_literal: true

require "rails_helper"

RSpec.describe GenerateChunkContextsJob, type: :job do
  describe "#perform" do
    subject(:perform) { job.perform(document_id) }

    let(:job) { described_class.new }
    let(:document) { create(:document, status: document_status, summary: document_summary) }
    let(:document_id) { document.id }
    let(:document_status) { :processed }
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

    [ nil, "", DocumentSummarizer::SUMMARY_UNAVAILABLE ].each do |summary|
      context "when document summary is #{summary.inspect}" do
        let(:document_summary) { summary }

        it "does not raise" do
          expect { perform }.not_to raise_error
        end

        it "calls DocumentContextualizer" do
          perform
          expect(DocumentContextualizer).to have_received(:new).with(document)
        end
      end
    end

    context "when document summary is present" do
      it "calls DocumentContextualizer with the document" do
        perform
        expect(DocumentContextualizer).to have_received(:new).with(document)
      end
    end

    %i[processing pending processed].each do |status|
      context "when document is #{status}" do
        let(:document_status) { status }

        it "does not change the document status" do
          expect { perform }.not_to change { document.reload.status }
        end
      end
    end
  end

  describe "retry exhaustion" do
    # The test adapter cannot drive :exponential_backoff, so call GIVE_UP directly.
    subject(:give_up) { described_class::GIVE_UP.call(job_double, RubyLLM::RateLimitError.new) }

    let(:document) { create(:document, status: :pending) }
    let(:job_double) { instance_double(described_class, arguments: [ document.id ]) }

    before { allow(Rails.logger).to receive(:warn) }

    it "logs a warning" do
      give_up
      expect(Rails.logger).to have_received(:warn).with(a_string_including("retries exhausted"))
    end

    it "does not change the document status" do
      expect { give_up }.not_to change { document.reload.status }
    end
  end
end
