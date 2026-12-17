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
end
