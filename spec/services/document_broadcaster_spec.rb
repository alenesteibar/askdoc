# frozen_string_literal: true

require "rails_helper"

RSpec.describe DocumentBroadcaster do
  let(:document) { create(:document, :summarized, status: :processed) }
  let(:stream) { described_class.stream_name(document.user) }

  describe ".stream_name" do
    subject(:stream_name) { described_class.stream_name(document.user) }

    let(:expected_stream) { "user_#{document.user.id}_documents" }

    it "returns the per-user documents stream name" do
      expect(stream_name).to eq(expected_stream)
    end
  end

  describe ".status" do
    subject(:broadcast) { described_class.status(document) }

    let(:expected_card_target) { "card_document_#{document.id}" }
    let(:expected_status_target) { "detail_status_document_#{document.id}" }
    let(:expected_summary_target) { "detail_summary_document_#{document.id}" }
    let(:expected_label) { "Ready" }

    it "replaces the document card target" do
      expect { broadcast }.to have_broadcasted_to(stream).with(a_string_including(expected_card_target)).at_least(:once)
    end

    it "updates the detail status target" do
      expect { broadcast }.to have_broadcasted_to(stream).with(a_string_including(expected_status_target)).at_least(:once)
    end

    it "updates the detail summary target" do
      expect { broadcast }.to have_broadcasted_to(stream).with(a_string_including(expected_summary_target)).at_least(:once)
    end

    it "renders the status label" do
      expect { broadcast }.to have_broadcasted_to(stream).with(a_string_including(expected_label)).at_least(:once)
    end

    context "when the document failed" do
      let(:document) { create(:document, status: :failed, failure_reason: Document::FAILURE_REASONS[:no_text]) }
      let(:expected_text) { "No text could be extracted. Scanned PDFs require OCR, which is not supported." }

      it "renders the failure explanation" do
        expect { broadcast }.to have_broadcasted_to(stream).with(a_string_including(expected_text)).at_least(:once)
      end
    end

    context "when the broadcast raises" do
      let(:error_message) { "cable unavailable" }
      let(:expected_log) { "StandardError (#{error_message}): broadcast failed for document #{document.id}" }

      before do
        allow(Turbo::StreamsChannel).to receive(:broadcast_replace_to).and_raise(StandardError, error_message)
        allow(Turbo::StreamsChannel).to receive(:broadcast_update_to).and_raise(StandardError, error_message)
        allow(Rails.logger).to receive(:warn)
      end

      it "logs a warning instead of raising" do
        broadcast
        expect(Rails.logger).to have_received(:warn).with(a_string_including(expected_log)).at_least(:once)
      end
    end
  end

  describe ".summary" do
    subject(:broadcast) { described_class.summary(document) }

    let(:expected_card_target) { "card_document_#{document.id}" }
    let(:expected_summary_target) { "detail_summary_document_#{document.id}" }
    let(:expected_entities_target) { "detail_entities_document_#{document.id}" }
    let(:expected_summary) { "A short overview." }
    let(:expected_entity) { document.entities.first }

    it "replaces the document card target" do
      expect { broadcast }.to have_broadcasted_to(stream).with(a_string_including(expected_card_target)).at_least(:once)
    end

    it "updates the detail summary target" do
      expect { broadcast }.to have_broadcasted_to(stream).with(a_string_including(expected_summary_target)).at_least(:once)
    end

    it "updates the detail entities target" do
      expect { broadcast }.to have_broadcasted_to(stream).with(a_string_including(expected_entities_target)).at_least(:once)
    end

    it "renders the summary" do
      expect { broadcast }.to have_broadcasted_to(stream).with(a_string_including(expected_summary)).at_least(:once)
    end

    it "renders the entities" do
      expect { broadcast }.to have_broadcasted_to(stream).with(a_string_including(expected_entity)).at_least(:once)
    end
  end
end
