# frozen_string_literal: true

require "rails_helper"

RSpec.describe Document, type: :model do
  subject(:document) { build(:document) }

  it { is_expected.to be_valid }

  describe "#title" do
    subject(:document) { build(:document, title: title) }

    let(:title) { "My Document" }
    let(:filename_title) { "Sample" }

    describe "on create" do
      context "when blank with a valid file" do
        let(:title) { "" }

        it "gets the filename title and the auto_title flag" do
          document.save!
          expect(document).to have_attributes(title: filename_title, auto_title: true)
        end
      end

      context "when whitespace only" do
        let(:title) { "   " }

        it "is treated as blank" do
          document.save!
          expect(document).to have_attributes(title: filename_title, auto_title: true)
        end
      end

      context "when explicit" do
        it "is kept and auto_title stays false" do
          document.save!
          expect(document).to have_attributes(title: title, auto_title: false)
        end
      end

      context "when blank and the create is invalid" do
        subject(:document) { build(:document, :without_file, title: "") }

        before { document.save }

        it "is invalid" do
          expect(document).not_to be_valid
        end

        it "keeps the title blank" do
          expect(document.title).to be_blank
        end

        it "keeps auto_title false" do
          expect(document.auto_title).to be(false)
        end
      end
    end

    describe "on update" do
      subject(:document) { create(:document, :auto_title) }

      it "defaults auto_title to true after a blank create" do
        expect(document.auto_title).to be(true)
      end

      context "when blank" do
        let(:expected_error) { "can't be blank" }

        before { document.title = "" }

        it "is invalid" do
          document.valid?
          expect(document.errors[:title]).to include(expected_error)
        end
      end

      context "when the title changes" do
        let(:new_title) { "My own title" }

        it "clears auto_title" do
          document.update!(title: new_title)
          expect(document.auto_title).to be(false)
        end
      end

      context "when the title is unchanged" do
        it "keeps auto_title" do
          document.update!(status: :processing)
          expect(document.auto_title).to be(true)
        end
      end
    end

    describe "auto_title default" do
      it "is false" do
        expect(Document.new.auto_title).to be(false)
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

  describe "job enqueueing" do
    let(:file) { Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/files/sample.pdf"), "application/pdf") }

    it "does not enqueue a job when a file is attached on create" do
      expect { create(:document, file: file) }.not_to have_enqueued_job
    end

    it "defaults key_points and entities to empty arrays" do
      expect(create(:document)).to have_attributes(key_points: [], entities: [])
    end

    context "when a file is replaced on update" do
      let!(:document) { create(:document) }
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

      it "clears the key points" do
        document.update_column(:key_points, [ "Old point" ])
        document.update!(file: new_file)
        expect(document.reload.key_points).to eq([])
      end

      it "clears the entities" do
        document.update_column(:entities, [ "Old entity" ])
        document.update!(file: new_file)
        expect(document.reload.entities).to eq([])
      end

      it "clears the document type" do
        document.update_column(:document_type, "contract")
        document.update!(file: new_file)
        expect(document.reload.document_type).to be_nil
      end

      it "does not enqueue a job" do
        expect { document.update!(file: new_file) }.not_to have_enqueued_job(ProcessDocumentJob)
      end
    end

    context "when only title is updated" do
      let(:document) { create(:document) }

      it "does not enqueue a job" do
        expect { document.update!(title: "New title") }.not_to have_enqueued_job
      end

      it "does not change status" do
        document.update_column(:status, "processed")
        expect { document.update!(title: "New title") }.not_to change { document.reload.status }
      end

      it "keeps the structured summary fields" do
        document.update_columns(summary: "Kept", key_points: [ "Kept point" ], entities: [ "Kept entity" ], document_type: "contract")
        document.update!(title: "New title")
        expect(document.reload).to have_attributes(summary: "Kept", key_points: [ "Kept point" ], entities: [ "Kept entity" ], document_type: "contract")
      end
    end
  end

  describe "#enqueue_processing" do
    subject(:enqueue_processing) { document.enqueue_processing }

    context "when a file is attached" do
      let(:file) { Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/files/sample.pdf"), "application/pdf") }
      let(:document) { create(:document, file: file) }

      it "enqueues ProcessDocumentJob with the document and blob ids" do
        expect { enqueue_processing }
          .to have_enqueued_job(ProcessDocumentJob).with(document.id, document.file.blob.id)
      end
    end

    context "when no file is attached" do
      let(:document) { build(:document, :without_file) }

      it "does not enqueue ProcessDocumentJob" do
        expect { enqueue_processing }.not_to have_enqueued_job(ProcessDocumentJob)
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

    let(:expected_error) { "can't be blank" }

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
      subject(:document) { build(:document, :without_file) }

      it "is not attached" do
        expect(document.file).not_to be_attached
      end

      it { is_expected.not_to be_valid }

      it "includes a blank error on file" do
        document.valid?
        expect(document.errors[:file]).to include(expected_error)
      end

      it "adds only one error on file" do
        document.valid?
        expect(document.errors[:file].size).to eq(1)
      end
    end

    describe "page count" do
      subject(:document) { build(:document, file: upload) }

      let(:upload) { fixture_file_upload("spec/fixtures/files/#{fixture}", "application/pdf") }
      let(:fixture) { "pages_100.pdf" }
      let(:expected_error) { "has too many pages (maximum is 100)" }

      context "when the PDF has more than the maximum pages" do
        let(:fixture) { "pages_101.pdf" }

        it { is_expected.not_to be_valid }

        it "includes a page count error" do
          document.valid?
          expect(document.errors[:file]).to include(expected_error)
        end

        it "does not create a document" do
          expect { document.save }.not_to change(Document, :count)
        end
      end

      context "when the PDF has exactly the maximum pages" do
        it { is_expected.to be_valid }
      end

      context "when the PDF has one page" do
        let(:fixture) { "sample.pdf" }

        it { is_expected.to be_valid }
      end

      context "when attached through an io hash" do
        let(:upload) { { io: StringIO.new(file_fixture("pages_101.pdf").binread), filename: "big.pdf", content_type: "application/pdf" } }

        it "includes a page count error" do
          document.valid?
          expect(document.errors[:file]).to include(expected_error)
        end
      end

      context "when the PDF cannot be read" do
        let(:upload) { { io: StringIO.new("hello"), filename: "bad.pdf", content_type: "application/pdf" } }

        it { is_expected.to be_valid }
      end

      context "when no file is attached" do
        subject(:document) { build(:document, :without_file) }

        it { is_expected.not_to be_valid }
      end

      context "when a stored file is replaced with too many pages" do
        subject(:document) { create(:document, file: fixture_file_upload("spec/fixtures/files/sample.pdf", "application/pdf")) }

        before { document.file = fixture_file_upload("spec/fixtures/files/pages_101.pdf", "application/pdf") }

        it "does not save the update" do
          expect(document.save).to be(false)
        end
      end

      context "when the file is removed on update" do
        subject(:document) { create(:document, file: fixture_file_upload("spec/fixtures/files/sample.pdf", "application/pdf")) }

        let(:expected_error) { "can't be blank" }

        it "does not save the update" do
          expect(document.update(file: nil)).to be(false)
        end

        it "includes a blank error on file" do
          document.update(file: nil)
          expect(document.errors[:file]).to include(expected_error)
        end
      end

      context "when only the title is updated" do
        subject(:document) { create(:document, file: fixture_file_upload("spec/fixtures/files/sample.pdf", "application/pdf")) }

        before { document }

        it "does not read the file" do
          allow(PDF::Reader).to receive(:new)
          document.update(title: "New title")
          expect(PDF::Reader).not_to have_received(:new)
        end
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
