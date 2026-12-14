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

  describe "retries" do
    subject(:perform_now) { job.perform_now }

    let(:job) { described_class.new(document.id) }
    let(:document) { create(:document) }
    let(:rate_limit_key) { "[RubyLLM::RateLimitError]" }
    let(:last_rate_limit_attempt) { 4 }
    let(:expected_log) { "retries exhausted" }
    let(:error) { RubyLLM::RateLimitError.new }

    before do
      allow(Rails.logger).to receive(:warn)
      allow(DocumentContextualizer).to receive(:new).and_raise(error)
    end

    context "when a rate limit error is raised" do
      it "enqueues a retry of the job" do
        expect { perform_now }.to have_enqueued_job(described_class)
      end

      context "when it is the last attempt" do
        before { job.exception_executions = { rate_limit_key => last_rate_limit_attempt } }

        it "logs that retries are exhausted" do
          perform_now
          expect(Rails.logger).to have_received(:warn).with(a_string_including(expected_log))
        end

        it "does not raise" do
          expect { perform_now }.not_to raise_error
        end
      end
    end

    context "when the document is missing from a collaborator" do
      let(:error) { ActiveRecord::RecordNotFound.new }

      it "does not raise" do
        expect { perform_now }.not_to raise_error
      end

      it "does not enqueue a retry" do
        expect { perform_now }.not_to have_enqueued_job(described_class)
      end
    end
  end
end
