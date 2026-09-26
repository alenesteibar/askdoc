# frozen_string_literal: true

require "rails_helper"

RSpec.describe ChunkDocumentJob, type: :job do
  describe "#perform" do
    subject(:perform) { job.perform(document_id) }

    let(:job) { described_class.new }
    let(:document) { create(:document) }
    let(:document_id) { document.id }
    let(:content) { "First paragraph.\n\nSecond paragraph." }
    let(:chunks) { [ "First paragraph.", "Second paragraph." ] }
    let(:vectors) { [ Array.new(1536, 0.1), Array.new(1536, 0.2) ] }
    let(:embedding) { instance_double(RubyLLM::Embedding, vectors: vectors) }

    before do
      document.file.attach(io: StringIO.new(content), filename: "doc.txt", content_type: "text/plain")
      allow(TextChunker).to receive(:new).with(content).and_return(instance_double(TextChunker, call: chunks))
      allow(RubyLLM).to receive(:embed).with(chunks).and_return(embedding)
    end

    context "when document exists and has a file" do
      it "embeds all chunks in a single batch call" do
        perform
        expect(RubyLLM).to have_received(:embed).with(chunks).once
      end

      it "creates a document chunk for each piece of content" do
        perform
        expect(document.document_chunks.count).to eq(chunks.length)
      end

      it "saves chunks with the correct content" do
        perform
        expect(document.document_chunks.map(&:content)).to eq(chunks)
      end

      it "assigns zero-indexed positions in order" do
        perform
        expect(document.document_chunks.map(&:position)).to eq([ 0, 1 ])
      end

      it "saves the embedding vector for each chunk" do
        perform
        expect(document.document_chunks.map(&:embedding)).to eq(vectors)
      end

      it "transitions status from pending to processed" do
        expect { perform }.to change { document.reload.status }.from("pending").to("processed")
      end

      it "sets status to processing before marking processed" do
        processing_status = nil
        allow(job).to receive(:replace_chunks).and_wrap_original do |orig, *args|
          processing_status = document.reload.status
          orig.call(*args)
        end
        perform
        expect(processing_status).to eq("processing")
      end
    end

    context "when the job runs twice" do
      before { perform }

      it "replaces existing chunks rather than duplicating them" do
        expect { perform }.not_to change { document.document_chunks.count }
      end

      it "leaves the same chunk content after the second run" do
        perform
        expect(document.document_chunks.map(&:content)).to eq(chunks)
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

      it "does not create any chunks" do
        perform
        expect(document.document_chunks).to be_empty
      end

      it "sets status to failed" do
        expect { perform }.to change { document.reload.status }.from("pending").to("failed")
      end
    end

    context "when TextChunker returns no chunks" do
      before do
        allow(TextChunker).to receive(:new).with(content).and_return(instance_double(TextChunker, call: []))
      end

      it "returns without calling RubyLLM.embed" do
        perform
        expect(RubyLLM).not_to have_received(:embed)
      end

      it "does not create any chunks" do
        perform
        expect(document.document_chunks).to be_empty
      end

      it "sets status to failed" do
        expect { perform }.to change { document.reload.status }.from("pending").to("failed")
      end
    end

    context "when RubyLLM raises a StandardError" do
      before { allow(RubyLLM).to receive(:embed).and_raise(StandardError, "embedding failed") }

      it "sets status to failed" do
        suppress(StandardError) { perform }
        expect(document.reload.status).to eq("failed")
      end

      it "re-raises the error" do
        expect { perform }.to raise_error(StandardError, "embedding failed")
      end
    end

    context "when the PDF is malformed" do
      let(:extractor) { instance_double(DocumentTextExtractor) }

      before do
        allow(DocumentTextExtractor).to receive(:new).and_return(extractor)
        allow(extractor).to receive(:call).and_raise(PDF::Reader::MalformedPDFError)
      end

      it "sets status to failed" do
        suppress(PDF::Reader::MalformedPDFError) { perform }
        expect(document.reload.status).to eq("failed")
      end

      it "raises the error for the queue to discard" do
        expect { perform }.to raise_error(PDF::Reader::MalformedPDFError)
      end
    end
  end
end
