# frozen_string_literal: true

require "rails_helper"

RSpec.describe "documents/show.html.erb", type: :view do
  subject(:rendered_html) { render }

  let(:document) { build_stubbed(:document, :summarized) }
  let(:parsed_html) { Nokogiri::HTML.fragment(rendered_html) }
  let(:expected_summary) { "A short overview." }
  let(:expected_points) { [ "First point", "Second point" ] }
  let(:placeholder) { "Generating summary…" }

  before do
    assign(:user, document.user)
    assign(:document, document)
  end

  context "when the document has a summary and key points" do
    it "renders the summary" do
      expect(parsed_html.text).to include(expected_summary)
    end

    it "renders each key point as a list item" do
      expect(parsed_html.css("ul li").map { |li| li.text.strip }).to eq(expected_points)
    end

    it "does not render the document type" do
      expect(parsed_html.text).not_to include(document.document_type)
    end

    it "does not render the entities" do
      expect(parsed_html.text).not_to include(document.entities.first)
    end
  end

  context "when the document has no key points" do
    let(:document) { build_stubbed(:document, :summarized, key_points: []) }

    it "renders no list" do
      expect(parsed_html.at_css("ul")).to be_nil
    end
  end

  context "when the document has no summary" do
    let(:document) { build_stubbed(:document) }

    it "shows the placeholder" do
      expect(parsed_html.text).to include(placeholder)
    end
  end

  describe "stable DOM ids" do
    %i[title status summary].each do |target|
      it "renders the #{target} target" do
        expect(parsed_html.at_css("##{ActionView::RecordIdentifier.dom_id(document, target)}")).to be_present
      end
    end
  end

  context "when the document failed without a summary" do
    let(:document) { build_stubbed(:document, status: "failed", failure_reason: "no_text") }
    let(:expected_failure_text) { "No text could be extracted" }
    let(:expected_fallback) { "No summary available." }

    it "shows the failure reason" do
      expect(parsed_html.text).to include(expected_failure_text)
    end

    it "does not show the placeholder" do
      expect(parsed_html.text).not_to include(placeholder)
    end

    it "shows the fallback text" do
      expect(parsed_html.text).to include(expected_fallback)
    end
  end

  describe "live updates" do
    let(:expected_stream_name) { Turbo::StreamsChannel.signed_stream_name("user_#{document.user.id}_documents") }

    it "subscribes to the user documents stream" do
      expect(parsed_html.at_css("turbo-cable-stream-source")["signed-stream-name"]).to eq(expected_stream_name)
    end
  end
end
