# frozen_string_literal: true

require "rails_helper"

RSpec.describe "documents/index.html.erb", type: :view do
  subject(:page) { Nokogiri::HTML.fragment(rendered) }

  let(:user) { build_stubbed(:user) }
  let(:documents) { [ document ] }
  let(:query) { nil }
  let(:document) do
    build_stubbed(
      :document,
      user: user,
      title: "Q4 Financial Report",
      status: :processed,
      document_type: "report",
      summary: "Annual recurring revenue grew 34% year over year."
    )
  end

  before do
    assign(:documents, documents)
    assign(:query, query)
    render template: "documents/index"
  end

  context "when documents are present" do
    let(:expected_document_path) { document_path(document) }
    let(:expected_type) { "Report" }
    let(:ready_status) { "Ready" }
    let(:search_controller) { "document-search" }

    it "renders each card as a link targeting the document modal turbo frame" do
      card = page.at_css("a[href='#{expected_document_path}']")
      expect(card).to be_present
      expect(card["id"]).to eq("card_document_#{document.id}")
      expect(card["data-turbo-frame"]).to eq("document_modal")
    end

    it "wires the search form to live search into the results turbo frame" do
      form = page.at_css("form[data-controller='#{search_controller}']")
      expect(form).to be_present
      expect(form["data-turbo-frame"]).to eq("documents_results")
    end

    it "renders the document title and summary" do
      expect(page.at_css("[data-document-title]").text.strip).to eq(document.title)
      expect(rendered).to include(document.summary)
    end

    it "renders the capitalized document type without a Ready status badge" do
      expect(rendered).to include(expected_type)
      expect(rendered).not_to include(ready_status)
    end

    it "does not attach the document-sync controller when no documents are in flight" do
      expect(page.at_css('[data-controller="document-sync"]')).to be_nil
    end
  end

  context "when a document is pending" do
    let(:document) { build_stubbed(:document, user: user, status: :pending) }
    let(:expected_status) { "Pending" }

    it "attaches the document-sync controller to resync once the stream connects" do
      expect(page.at_css('[data-controller="document-sync"] turbo-frame#documents_results')).to be_present
    end

    it "renders the pending status badge" do
      expect(rendered).to include(expected_status)
    end
  end

  context "when document_type is blank" do
    let(:document) { build_stubbed(:document, user: user, status: :processed, document_type: nil) }
    let(:fallback_type) { "PDF" }

    it "falls back to PDF" do
      expect(rendered).to include(fallback_type)
    end
  end

  context "when a search match chunk is present" do
    let(:query) { "retention" }
    let(:matched_excerpt) { "Net dollar retention reached 118% in Q4." }
    let(:document) do
      doc = build_stubbed(:document, user: user, status: :processed, summary: "Summary text")
      doc.best_chunk = build_stubbed(:document_chunk, document: doc, content: matched_excerpt)
      doc
    end

    it "renders the matched excerpt instead of the summary" do
      expect(rendered).to include(matched_excerpt)
      expect(rendered).not_to include(document.summary)
    end
  end

  context "when a document failed processing" do
    let(:document) do
      build_stubbed(:document, user: user, status: :failed, failure_reason: Document::FAILURE_REASONS[:no_text])
    end
    let(:expected_error) { "No text found" }

    it "renders the short failure reason" do
      expect(rendered).to include(expected_error)
    end
  end

  context "when there are no documents" do
    let(:documents) { [] }
    let(:empty_heading) { "No documents yet" }

    it "renders the empty state with an upload link" do
      expect(rendered).to include(empty_heading)
      expect(page.at_css("a[href='#{new_document_path}']")).to be_present
    end
  end

  context "when a search returns no documents" do
    let(:documents) { [] }
    let(:query) { "nonexistent" }
    let(:empty_heading) { "No matching documents" }

    it "renders the search empty state with a clear link" do
      expect(rendered).to include(empty_heading)
      expect(page.at_css("a[href='#{documents_path}']")).to be_present
    end
  end
end
