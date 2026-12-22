# frozen_string_literal: true

require "rails_helper"

RSpec.describe "message_citations/show.html.erb", type: :view do
  subject(:rendered_html) { render template: "message_citations/show" }

  let(:user) { create(:user) }
  let(:conversation) { create(:conversation, user: user) }
  let(:message) { create(:message, :complete, conversation: conversation) }
  let(:document) { create(:document, user: user, status: :processed, title: "NBA Report 2026") }
  let(:first_chunk) { create(:document_chunk, document: document, position: 0, content: "# Season Report") }
  let(:first_citation) { create(:message_citation, message: message, document_chunk: first_chunk, position: 1) }
  let(:citations) { [ first_citation ] }
  let(:parsed_html) { Nokogiri::HTML.fragment(rendered_html) }

  before do
    assign(:citation, first_citation)
    assign(:citations, citations)
  end

  context "when there is a single citation" do
    it "links the slide header title to the document modal and omits the carousel footer" do
      header_link = parsed_html.at_css('[data-citation-slide] a[data-turbo-frame="document_modal"]')
      expect(header_link["href"]).to eq(document_path(document))
      expect(header_link.text.strip).to eq(document.title)
      expect(parsed_html.css("[data-citation-nav-dot]")).to be_empty
    end

    it "omits the page link when page_number is nil" do
      expect(parsed_html.at_css("a[href^='#{file_document_path(document)}']")).to be_nil
    end

    context "when the chunk has a page number" do
      let(:first_chunk) { create(:document_chunk, document: document, position: 0, content: "# Season Report", page_number: 12) }
      let(:expected_href) { file_document_path(document, anchor: "page=12") }
      let(:expected_label) { "View on page 12" }

      it "renders a link to open the PDF at that page in a new tab" do
        page_link = parsed_html.at_css("a[href='#{expected_href}']")
        expect(page_link).to be_present
        expect(page_link["target"]).to eq("_blank")
        expect(page_link.text.strip).to eq(expected_label)
      end
    end
  end

  context "when there are multiple citations" do
    let(:second_chunk) { create(:document_chunk, document: document, position: 1, content: "Second chunk") }
    let(:second_citation) { create(:message_citation, message: message, document_chunk: second_chunk, position: 2) }
    let(:citations) { [ first_citation, second_citation ] }

    it "renders mobile-only carousel navigation buttons without duplicating a footer document link" do
      footer_dots = parsed_html.css(".md\\:hidden [data-citation-nav-dot]")
      expect(footer_dots.map { |dot| dot.text.strip }).to eq(%w[1 2])
      expect(parsed_html.at_css("[data-citation-doc-link]")).to be_nil
    end
  end
end
