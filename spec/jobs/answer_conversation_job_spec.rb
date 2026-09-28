# frozen_string_literal: true

require "rails_helper"

RSpec.describe AnswerConversationJob, type: :job do
  describe "#perform" do
    subject(:perform) { job.perform(message.id) }

    let(:job) { described_class.new }
    let(:user) { create(:user) }
    let(:conversation) { create(:conversation, user: user) }
    let(:user_message) { create(:message, conversation: conversation, role: "user", content: "What is the policy?") }
    let(:message) { create(:message, :pending, conversation: conversation) }
    let(:document) { create(:document, user: user) }
    let(:chunks) { create_list(:document_chunk, 2, document: document) }
    let(:stream_result) { { content: "The policy is X. [1]", chunks: chunks } }
    let(:expected_content) { "The policy is X. [1]" }
    let(:answerer) { instance_double(QuestionAnswerer) }
    let(:retriever) { instance_double(ChunkRetriever, call: chunks) }
    let(:citation_result) { CitationBuilder::Result.new([ [ 1, chunks.first ] ], expected_content) }
    let(:citation_builder) { instance_double(CitationBuilder, call: citation_result) }

    before do
      user_message
      message
      allow(ChunkRetriever).to receive(:new).and_return(retriever)
      allow(QuestionAnswerer).to receive(:new).and_return(answerer)
      allow(CitationBuilder).to receive(:new).and_return(citation_builder)
      allow(answerer).to receive(:stream) do |&blk|
        blk.call("The policy ")
        blk.call("is X.")
        stream_result
      end
      allow(Turbo::StreamsChannel).to receive(:broadcast_replace_to)
    end

    context "when message exists and is pending" do
      it "transitions status pending -> streaming -> complete" do
        statuses = []
        allow(answerer).to receive(:stream) do |&blk|
          statuses << message.reload.status
          blk.call("fragment")
          stream_result
        end
        perform
        statuses << message.reload.status
        expect(statuses).to eq(%w[streaming complete])
      end

      it "persists the full accumulated content on success" do
        perform
        expect(message.reload.content).to eq(expected_content)
      end

      it "retrieves chunks using the last user message content" do
        perform
        expect(ChunkRetriever).to have_received(:new).with(user, user_message.content)
      end

      it "calls QuestionAnswerer with the retrieved chunks, question, and empty history for the first message" do
        perform
        expect(QuestionAnswerer).to have_received(:new).with(chunks, user_message.content, previous_messages: [])
      end

      it "broadcasts a fragment message for each yielded chunk" do
        expect {
          perform
        }.to have_broadcasted_to("conversation_#{conversation.id}").with(type: "fragment", content: "The policy ")
          .and have_broadcasted_to("conversation_#{conversation.id}").with(type: "fragment", content: "is X.")
      end

      it "broadcasts a complete message with the full content on success" do
        expect {
          perform
        }.to have_broadcasted_to("conversation_#{conversation.id}").with(type: "complete", content: expected_content)
      end

      it "delegates citation building to CitationBuilder with the raw content and chunks" do
        perform
        expect(CitationBuilder).to have_received(:new).with(stream_result[:content], stream_result[:chunks])
      end

      it "persists the citations returned by CitationBuilder" do
        perform
        expect(message.reload.cited_chunks).to match_array([ chunks.first ])
      end

      it "persists the position returned by CitationBuilder" do
        perform
        expect(message.reload.message_citations.pluck(:position)).to eq([ 1 ])
      end

      it "broadcasts a Turbo Stream replace of the message on completion" do
        perform
        expect(Turbo::StreamsChannel).to have_received(:broadcast_replace_to)
          .with([ conversation, :messages ], hash_including(target: "message_#{message.id}"))
      end
    end

    context "when the conversation has previous completed messages" do
      let(:prior_user_message) { create(:message, conversation: conversation, role: "user", content: "Who was president in 1984?", created_at: user_message.created_at - 2.minutes) }
      let(:prior_assistant_message) { create(:message, :complete, conversation: conversation, content: "Ronald Reagan was president.", created_at: user_message.created_at - 1.minute) }
      let(:expected_augmented_query) { "#{prior_user_message.content} #{user_message.content}" }

      before do
        prior_user_message
        prior_assistant_message
      end

      it "passes the completed prior messages as history to QuestionAnswerer" do
        perform
        expect(QuestionAnswerer).to have_received(:new).with(
          chunks,
          user_message.content,
          previous_messages: [ prior_user_message, prior_assistant_message ]
        )
      end

      it "augments the retrieval query with the prior user message" do
        perform
        expect(ChunkRetriever).to have_received(:new).with(user, expected_augmented_query)
      end
    end

    context "when message is not found" do
      subject(:perform) { job.perform(-1) }

      it "returns without raising" do
        expect { perform }.not_to raise_error
      end

      it "does not call QuestionAnswerer" do
        perform
        expect(QuestionAnswerer).not_to have_received(:new)
      end
    end

    context "when message is not pending" do
      let(:message) { create(:message, :streaming, conversation: conversation) }

      it "returns without calling QuestionAnswerer" do
        perform
        expect(QuestionAnswerer).not_to have_received(:new)
      end

      it "does not change the message status" do
        expect { perform }.not_to change { message.reload.status }
      end
    end

    context "when QuestionAnswerer raises a StandardError" do
      before { allow(answerer).to receive(:stream).and_raise(StandardError, "LLM error") }

      it "sets message status to failed" do
        suppress(StandardError) { perform }
        expect(message.reload.status).to eq("failed")
      end

      it "broadcasts a failed message" do
        expect {
          suppress(StandardError) { perform }
        }.to have_broadcasted_to("conversation_#{conversation.id}").with(type: "failed")
      end

      it "re-raises the error" do
        expect { perform }.to raise_error(StandardError, "LLM error")
      end
    end
  end
end
