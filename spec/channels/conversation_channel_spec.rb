# frozen_string_literal: true

require "rails_helper"

RSpec.describe ConversationChannel, type: :channel do
  let(:user) { create(:user) }
  let(:other_user) { create(:user) }
  let(:conversation) { create(:conversation, user: user) }
  let(:conversation_id) { conversation.id }

  before { stub_connection current_user: user }

  describe "#subscribed" do
    before { subscribe conversation_id: conversation_id }

    context "when the user owns the conversation" do
      it "confirms the subscription" do
        expect(subscription).to be_confirmed
      end

      it "streams from the conversation" do
        expect(subscription.streams).to include("conversation_#{conversation.id}")
      end
    end

    context "when the conversation belongs to another user" do
      let(:other_conversation) { create(:conversation, user: other_user) }
      let(:conversation_id) { other_conversation.id }

      it "rejects the subscription" do
        expect(subscription).to be_rejected
      end
    end

    context "when the conversation_id does not exist" do
      let(:conversation_id) { 0 }

      it "rejects the subscription" do
        expect(subscription).to be_rejected
      end
    end
  end
end
