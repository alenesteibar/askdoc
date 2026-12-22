# frozen_string_literal: true

require "rails_helper"

RSpec.describe DocumentTextExtractor do
  subject(:extractor) { described_class.new(document, client: client, splitter: splitter) }

  let(:document) { create(:document) }
  let(:client) { class_double(RubyLLM, chat: chat) }
  let(:chat) { instance_double(RubyLLM::Chat) }
  let(:splitter) { instance_double(PdfPageSplitter) }
  let(:pdf_path) { Rails.root.join("spec/fixtures/files/sample.pdf") }
  let(:pdf_bytes) { File.binread(pdf_path) }
  let(:expected_model) { LlmModels::EXTRACTION }

  describe "#call" do
    context "when no file is attached" do
      let(:document) { build(:document, :without_file) }

      it "returns an empty string" do
        expect(extractor.call).to eq("")
      end

      it "does not call the LLM client" do
        extractor.call
        expect(client).not_to have_received(:chat)
      end
    end

    context "when the PDF is malformed" do
      before do
        document.file.attach(
          io: StringIO.new("not a pdf"),
          filename: "broken.pdf",
          content_type: "application/pdf"
        )
      end

      it "returns an empty string" do
        expect(extractor.call).to eq("")
      end

      it "does not call the LLM client" do
        extractor.call
        expect(client).not_to have_received(:chat)
      end
    end

    context "when the file is a valid PDF" do
      let(:markdown_output) { "# Title\n\nParagraph text." }
      let(:response) { instance_double(RubyLLM::Message, content: markdown_output) }

      before do
        document.file.attach(
          io: StringIO.new(pdf_bytes),
          filename: "sample.pdf",
          content_type: "application/pdf"
        )
        allow(splitter).to receive(:call).with(pdf_bytes)
          .and_return([ PdfPageSplitter::Batch.new(pdf_bytes: pdf_bytes, start_page: 1) ])
        allow(chat).to receive(:ask).and_return(response)
      end

      it "extracts structured Markdown using the extraction model" do
        expect(extractor.call).to eq(markdown_output)
        expect(client).to have_received(:chat).with(model: expected_model)
      end

      it "passes the PDF as a RubyLLM attachment" do
        extractor.call
        expect(chat).to have_received(:ask).with(
          described_class::EXTRACTION_PROMPT,
          with: an_instance_of(RubyLLM::Attachment)
        )
      end

      context "when the model wraps the output in a markdown code fence" do
        let(:markdown_output) { "```markdown\n# Heading\n\nBody text.\n```" }
        let(:expected_markdown) { "# Heading\n\nBody text." }

        it "strips the outer code fence" do
          expect(extractor.call).to eq(expected_markdown)
        end
      end

      context "when the PDF is split into multiple page batches" do
        let(:batch_one) { PdfPageSplitter::Batch.new(pdf_bytes: "batch-1-bytes", start_page: 1) }
        let(:batch_two) { PdfPageSplitter::Batch.new(pdf_bytes: "batch-2-bytes", start_page: 16) }
        let(:first_response) { instance_double(RubyLLM::Message, content: "<!-- page:1 -->\n# Part 1\n\nFirst section.") }
        let(:second_response) { instance_double(RubyLLM::Message, content: "<!-- page:1 -->\n## Part 2\n\n<!-- page:2 -->\nSecond section.") }
        let(:expected_markdown) { "<!-- page:1 -->\n# Part 1\n\nFirst section.\n\n<!-- page:16 -->\n## Part 2\n\n<!-- page:17 -->\nSecond section." }

        before do
          allow(splitter).to receive(:call).with(pdf_bytes).and_return([ batch_one, batch_two ])
          allow(chat).to receive(:ask).and_return(first_response, second_response)
        end

        it "extracts each batch, offsets page markers, and joins them with a blank line" do
          expect(extractor.call).to eq(expected_markdown)
          expect(chat).to have_received(:ask).twice
        end
      end

      context "when the LLM call raises an error" do
        let(:api_error) { StandardError.new("LLM unavailable") }

        before { allow(chat).to receive(:ask).and_raise(api_error) }

        it "propagates the error for the job to retry" do
          expect { extractor.call }.to raise_error(StandardError, "LLM unavailable")
        end
      end
    end
  end
end
