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

      it "raises RecordNotFound when performed directly" do
        expect { perform }.to raise_error(ActiveRecord::RecordNotFound)
      end

      it "does not call ConversationTitleGenerator" do
        suppress(ActiveRecord::RecordNotFound) { perform }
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

  describe "retries" do
    subject(:perform_now) { job.perform_now }

    let(:job) { described_class.new(conversation.id) }
    let(:conversation) { create(:conversation, title: nil) }
    let(:message_content) { "What is the remote work policy?" }
    let(:standard_error_key) { "[StandardError]" }
    let(:rate_limit_key) { "[RubyLLM::RateLimitError]" }
    let(:error) { StandardError.new("llm failed") }

    before do
      create(:message, conversation: conversation, role: "user", content: message_content)
      allow(Turbo::StreamsChannel).to receive(:broadcast_update_to)
      allow(ConversationTitleGenerator).to receive(:new).and_raise(error)
    end

    context "when a StandardError is raised" do
      it "enqueues a retry of the job" do
        expect { perform_now }.to have_enqueued_job(described_class)
      end

      context "when it is the last attempt" do
        before { job.exception_executions = { standard_error_key => 2 } }

        it "sets the fallback title" do
          perform_now
          expect(conversation.reload.title).to eq(message_content)
        end
      end
    end

    context "when a rate limit error is raised after earlier StandardError retries" do
      let(:error) { RubyLLM::RateLimitError.new }

      before { job.exception_executions = { standard_error_key => 2, rate_limit_key => 2 } }

      it "uses the rate limit handler and enqueues a retry" do
        expect { perform_now }.to have_enqueued_job(described_class)
      end

      it "does not set the fallback title" do
        perform_now
        expect(conversation.reload.title).to be_nil
      end
    end

    context "when a rate limit error is raised on the last attempt" do
      let(:error) { RubyLLM::RateLimitError.new }

      before { job.exception_executions = { rate_limit_key => 4 } }

      it "sets the fallback title" do
        perform_now
        expect(conversation.reload.title).to eq(message_content)
      end
    end

    context "when the conversation does not exist" do
      let(:job) { described_class.new(-1) }

      it "discards the job without raising" do
        expect { perform_now }.not_to raise_error
      end

      it "does not enqueue a retry" do
        expect { perform_now }.not_to have_enqueued_job(described_class)
      end
    end
  end
end
