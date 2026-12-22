# frozen_string_literal: true

require "rails_helper"

RSpec.describe "documents/show.html.erb", type: :view do
  subject(:rendered_html) { render }

  let(:document) { build_stubbed(:document, :summarized, status: :processed) }
  let(:parsed_html) { Nokogiri::HTML.fragment(rendered_html) }
  let(:expected_summary) { "A short overview." }
  let(:expected_points) { [ "First point", "Second point" ] }
  let(:pending_placeholder) { "Waiting in processing queue…" }
  let(:processing_placeholder) { "Extracting text and generating summary…" }

  before do
    assign(:document, document)
  end

  it "renders inside the document_modal turbo frame as a dialog" do
    expect(parsed_html.at_css("turbo-frame#document_modal [role='dialog']")).to be_present
  end

  it "renders an Open PDF link pointing to the inline file endpoint" do
    pdf_link = parsed_html.at_css("a[href='#{file_document_path(document)}']")
    expect(pdf_link).to be_present
    expect(pdf_link["target"]).to eq("_blank")
  end

  describe "scroll containment" do
    it "prevents overscroll chaining on the dialog and touch scrolling on the scrim" do
      expect(parsed_html.at_css("[role='dialog'].overscroll-none")).to be_present
      expect(parsed_html.at_css("[data-document-modal-target='scrim'].touch-none")).to be_present
    end

    it "contains overscroll within the modal's scrollable body" do
      expect(parsed_html.at_css("[data-document-modal-target='sheet'] .overflow-y-auto.overscroll-contain")).to be_present
    end
  end

  describe "live update targets" do
    let(:status_target) { "#detail_status_document_#{document.id}" }
    let(:summary_target) { "#detail_summary_document_#{document.id}" }
    let(:entities_target) { "#detail_entities_document_#{document.id}" }

    it "renders stable DOM ids for status, summary, and entities" do
      expect(parsed_html.at_css(status_target)).to be_present
      expect(parsed_html.at_css(summary_target)).to be_present
      expect(parsed_html.at_css(entities_target)).to be_present
    end
  end

  context "when the document has a summary, key points, and entities" do
    it "renders the summary" do
      expect(parsed_html.text).to include(expected_summary)
    end

    it "renders each key point as a list item" do
      expect(parsed_html.css("ul li").map { |li| li.text.strip }).to eq(expected_points)
    end

    context "when key points include a label prefix" do
      let(:document) do
        build_stubbed(:document, :summarized, status: :processed, key_points: [ "Current occupants: Alice and Bob." ])
      end
      let(:expected_bold_label) { "Current occupants:" }
      let(:expected_point_text) { "Current occupants: Alice and Bob." }

      it "renders the label inside a strong tag" do
        expect(parsed_html.at_css("ul li strong")&.text).to eq(expected_bold_label)
        expect(parsed_html.at_css("ul li").text.strip).to eq(expected_point_text)
      end
    end

    it "renders the capitalized document type" do
      expect(parsed_html.text).to include(document.document_type.capitalize)
    end

    it "renders the entities" do
      expect(parsed_html.text).to include(*document.entities)
    end
  end

  context "when the document has no key points" do
    let(:document) { build_stubbed(:document, :summarized, status: :processed, key_points: []) }

    it "renders no list" do
      expect(parsed_html.at_css("ul")).to be_nil
    end
  end

  context "when the document is pending with no summary" do
    let(:document) { build_stubbed(:document, status: :pending) }

    it "shows the pending placeholder" do
      expect(parsed_html.text).to include(pending_placeholder)
    end
  end

  context "when the document is processing with no summary" do
    let(:document) { build_stubbed(:document, status: :processing) }

    it "shows the processing placeholder" do
      expect(parsed_html.text).to include(processing_placeholder)
    end
  end

  context "when the document has failed" do
    let(:document) do
      build_stubbed(:document, status: :failed, failure_reason: Document::FAILURE_REASONS[:no_text])
    end
    let(:expected_error) { "No text could be extracted. Scanned PDFs require OCR, which is not supported." }

    it "shows the failure explanation" do
      expect(parsed_html.text).to include(expected_error)
    end
  end
end
