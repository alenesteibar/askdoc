# frozen_string_literal: true

require "rails_helper"

RSpec.describe "documents/_form.html.erb", type: :view do
  subject(:file_input) { page.at_css("input[type=file]") }

  let(:user) { build_stubbed(:user) }
  let(:document) { build_stubbed(:document, user: user) }
  let(:page) { Nokogiri::HTML.fragment(rendered) }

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

  describe "title field" do
    let(:title_input) { page.at_css("input[type=text]") }
    let(:form) { page.at_css("form") }

    context "when the document is new" do
      let(:document) { Document.new(user: user) }
      let(:expected_placeholder) { "auto-generate" }

      it "mentions auto-generation in the placeholder" do
        expect(title_input["placeholder"]).to include(expected_placeholder)
      end

      it "does not require the title on the client" do
        expect(form["data-document-upload-require-title-value"]).to eq("false")
      end
    end

    context "when the document is persisted" do
      it "requires the title on the client" do
        expect(form["data-document-upload-require-title-value"]).to eq("true")
      end
    end
  end
end
