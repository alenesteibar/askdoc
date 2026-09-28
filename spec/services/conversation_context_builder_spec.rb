# frozen_string_literal: true

require "rails_helper"

RSpec.describe ConversationContextBuilder do
  subject(:builder) { described_class.new(conversation) }

  let(:user) { create(:user) }
  let(:conversation) { create(:conversation, user: user) }
  let(:current_message) { create(:message, conversation: conversation, role: "user", content: "What is the policy?") }

  describe "#call" do
    subject(:result) { builder.call }

    before { current_message }

    describe "question" do
      it "returns the content of the last user message" do
        expect(result.question).to eq(current_message.content)
      end
    end

    describe "history" do
      context "when there are no prior messages" do
        it "returns an empty array" do
          expect(result.history).to be_empty
        end
      end

      context "when there are prior completed messages" do
        let(:prior_user_message) { create(:message, conversation: conversation, role: "user", content: "Who was president in 1984?", created_at: current_message.created_at - 2.minutes) }
        let(:prior_assistant_message) { create(:message, :complete, conversation: conversation, content: "Ronald Reagan.", created_at: current_message.created_at - 1.minute) }

        before do
          prior_user_message
          prior_assistant_message
        end

        it "includes the prior user message" do
          expect(result.history).to include(prior_user_message)
        end

        it "includes the prior completed assistant message" do
          expect(result.history).to include(prior_assistant_message)
        end

        it "excludes the current user message" do
          expect(result.history).not_to include(current_message)
        end

        it "orders messages chronologically" do
          expect(result.history).to eq([ prior_user_message, prior_assistant_message ])
        end
      end

      context "when there is a non-complete assistant message" do
        let(:failed_message) { create(:message, :failed, conversation: conversation, created_at: current_message.created_at - 1.minute) }

        before { failed_message }

        it "excludes non-complete assistant messages" do
          expect(result.history).not_to include(failed_message)
        end
      end

      context "when history exceeds MAX_HISTORY_MESSAGES" do
        let(:expected_count) { described_class::MAX_HISTORY_MESSAGES }

        before do
          (described_class::MAX_HISTORY_MESSAGES + 2).times do |i|
            create(:message, conversation: conversation, role: "user", content: "Question #{i}", created_at: current_message.created_at - (i + 1).minutes)
          end
        end

        it "returns at most MAX_HISTORY_MESSAGES messages" do
          expect(result.history.length).to eq(expected_count)
        end
      end
    end

    describe "retrieval_query" do
      context "when there is no history" do
        it "returns just the current question" do
          expect(result.retrieval_query).to eq(current_message.content)
        end
      end

      context "when there is history" do
        let(:prior_user_message) { create(:message, conversation: conversation, role: "user", content: "Who was president in 1984?", created_at: current_message.created_at - 2.minutes) }
        let(:prior_assistant_message) { create(:message, :complete, conversation: conversation, content: "Ronald Reagan.", created_at: current_message.created_at - 1.minute) }
        let(:expected_retrieval_query) { "#{prior_user_message.content} #{current_message.content}" }

        before do
          prior_user_message
          prior_assistant_message
        end

        it "prepends recent user messages to the current question" do
          expect(result.retrieval_query).to eq(expected_retrieval_query)
        end
      end
    end
  end
end
