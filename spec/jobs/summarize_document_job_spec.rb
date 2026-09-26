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
    let(:chat) { instance_double(RubyLLM::Chat) }
    let(:response) { instance_double(RubyLLM::Message, content: summary) }

    before do
      document.file.attach(io: StringIO.new(content), filename: "doc.txt", content_type: "text/plain")
      allow(RubyLLM).to receive(:chat).and_return(chat)
      allow(chat).to receive(:with_instructions).and_return(chat)
      allow(chat).to receive(:with_temperature).and_return(chat)
      allow(chat).to receive(:ask).and_return(response)
    end

    context "when document exists and has a file" do
      it "calls RubyLLM.chat with the configured model" do
        perform
        expect(RubyLLM).to have_received(:chat).with(model: SummarizeDocumentJob::SUMMARY_MODEL)
      end

      it "sets the system prompt" do
        perform
        expect(chat).to have_received(:with_instructions).with(SummarizeDocumentJob::SYSTEM_PROMPT)
      end

      it "sets the temperature" do
        perform
        expect(chat).to have_received(:with_temperature).with(SummarizeDocumentJob::SUMMARY_TEMPERATURE)
      end

      it "asks with the file content" do
        perform
        expect(chat).to have_received(:ask).with(content)
      end

      it "saves the response to the document's summary column" do
        perform
        expect(document.reload.summary).to eq(summary)
      end
    end

    context "when content exceeds the truncation limit" do
      let(:content) { "a" * 9000 }
      let(:expected_content) { "a" * SummarizeDocumentJob::CONTENT_TRUNCATION_LIMIT }

      it "truncates content before sending" do
        perform
        expect(chat).to have_received(:ask).with(expected_content)
      end
    end

    context "when document is not found" do
      let(:document_id) { -1 }

      it "returns without raising" do
        expect { perform }.not_to raise_error
      end

      it "does not call RubyLLM.chat" do
        perform
        expect(RubyLLM).not_to have_received(:chat)
      end
    end

    context "when the file has no content" do
      let(:content) { "" }
      let(:expected_summary) { SummarizeDocumentJob::SUMMARY_UNAVAILABLE }

      it "does not call RubyLLM.chat" do
        perform
        expect(RubyLLM).not_to have_received(:chat)
      end

      it "sets summary to the unavailable message" do
        perform
        expect(document.reload.summary).to eq(expected_summary)
      end
    end

    context "when the PDF is malformed" do
      let(:extractor) { instance_double(DocumentTextExtractor) }

      before do
        allow(DocumentTextExtractor).to receive(:new).and_return(extractor)
        allow(extractor).to receive(:call).and_raise(PDF::Reader::MalformedPDFError)
      end

      it "raises the error for the queue to discard" do
        expect { perform }.to raise_error(PDF::Reader::MalformedPDFError)
      end
    end
  end
end
