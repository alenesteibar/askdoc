# frozen_string_literal: true

require "rails_helper"

RSpec.describe "conversations/_sidebar.html.erb", type: :view do
  subject(:parsed_html) { Nokogiri::HTML.fragment(rendered_html) }

  let(:user) { create(:user, name: "Alen Esteibar", email: "alen@askdoc.app") }
  let(:conversations) { [] }
  let(:documents_count) { 3 }
  let(:current_conversation) { nil }
  let(:documents_active) { false }
  let(:rendered_html) { render partial: "conversations/sidebar" }

  before do
    without_partial_double_verification do
      allow(view).to receive(:current_user).and_return(user)
      allow(view).to receive(:documents_nav_active?).and_return(documents_active)
    end
    assign(:conversations, conversations)
    assign(:documents_count, documents_count)
    assign(:conversation, current_conversation)
  end

  describe "header and primary actions" do
    it "renders the landing SVG logo, primary actions, and mobile close button" do
      expect(parsed_html.at_css("aside svg path[fill='#1E4FFF']")).to be_present
      expect(parsed_html.at_css("a[href='#{new_conversation_path}']").text).to include("New conversation")
      expect(parsed_html.at_css("a[href='#{documents_path}']").text).to include("AskDoc")
      expect(parsed_html.css("a[href='#{documents_path}']").last.text).to include("Documents", "3")
      expect(parsed_html.at_css("button[data-action='sidebar#close']")).to be_present
    end

    context "when documents_count is zero" do
      let(:documents_count) { 0 }

      it "omits the documents count badge" do
        expect(parsed_html.css("a[href='#{documents_path}']").last.text.squish).to eq("Documents")
      end
    end
  end

  describe "conversations list" do
    context "when there are no conversations" do
      it "renders the empty state" do
        expect(parsed_html.text).to include("No conversations yet")
      end
    end

    context "when there are conversations across dates" do
      let(:today_conv) { create(:conversation, user: user, title: "NBA 2020 Finals", updated_at: Time.current) }
      let(:untitled_conv) { create(:conversation, user: user, title: nil, updated_at: 2.days.ago) }
      let(:conversations) { [ today_conv, untitled_conv ] }
      let(:current_conversation) { today_conv }

      it "renders date groups, Turbo title targets, and Generating placeholder" do
        expect(parsed_html.text).to include("Today", "Previous 7 days")
        expect(parsed_html.at_css("#conversation-#{today_conv.id}-sidebar-title").text.squish).to eq("NBA 2020 Finals")
        expect(parsed_html.at_css("#conversation-#{untitled_conv.id}-sidebar-title").text).to include("Generating…")
      end
    end
  end

  describe "footer" do
    it "renders user initials, name, email tooltip, and sign out link" do
      expect(parsed_html.at_css("[title='#{user.email}']").text).to include("AE", "Alen Esteibar")
      expect(parsed_html.at_css("a[href='#{session_path}']").text).to include("Sign out")
    end
  end
end
