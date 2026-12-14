# frozen_string_literal: true

require "rails_helper"

RSpec.describe Document, type: :model do
  subject(:document) { build(:document) }

  it { is_expected.to be_valid }

  describe "#title" do
    subject(:document) { build(:document, title: title) }

    let(:title) { "My Document" }

    context "when absent" do
      let(:title) { nil }
      let(:expected_error) { "can't be blank" }

      it "includes a blank error" do
        document.valid?
        expect(document.errors[:title]).to include(expected_error)
      end
    end
  end

  describe "#status" do
    subject(:document) { build(:document, status: status) }

    let(:status) { "pending" }

    context "when absent" do
      let(:status) { nil }
      let(:expected_error) { "can't be blank" }

      it "includes a blank error" do
        document.valid?
        expect(document.errors[:status]).to include(expected_error)
      end
    end

    context "when set to an invalid value" do
      it "raises an ArgumentError" do
        expect { document.status = "unknown" }.to raise_error(ArgumentError)
      end
    end

    %w[pending processing processed failed].each do |value|
      context "when set to #{value}" do
        let(:status) { value }

        it { is_expected.to be_valid }
      end
    end
  end

  describe "FAILURE_REASONS" do
    let(:expected_reasons) { { no_text: "no_text", processing_error: "processing_error" } }

    it "defines the expected codes" do
      expect(Document::FAILURE_REASONS).to eq(expected_reasons)
    end
  end

  describe "#mark_failed!" do
    subject(:document) { create(:document) }

    context "with :no_text" do
      let(:expected_failure_reason) { "no_text" }

      it "sets status to failed" do
        document.mark_failed!(:no_text)
        expect(document.reload.status).to eq("failed")
      end

      it "sets failure_reason to the no_text code" do
        document.mark_failed!(:no_text)
        expect(document.reload.failure_reason).to eq(expected_failure_reason)
      end
    end

    context "with :processing_error" do
      let(:expected_failure_reason) { "processing_error" }

      it "sets status to failed" do
        document.mark_failed!(:processing_error)
        expect(document.reload.status).to eq("failed")
      end

      it "sets failure_reason to the processing_error code" do
        document.mark_failed!(:processing_error)
        expect(document.reload.failure_reason).to eq(expected_failure_reason)
      end
    end

    context "with an unknown reason" do
      it "raises KeyError" do
        expect { document.mark_failed!(:unknown_code) }.to raise_error(KeyError)
      end
    end
  end

  describe "#failure_reason auto-clear (before_save)" do
    subject(:document) { create(:document, status: "failed", failure_reason: "no_text") }

    context "when status transitions to processing" do
      it "clears failure_reason" do
        document.processing!
        expect(document.reload.failure_reason).to be_nil
      end
    end

    context "when status transitions to processed" do
      it "clears failure_reason" do
        document.processed!
        expect(document.reload.failure_reason).to be_nil
      end
    end

    context "when a file is replaced on a failed document" do
      let(:new_file) { Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/files/sample.pdf"), "application/pdf") }

      it "clears failure_reason when status resets to pending" do
        document.update!(file: new_file)
        expect(document.reload.failure_reason).to be_nil
      end
    end

    context "when status stays failed" do
      it "does not clear failure_reason" do
        document.update_columns(failure_reason: "processing_error")
        expect(document.reload.failure_reason).to eq("processing_error")
      end
    end
  end

  describe "enqueue_processing_jobs" do
    context "when a file is attached on create" do
      let(:file) { Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/files/sample.pdf"), "application/pdf") }

      it "does not enqueue SummarizeDocumentJob" do
        expect { create(:document, file: file) }.not_to have_enqueued_job(SummarizeDocumentJob)
      end

      it "enqueues ChunkDocumentJob" do
        expect { create(:document, file: file) }.to have_enqueued_job(ChunkDocumentJob)
      end
    end

    context "when no file is attached on create" do
      it "does not enqueue SummarizeDocumentJob" do
        expect { create(:document) }.not_to have_enqueued_job(SummarizeDocumentJob)
      end

      it "does not enqueue ChunkDocumentJob" do
        expect { create(:document) }.not_to have_enqueued_job(ChunkDocumentJob)
      end
    end

    context "when a file is replaced on update" do
      let(:document) { create(:document) }
      let(:new_file) { Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/files/sample.pdf"), "application/pdf") }

      it "resets status to pending" do
        document.update_column(:status, "processed")
        document.update!(file: new_file)
        expect(document.reload.status).to eq("pending")
      end

      it "clears the summary" do
        document.update_column(:summary, "Old summary")
        document.update!(file: new_file)
        expect(document.reload.summary).to be_nil
      end

      it "does not enqueue SummarizeDocumentJob" do
        expect { document.update!(file: new_file) }.not_to have_enqueued_job(SummarizeDocumentJob)
      end

      it "enqueues ChunkDocumentJob" do
        expect { document.update!(file: new_file) }.to have_enqueued_job(ChunkDocumentJob).with(document.id)
      end
    end

    context "when only title is updated" do
      let(:document) { create(:document) }

      it "does not enqueue SummarizeDocumentJob" do
        expect { document.update!(title: "New title") }.not_to have_enqueued_job(SummarizeDocumentJob)
      end

      it "does not enqueue ChunkDocumentJob" do
        expect { document.update!(title: "New title") }.not_to have_enqueued_job(ChunkDocumentJob)
      end

      it "does not change status" do
        document.update_column(:status, "processed")
        expect { document.update!(title: "New title") }.not_to change { document.reload.status }
      end
    end
  end

  describe "#best_chunk" do
    it "defaults to nil" do
      expect(document.best_chunk).to be_nil
    end

    it "can be assigned" do
      chunk = build(:document_chunk)
      document.best_chunk = chunk
      expect(document.best_chunk).to eq(chunk)
    end
  end

  describe "#user" do
    context "when absent" do
      subject(:document) { build(:document, user: nil) }

      let(:expected_error) { "must exist" }

      it "includes a blank error" do
        document.valid?
        expect(document.errors[:user]).to include(expected_error)
      end
    end
  end

  describe "#file" do
    subject(:document) { create(:document) }

    it "responds to file" do
      expect(document).to respond_to(:file)
    end

    context "when a file is attached" do
      before do
        document.file.attach(
          io: StringIO.new("content"),
          filename: "test.pdf",
          content_type: "application/pdf"
        )
      end

      it "is attached" do
        expect(document.file).to be_attached
      end
    end

    context "when no file is attached" do
      it "is not attached" do
        expect(document.file).not_to be_attached
      end
    end

    describe "content type" do
      subject(:document) { build(:document) }

      let(:content_type) { "application/pdf" }
      let(:filename) { "doc.pdf" }

      before do
        document.file.attach(io: StringIO.new("hello"), filename: filename, content_type: content_type)
      end

      context "when content type is application/pdf" do
        it { is_expected.to be_valid }
      end

      context "when content type is text/plain" do
        let(:content_type) { "text/plain" }
        let(:filename) { "doc.txt" }
        let(:expected_error) { "has an invalid content type" }

        it "includes a content type error" do
          document.valid?
          expect(document.errors[:file]).to include(expected_error)
        end
      end

      context "when content type is text/markdown" do
        let(:content_type) { "text/markdown" }
        let(:filename) { "doc.md" }
        let(:expected_error) { "has an invalid content type" }

        it "includes a content type error" do
          document.valid?
          expect(document.errors[:file]).to include(expected_error)
        end
      end

      context "when content type is not allowed" do
        let(:content_type) { "application/zip" }
        let(:filename) { "doc.zip" }
        let(:expected_error) { "has an invalid content type" }

        it "includes a content type error" do
          document.valid?
          expect(document.errors[:file]).to include(expected_error)
        end
      end
    end
  end
end
