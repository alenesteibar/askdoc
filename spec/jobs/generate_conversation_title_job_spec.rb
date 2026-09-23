# frozen_string_literal: true

require "rails_helper"

RSpec.describe GenerateConversationTitleJob, type: :job do
  describe "#perform" do
    subject(:perform) { job.perform(conversation_id) }

    let(:job) { described_class.new }
    let(:user) { create(:user) }
    let(:conversation) { create(:conversation, user: user, title: nil) }
    let(:conversation_id) { conversation.id }
    let(:first_message) { create(:message, conversation: conversation, role: "user", content: "What is the remote work policy?") }
    let(:generated_title) { "Remote Work Policy" }

    before do
      first_message
      allow(ConversationTitleGenerator).to receive(:new).and_return(
        instance_double(ConversationTitleGenerator, call: generated_title)
      )
      allow(Turbo::StreamsChannel).to receive(:broadcast_update_to)
    end

    context "when conversation exists with a user message" do
      it "calls ConversationTitleGenerator with the first message content" do
        perform
        expect(ConversationTitleGenerator).to have_received(:new).with(first_message.content)
      end

      it "updates the conversation title" do
        perform
        expect(conversation.reload.title).to eq(generated_title)
      end

      it "broadcasts a Turbo Stream replace for the sidebar title" do
        perform
        expect(Turbo::StreamsChannel).to have_received(:broadcast_update_to).with(
          "user_#{user.id}_conversations",
          target: "conversation-#{conversation.id}-sidebar-title",
          html: generated_title
        )
      end

      it "broadcasts a Turbo Stream replace for the page header title" do
        perform
        expect(Turbo::StreamsChannel).to have_received(:broadcast_update_to).with(
          "user_#{user.id}_conversations",
          target: "conversation-#{conversation.id}-header-title",
          html: generated_title
        )
      end
    end

    context "when conversation does not exist" do
      let(:conversation_id) { -1 }

      it "raises RecordNotFound (discarded by the job framework)" do
        expect { perform }.to raise_error(ActiveRecord::RecordNotFound)
      end

      it "does not call ConversationTitleGenerator" do
        perform rescue ActiveRecord::RecordNotFound
        expect(ConversationTitleGenerator).not_to have_received(:new)
      end
    end

    context "when conversation has no user messages" do
      before { first_message.destroy }

      it "returns without raising" do
        expect { perform }.not_to raise_error
      end

      it "does not call ConversationTitleGenerator" do
        perform
        expect(ConversationTitleGenerator).not_to have_received(:new)
      end
    end

    context "when the generator returns a blank title" do
      before do
        allow(ConversationTitleGenerator).to receive(:new).and_return(
          instance_double(ConversationTitleGenerator, call: "")
        )
      end

      it "does not update the conversation title" do
        expect { perform }.not_to change { conversation.reload.title }
      end

      it "does not broadcast" do
        perform
        expect(Turbo::StreamsChannel).not_to have_received(:broadcast_update_to)
      end
    end
  end
end
