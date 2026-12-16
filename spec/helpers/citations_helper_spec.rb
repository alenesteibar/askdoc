# frozen_string_literal: true

require "rails_helper"

RSpec.describe CitationsHelper, type: :helper do
  describe "#render_message_content" do
    subject(:rendered) { helper.render_message_content(content, citations) }

    let(:document) { build_stubbed(:document, title: "NBA Report 2007") }
    let(:chunk) { build_stubbed(:document_chunk, document: document) }
    let(:citation) { build_stubbed(:message_citation, id: 42, position: 1, document_chunk: chunk) }
    let(:citations) { [ citation ] }
    let(:expected_href) { message_citation_path(citation) }
    let(:expected_frame) { CitationsHelper::CITATION_FRAME_ID }

    context "when content has matching citation markers" do
      let(:content) { "Detroit swept Orlando [1]." }

      it "replaces the marker with a clickable citation pill link" do
        expect(rendered).to include("href=\"#{expected_href}\"")
        expect(rendered).to include("class=\"citation-pill\"")
        expect(rendered).to include("data-turbo-frame=\"#{expected_frame}\"")
        expect(rendered).to include("data-citation-id=\"42\"")
        expect(rendered).not_to include("[1]")
      end
    end

    context "when content has an unmatched bracket number" do
      let(:content) { "See section [99] for details [1]." }

      it "leaves unmatched numbers as plain text and links valid ones" do
        expect(rendered).to include("[99]")
        expect(rendered).to include("href=\"#{expected_href}\"")
      end
    end

    context "when citation markers appear inside code" do
      let(:content) { "Use `items[1]` to access it:\n\n```\narray[1]\n```" }

      it "does not rewrite markers inside code or pre blocks" do
        expect(rendered).to include("<code>items[1]</code>")
        expect(rendered).to include("array[1]")
        expect(rendered).not_to include("citation-pill")
      end
    end

    context "when citations are empty" do
      let(:citations) { [] }
      let(:content) { "No sources [1]." }

      it "renders standard markdown without citation pills" do
        expect(rendered).to include("[1]")
        expect(rendered).not_to include("citation-pill")
      end
    end
  end
end
