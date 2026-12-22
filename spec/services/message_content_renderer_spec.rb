# frozen_string_literal: true

require "rails_helper"

RSpec.describe MessageContentRenderer do
  describe "#call" do
    subject(:rendered) { described_class.new(content, citations).call }

    let(:document) { build_stubbed(:document, title: "NBA Report 2007") }
    let(:chunk) { build_stubbed(:document_chunk, document: document) }
    let(:citation) { build_stubbed(:message_citation, id: 42, position: 1, document_chunk: chunk) }
    let(:citations) { [ citation ] }
    let(:expected_href) { Rails.application.routes.url_helpers.message_citation_path(citation) }
    let(:expected_frame) { "citation-popover-frame" }

    context "when content has matching citation markers" do
      let(:content) { "Detroit swept Orlando [1]." }

      it "links the marker to the citation" do
        expect(rendered).to include("href=\"#{expected_href}\"")
      end

      it "styles the link as a citation pill" do
        expect(rendered).to include("class=\"citation-pill\"")
      end

      it "targets the citation popover frame" do
        expect(rendered).to include("data-turbo-frame=\"#{expected_frame}\"")
      end

      it "exposes the citation id" do
        expect(rendered).to include("data-citation-id=\"42\"")
      end

      it "removes the raw marker" do
        expect(rendered).not_to include("[1]")
      end

      it "returns an html_safe string" do
        expect(rendered).to be_html_safe
      end
    end

    context "when content has an unmatched bracket number" do
      let(:content) { "See section [99] for details [1]." }

      it "leaves the unmatched number as plain text" do
        expect(rendered).to include("[99]")
      end

      it "links the valid marker" do
        expect(rendered).to include("href=\"#{expected_href}\"")
      end
    end

    context "when citation markers appear inside code" do
      let(:content) { "Use `items[1]` to access it:\n\n```\narray[1]\n```" }

      it "keeps inline code untouched" do
        expect(rendered).to include("<code>items[1]</code>")
      end

      it "keeps fenced code untouched" do
        expect(rendered).to include("array[1]")
      end

      it "does not add citation pills" do
        expect(rendered).not_to include("citation-pill")
      end
    end

    context "when a marker appears inside a link" do
      let(:content) { "[see [1]](https://example.com)" }

      it "does not rewrite the marker" do
        expect(rendered).not_to include("citation-pill")
      end
    end

    context "when citations are empty" do
      let(:citations) { [] }
      let(:content) { "No sources [1]." }

      it "keeps the marker as plain text" do
        expect(rendered).to include("[1]")
      end

      it "does not add citation pills" do
        expect(rendered).not_to include("citation-pill")
      end
    end
  end
end
