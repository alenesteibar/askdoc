# frozen_string_literal: true

require "rails_helper"

RSpec.describe DocumentBroadcaster do
  let(:document) { create(:document, :summarized, title: "Quarterly report") }
  let(:stream) { "user_#{document.user.id}_documents" }

  describe ".stream_name" do
    it "scopes the stream to the user" do
      expect(described_class.stream_name(document.user)).to eq(stream)
    end
  end

  describe ".status" do
    subject(:broadcast) { described_class.status(document) }

    let(:expected_status_target) { "status_document_#{document.id}" }
    let(:expected_row_target) { "row_status_document_#{document.id}" }
    let(:expected_label) { "Pending" }

    it "updates the status target" do
      expect { broadcast }.to have_broadcasted_to(stream).with(a_string_including(expected_status_target)).at_least(:once)
    end

    it "updates the row status target" do
      expect { broadcast }.to have_broadcasted_to(stream).with(a_string_including(expected_row_target)).at_least(:once)
    end

    it "renders the status badge" do
      expect { broadcast }.to have_broadcasted_to(stream).with(a_string_including(expected_label)).at_least(:once)
    end

    context "when the document failed" do
      let(:document) { create(:document, status: "failed", failure_reason: "no_text") }
      let(:expected_text) { "No text could be extracted" }

      it "renders the failure text" do
        expect { broadcast }.to have_broadcasted_to(stream).with(a_string_including(expected_text)).at_least(:once)
      end
    end

    context "when the broadcast raises" do
      let(:expected_log) { "broadcast failed for document #{document.id}" }

      before { allow(Turbo::StreamsChannel).to receive(:broadcast_update_to).and_raise(StandardError) }

      it "logs a warning instead of raising" do
        allow(Rails.logger).to receive(:warn)
        broadcast
        expect(Rails.logger).to have_received(:warn).with(a_string_including(expected_log)).at_least(:once)
      end
    end
  end

  describe ".summary" do
    subject(:broadcast) { described_class.summary(document) }

    let(:expected_summary_target) { "summary_document_#{document.id}" }
    let(:expected_title_target) { "title_document_#{document.id}" }
    let(:expected_summary) { "A short overview." }
    let(:expected_title) { "Quarterly report" }

    it "updates the summary target" do
      expect { broadcast }.to have_broadcasted_to(stream).with(a_string_including(expected_summary_target)).at_least(:once)
    end

    it "updates the title target" do
      expect { broadcast }.to have_broadcasted_to(stream).with(a_string_including(expected_title_target)).at_least(:once)
    end

    it "renders the summary" do
      expect { broadcast }.to have_broadcasted_to(stream).with(a_string_including(expected_summary)).at_least(:once)
    end

    it "renders the title" do
      expect { broadcast }.to have_broadcasted_to(stream).with(a_string_including(expected_title)).at_least(:once)
    end
  end
end
