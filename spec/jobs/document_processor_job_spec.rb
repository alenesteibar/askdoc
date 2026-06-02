# frozen_string_literal: true

require "rails_helper"

RSpec.describe DocumentProcessorJob, type: :job do
  describe "#perform" do
    subject(:perform) { job.perform(document_id) }

    let(:job) { described_class.new }
    let(:document) { create(:document) }
    let(:document_id) { document.id }

    context "when document exists" do
      let(:recorded_statuses) { [] }

      before do
        allow(job).to receive(:simulate_processing) { recorded_statuses << document.reload.status }
      end

      it "sets status to processing before processed" do
        perform
        expect(recorded_statuses).to include("processing")
      end

      it "transitions status to processed" do
        perform
        expect(document.reload.status).to eq("processed")
      end
    end

    context "when an error occurs during processing" do
      before { allow(job).to receive(:simulate_processing).and_raise(StandardError, "Boom") }

      it "sets status to failed" do
        perform rescue nil
        expect(document.reload.status).to eq("failed")
      end

      it "re-raises the error" do
        expect { perform }.to raise_error(StandardError)
      end
    end

    context "when document is not found" do
      let(:document_id) { -1 }

      it "returns without raising" do
        expect { perform }.not_to raise_error
      end
    end
  end
end
