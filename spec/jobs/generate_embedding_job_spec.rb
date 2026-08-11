# frozen_string_literal: true

require "rails_helper"

RSpec.describe GenerateEmbeddingJob, type: :job do
  describe "#perform" do
    subject(:perform) { job.perform(document_id) }

    let(:job) { described_class.new }
    let(:document) { create(:document) }
    let(:document_id) { document.id }
    let(:content) { "Hello world" }
    let(:vectors) { Array.new(1536, 0.1) }

    before do
      document.file.attach(io: StringIO.new(content), filename: "doc.txt", content_type: "text/plain")
      allow(RubyLLM).to receive(:embed).and_return(instance_double(RubyLLM::Embedding, vectors: vectors))
    end

    context "when document exists and has a file" do
      it "calls RubyLLM.embed with the file content" do
        perform
        expect(RubyLLM).to have_received(:embed).with(content)
      end

      it "saves the embedding vectors to the document" do
        perform
        expect(document.reload.embedding).to eq(vectors)
      end
    end

    context "when content exceeds the truncation limit" do
      let(:content) { "a" * 9000 }
      let(:expected_truncated) { "a" * GenerateEmbeddingJob::CONTENT_TRUNCATION_LIMIT }

      it "truncates content before embedding" do
        perform
        expect(RubyLLM).to have_received(:embed).with(expected_truncated)
      end
    end

    context "when document is not found" do
      let(:document_id) { -1 }

      it "returns without raising" do
        expect { perform }.not_to raise_error
      end

      it "does not call RubyLLM.embed" do
        perform
        expect(RubyLLM).not_to have_received(:embed)
      end
    end

    context "when the file has no content" do
      let(:content) { "" }

      it "returns without calling RubyLLM.embed" do
        perform
        expect(RubyLLM).not_to have_received(:embed)
      end
    end
  end
end
