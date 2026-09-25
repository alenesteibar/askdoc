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
      let(:fallback_title) { "What is the remote work policy?" }

      before do
        allow(ConversationTitleGenerator).to receive(:new).and_return(
          instance_double(ConversationTitleGenerator, call: "")
        )
      end

      it "sets the fallback title on the conversation" do
        perform
        expect(conversation.reload.title).to eq(fallback_title)
      end

      it "broadcasts the fallback title to the sidebar" do
        perform
        expect(Turbo::StreamsChannel).to have_received(:broadcast_update_to).with(
          "user_#{user.id}_conversations",
          target: "conversation-#{conversation.id}-sidebar-title",
          html: fallback_title
        )
      end

      it "broadcasts the fallback title to the header" do
        perform
        expect(Turbo::StreamsChannel).to have_received(:broadcast_update_to).with(
          "user_#{user.id}_conversations",
          target: "conversation-#{conversation.id}-header-title",
          html: fallback_title
        )
      end
    end
  end

  describe "#set_fallback_title" do
    subject(:set_fallback_title) { job.set_fallback_title }

    let(:job) { described_class.new }
    let(:user) { create(:user) }
    let(:conversation) { create(:conversation, user: user, title: nil) }
    let(:first_message_content) { "What is the remote work policy?" }
    let(:first_message) { create(:message, conversation: conversation, role: "user", content: first_message_content) }
    let(:fallback_title) { "What is the remote work policy?" }

    before do
      first_message
      allow(job).to receive(:arguments).and_return([ conversation.id ])
      allow(Turbo::StreamsChannel).to receive(:broadcast_update_to)
    end

    it "sets the conversation title to the first message content" do
      set_fallback_title
      expect(conversation.reload.title).to eq(fallback_title)
    end

    it "broadcasts the fallback title to the sidebar" do
      set_fallback_title
      expect(Turbo::StreamsChannel).to have_received(:broadcast_update_to).with(
        "user_#{user.id}_conversations",
        target: "conversation-#{conversation.id}-sidebar-title",
        html: fallback_title
      )
    end

    it "broadcasts the fallback title to the header" do
      set_fallback_title
      expect(Turbo::StreamsChannel).to have_received(:broadcast_update_to).with(
        "user_#{user.id}_conversations",
        target: "conversation-#{conversation.id}-header-title",
        html: fallback_title
      )
    end

    context "when the first message content exceeds 60 characters" do
      let(:first_message_content) { "A" * 100 }

      it "truncates the fallback title to at most 60 characters" do
        set_fallback_title
        expect(conversation.reload.title.length).to be <= 60
      end
    end

    context "when conversation does not exist" do
      before { allow(job).to receive(:arguments).and_return([ -1 ]) }

      it "returns without raising" do
        expect { set_fallback_title }.not_to raise_error
      end

      it "does not broadcast" do
        set_fallback_title
        expect(Turbo::StreamsChannel).not_to have_received(:broadcast_update_to)
      end
    end

    context "when conversation has no user messages" do
      before { first_message.destroy }

      it "returns without raising" do
        expect { set_fallback_title }.not_to raise_error
      end

      it "does not update the conversation" do
        expect { set_fallback_title }.not_to change { conversation.reload.title }
      end
    end
  end
end
