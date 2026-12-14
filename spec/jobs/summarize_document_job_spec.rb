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

  describe "retries" do
    subject(:perform_now) { job.perform_now }

    let(:job) { described_class.new(document.id) }
    let(:document) { create(:document, summary: nil) }
    let(:standard_error_key) { "[StandardError]" }
    let(:rate_limit_key) { "[RubyLLM::RateLimitError]" }
    let(:expected_summary) { "Could not generate summary" }
    let(:error) { StandardError.new("llm failed") }

    before do
      allow(DocumentTextExtractor).to receive(:new).and_return(instance_double(DocumentTextExtractor, call: "Some text."))
      allow(DocumentSummarizer).to receive(:new).and_raise(error)
    end

    context "when a StandardError is raised" do
      it "enqueues a retry of the job" do
        expect { perform_now }.to have_enqueued_job(described_class)
      end

      context "when it is the last attempt" do
        before { job.exception_executions = { standard_error_key => 2 } }

        it "stores the unavailable summary" do
          perform_now
          expect(document.reload.summary).to eq(expected_summary)
        end

        it "enqueues GenerateChunkContextsJob" do
          expect { perform_now }.to have_enqueued_job(GenerateChunkContextsJob).with(document.id)
        end
      end
    end

    context "when a rate limit error is raised after earlier StandardError retries" do
      let(:error) { RubyLLM::RateLimitError.new }

      before { job.exception_executions = { standard_error_key => 2, rate_limit_key => 2 } }

      it "uses the rate limit handler and enqueues a retry" do
        expect { perform_now }.to have_enqueued_job(described_class)
      end

      it "does not store the fallback summary" do
        perform_now
        expect(document.reload.summary).to be_nil
      end
    end

    context "when a rate limit error is raised on the last attempt" do
      let(:error) { RubyLLM::RateLimitError.new }

      before { job.exception_executions = { rate_limit_key => 4 } }

      it "stores the unavailable summary" do
        perform_now
        expect(document.reload.summary).to eq(expected_summary)
      end

      it "enqueues GenerateChunkContextsJob" do
        expect { perform_now }.to have_enqueued_job(GenerateChunkContextsJob).with(document.id)
      end
    end

    context "when the document is missing from a collaborator" do
      let(:error) { ActiveRecord::RecordNotFound.new }

      it "does not raise" do
        expect { perform_now }.not_to raise_error
      end

      it "does not enqueue anything" do
        expect { perform_now }.not_to have_enqueued_job
      end
    end
  end
end
