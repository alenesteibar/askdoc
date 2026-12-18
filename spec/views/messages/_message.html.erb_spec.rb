# frozen_string_literal: true

require "rails_helper"

RSpec.describe "messages/_message.html.erb", type: :view do
  subject(:rendered_html) { render partial: "messages/message", locals: { message: message } }

  let(:message) { build_stubbed(:message, trait) }
  let(:parsed_html) { Nokogiri::HTML.fragment(rendered_html) }

  context "when the assistant message is pending" do
    let(:trait) { :pending }

    it "renders a div.markdown streaming content target alongside the indicator" do
      expect(parsed_html.at_css('div.markdown[data-message-stream-target="content"]')).to be_present
      expect(parsed_html.at_css('span[data-message-stream-target="content"]')).to be_nil
      expect(parsed_html.at_css('[data-message-stream-target="indicator"]')&.text).to eq("Generating…")
    end
  end

  context "when the assistant message is streaming" do
    let(:trait) { :streaming }

    it "renders a div.markdown streaming content target alongside the indicator" do
      expect(parsed_html.at_css('div.markdown[data-message-stream-target="content"]')).to be_present
      expect(parsed_html.at_css('span[data-message-stream-target="content"]')).to be_nil
      expect(parsed_html.at_css('[data-message-stream-target="indicator"]')&.text).to eq("Generating…")
    end
  end

  context "when the assistant message is complete" do
    let(:message) { create(:message, :complete, content: "**Done**") }

    it "renders the finalized markdown inside div.markdown without streaming targets" do
      expect(parsed_html.at_css("div.markdown strong")&.text).to eq("Done")
      expect(parsed_html.at_css('[data-message-stream-target="content"]')).to be_nil
      expect(parsed_html.at_css('[data-message-stream-target="indicator"]')).to be_nil
    end

    context "when the message has citations from the same and different documents" do
      let(:user) { message.conversation.user }
      let(:first_document) { create(:document, user: user, status: :processed, title: "NBA Report 2026") }
      let(:second_document) { create(:document, user: user, status: :processed, title: "Playoffs Stats") }
      let(:first_chunk) { create(:document_chunk, document: first_document, position: 0) }
      let(:second_chunk) { create(:document_chunk, document: first_document, position: 1) }
      let(:third_chunk) { create(:document_chunk, document: second_document, position: 0) }
      let!(:first_citation) { create(:message_citation, message: message, document_chunk: first_chunk, position: 1) }
      let!(:second_citation) { create(:message_citation, message: message, document_chunk: second_chunk, position: 2) }
      let!(:third_citation) { create(:message_citation, message: message, document_chunk: third_chunk, position: 3) }

      it "groups citations by document with citation links and a document link" do
        groups = parsed_html.css("[data-citation-source-group]")
        expect(groups.size).to eq(2)

        first_group_nums = groups[0].css("a[data-citation-id]").map { |a| [ a.text.strip, a["href"] ] }
        expect(first_group_nums).to eq([
          [ "1", message_citation_path(first_citation) ],
          [ "2", message_citation_path(second_citation) ]
        ])
        expect(groups[0].at_css("a:not([data-citation-id])")["href"]).to eq(user_document_path(user, first_document))
        expect(groups[0].at_css("a:not([data-citation-id])")["data-turbo-frame"]).to eq("document_modal")
        expect(groups[0].at_css("a:not([data-citation-id])").text.strip).to eq(first_document.title)

        second_group_nums = groups[1].css("a[data-citation-id]").map { |a| [ a.text.strip, a["href"] ] }
        expect(second_group_nums).to eq([ [ "3", message_citation_path(third_citation) ] ])
        expect(groups[1].at_css("a:not([data-citation-id])")["href"]).to eq(user_document_path(user, second_document))
        expect(groups[1].at_css("a:not([data-citation-id])")["data-turbo-frame"]).to eq("document_modal")
      end
    end
  end
end
