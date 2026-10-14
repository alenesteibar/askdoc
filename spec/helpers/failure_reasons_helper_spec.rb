# frozen_string_literal: true

require "rails_helper"

RSpec.describe FailureReasonsHelper, type: :helper do
  describe "#message_failure_text" do
    subject(:text) { helper.message_failure_text(message) }

    let(:expected_timeout_text)   { "The answer took too long. Please try asking again." }
    let(:expected_llm_error_text) { "Something went wrong. Please try again." }
    let(:expected_default_text)   { "Something went wrong." }

    context "when failure_reason is timeout" do
      let(:message) { build(:message, :failed, failure_reason: "timeout") }

      it { is_expected.to eq(expected_timeout_text) }
    end

    context "when failure_reason is llm_error" do
      let(:message) { build(:message, :failed, failure_reason: "llm_error") }

      it { is_expected.to eq(expected_llm_error_text) }
    end

    context "when failure_reason is nil" do
      let(:message) { build(:message, :failed, failure_reason: nil) }

      it { is_expected.to eq(expected_default_text) }
    end

    context "when failure_reason is an unrecognized value" do
      let(:message) { build(:message, :failed, failure_reason: "unknown") }

      it { is_expected.to eq(expected_default_text) }
    end
  end

  describe "#document_failure_text" do
    subject(:text) { helper.document_failure_text(document) }

    let(:expected_no_text_text)          { "No text could be extracted. Scanned PDFs require OCR, which is not supported." }
    let(:expected_processing_error_text) { "Something went wrong while processing. Please try re-uploading." }
    let(:expected_default_text)          { "Processing failed. Please try re-uploading." }

    context "when failure_reason is no_text" do
      let(:document) { build(:document, status: "failed", failure_reason: "no_text") }

      it { is_expected.to eq(expected_no_text_text) }
    end

    context "when failure_reason is processing_error" do
      let(:document) { build(:document, status: "failed", failure_reason: "processing_error") }

      it { is_expected.to eq(expected_processing_error_text) }
    end

    context "when failure_reason is nil" do
      let(:document) { build(:document, status: "failed", failure_reason: nil) }

      it { is_expected.to eq(expected_default_text) }
    end

    context "when failure_reason is an unrecognized value" do
      let(:document) { build(:document, status: "failed", failure_reason: "unknown") }

      it { is_expected.to eq(expected_default_text) }
    end
  end

  describe "#document_failure_short_text" do
    subject(:text) { helper.document_failure_short_text(document) }

    let(:expected_no_text_short)          { "No text found" }
    let(:expected_processing_error_short) { "Processing error" }
    let(:expected_default_short)          { "Failed" }

    context "when failure_reason is no_text" do
      let(:document) { build(:document, status: "failed", failure_reason: "no_text") }

      it { is_expected.to eq(expected_no_text_short) }
    end

    context "when failure_reason is processing_error" do
      let(:document) { build(:document, status: "failed", failure_reason: "processing_error") }

      it { is_expected.to eq(expected_processing_error_short) }
    end

    context "when failure_reason is nil" do
      let(:document) { build(:document, status: "failed", failure_reason: nil) }

      it { is_expected.to eq(expected_default_short) }
    end

    context "when failure_reason is an unrecognized value" do
      let(:document) { build(:document, status: "failed", failure_reason: "unknown") }

      it { is_expected.to eq(expected_default_short) }
    end
  end
end
