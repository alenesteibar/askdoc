# frozen_string_literal: true

require "rails_helper"

RSpec.describe "documents/_form.html.erb", type: :view do
  subject(:file_input) { Nokogiri::HTML.fragment(rendered).at_css("input[type=file]") }

  let(:user) { build_stubbed(:user) }
  let(:document) { build_stubbed(:document, user: user) }

  before do
    assign(:user, user)
    assign(:document, document)
    render partial: "documents/form"
  end

  context "when the document has no file" do
    let(:document) { Document.new(user: user) }

    it { is_expected.to be_key("required") }
  end

  context "when the document already has a file" do
    it { is_expected.not_to be_key("required") }
  end

  describe "title suggestion" do
    subject(:form) { Nokogiri::HTML.fragment(rendered).at_css("form") }

    let(:suggestion_controller) { "title-suggestion" }
    let(:suggestion_action) { "document-upload:fileSelected->title-suggestion#suggest" }
    let(:clear_action) { "document-upload:fileCleared->title-suggestion#clear" }

    context "when uploading a new document" do
      let(:document) { Document.new(user: user) }
      let(:suggestion_url) { "/users/#{user.id}/documents/suggest_title" }

      it "attaches the title suggestion controller" do
        expect(form["data-controller"]).to include(suggestion_controller)
      end

      it "requests a suggestion when a file is selected" do
        expect(form["data-action"]).to include(suggestion_action)
      end

      it "clears the suggestion when the file is removed" do
        expect(form["data-action"]).to include(clear_action)
      end

      it "points the controller at the suggest_title endpoint" do
        expect(form["data-title-suggestion-url-value"]).to eq(suggestion_url)
      end
    end

    context "when editing an existing document" do
      it "does not attach the title suggestion controller" do
        expect(form["data-controller"]).not_to include(suggestion_controller)
      end

      it "does not request a suggestion when a file is selected" do
        expect(form["data-action"]).not_to include(suggestion_action)
      end
    end
  end
end
