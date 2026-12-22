# frozen_string_literal: true

require "rails_helper"

RSpec.describe SidebarHelper, type: :helper do
  describe "#documents_nav_active?" do
    subject(:active?) { helper.documents_nav_active? }

    before do
      allow(helper).to receive(:controller_name).and_return(current_controller)
    end

    context "when on the documents controller" do
      let(:current_controller) { "documents" }

      it "returns true" do
        expect(active?).to be(true)
      end
    end

    context "when on another controller" do
      let(:current_controller) { "conversations" }

      it "returns false" do
        expect(active?).to be(false)
      end
    end
  end
end
