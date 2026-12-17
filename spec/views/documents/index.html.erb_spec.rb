# frozen_string_literal: true

require "rails_helper"

RSpec.describe "documents/index.html.erb", type: :view do
  subject(:rendered_html) { render }

  let(:document) { build_stubbed(:document) }
  let(:parsed_html) { Nokogiri::HTML.fragment(rendered_html) }

  before do
    assign(:user, document.user)
    assign(:documents, [ document ])
    assign(:query, nil)
  end

  describe "stable DOM ids" do
    %i[title row_status].each do |target|
      it "renders the #{target} target" do
        expect(parsed_html.at_css("##{ActionView::RecordIdentifier.dom_id(document, target)}")).to be_present
      end
    end
  end

  describe "live updates" do
    let(:expected_stream_name) { Turbo::StreamsChannel.signed_stream_name("user_#{document.user.id}_documents") }

    it "subscribes to the user documents stream" do
      expect(parsed_html.at_css("turbo-cable-stream-source")["signed-stream-name"]).to eq(expected_stream_name)
    end
  end
end
