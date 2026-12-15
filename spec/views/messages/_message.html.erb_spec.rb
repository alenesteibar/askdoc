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
  end
end
