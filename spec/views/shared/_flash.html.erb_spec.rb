# frozen_string_literal: true

require "rails_helper"

RSpec.describe "shared/_flash.html.erb", type: :view do
  subject(:rendered_html) { render partial: "shared/flash" }

  let(:parsed_html) { Nokogiri::HTML.fragment(rendered_html) }

  context "when notice is present" do
    let(:expected_notice) { "Document was successfully updated." }

    before { flash[:notice] = expected_notice }

    it "renders a dismissible status toast with the notice text" do
      toast = parsed_html.at_css('[role="status"][data-controller="flash"]')
      expect(toast).to be_present
      expect(toast.text).to include(expected_notice)
      expect(toast.at_css('button[data-action="click->flash#dismiss"]')).to be_present
    end
  end

  context "when alert is present" do
    let(:expected_alert) { "Please sign in to continue." }

    before { flash[:alert] = expected_alert }

    it "renders a dismissible alert toast with the alert text" do
      toast = parsed_html.at_css('[role="alert"][data-controller="flash"]')
      expect(toast).to be_present
      expect(toast.text).to include(expected_alert)
      expect(toast.at_css('button[data-action="click->flash#dismiss"]')).to be_present
    end
  end

  context "when no flash messages are present" do
    it "renders nothing" do
      expect(rendered_html.strip).to be_empty
    end
  end
end
