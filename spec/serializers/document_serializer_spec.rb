# frozen_string_literal: true

require "rails_helper"

RSpec.describe DocumentSerializer do
  let(:document) { create(:document) }
  let(:url_options) { { host: "example.com", protocol: "https" } }

  subject(:serializer) { described_class.new(document, url_options) }

  describe "#as_json" do
    it "includes the document id" do
      expect(serializer.as_json[:id]).to eq(document.id)
    end

    it "includes the title" do
      expect(serializer.as_json[:title]).to eq(document.title)
    end

    it "includes the status" do
      expect(serializer.as_json[:status]).to eq(document.status)
    end

    context "when failure_reason is nil" do
      it "includes failure_reason as nil" do
        expect(serializer.as_json[:failure_reason]).to be_nil
      end
    end

    context "when failure_reason is set" do
      let(:expected_failure_reason) { "no_text" }
      let(:document) { create(:document, status: "failed", failure_reason: "no_text") }

      it "includes the failure_reason" do
        expect(serializer.as_json[:failure_reason]).to eq(expected_failure_reason)
      end
    end

    context "when no file is attached" do
      let(:document) { build(:document, :without_file) }

      it "returns nil for file_url" do
        expect(serializer.as_json[:file_url]).to be_nil
      end
    end

    context "when a file is attached" do
      let(:document) { create(:document) }
      let(:expected_host) { "example.com" }

      before do
        document.file.attach(
          io: StringIO.new("hello"),
          filename: "test.pdf",
          content_type: "application/pdf"
        )
      end

      it "returns a URL containing the host from url_options" do
        expect(serializer.as_json[:file_url]).to include(expected_host)
      end
    end
  end
end
