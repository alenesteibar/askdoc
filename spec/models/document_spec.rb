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

  describe "after_create_commit" do
    it "enqueues SummarizeDocumentJob with the document id" do
      document = create(:document)
      expect(SummarizeDocumentJob).to have_been_enqueued.with(document.id)
    end

    it "enqueues ChunkDocumentJob with the document id" do
      document = create(:document)
      expect(ChunkDocumentJob).to have_been_enqueued.with(document.id)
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
          filename: "test.txt",
          content_type: "text/plain"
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

      let(:content_type) { "text/plain" }
      let(:filename) { "doc.txt" }

      before do
        document.file.attach(io: StringIO.new("hello"), filename: filename, content_type: content_type)
      end

      context "when content type is text/plain" do
        it { is_expected.to be_valid }
      end

      context "when content type is text/markdown" do
        let(:content_type) { "text/markdown" }
        let(:filename) { "doc.md" }

        it { is_expected.to be_valid }
      end

      context "when content type is application/pdf" do
        let(:content_type) { "application/pdf" }
        let(:filename) { "doc.pdf" }

        it { is_expected.to be_valid }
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
