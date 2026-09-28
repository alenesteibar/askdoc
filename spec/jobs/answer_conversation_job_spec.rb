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

    before do
      user_message
      message
      allow(ChunkRetriever).to receive(:new).and_return(retriever)
      allow(QuestionAnswerer).to receive(:new).and_return(answerer)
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

      it "creates citations only for chunks referenced in the answer" do
        perform
        expect(message.reload.cited_chunks).to match_array([ chunks.first ])
      end

      it "stores the original context position on each citation" do
        perform
        expect(message.reload.message_citations.pluck(:position)).to eq([ 1 ])
      end

      it "broadcasts a Turbo Stream replace of the message on completion" do
        perform
        expect(Turbo::StreamsChannel).to have_received(:broadcast_replace_to)
          .with([ conversation, :messages ], hash_including(target: "message_#{message.id}"))
      end

      context "when multiple chunks from the same document are referenced" do
        let(:chunks) { create_list(:document_chunk, 3, document: document) }
        let(:stream_result) { { content: "A [1], B [2], C [3].", chunks: chunks } }
        let(:expected_positions) { [ 1, 2, 3 ] }

        before { perform }

        it "creates one citation per referenced chunk" do
          expect(message.reload.message_citations.count).to eq(3)
        end

        it "assigns sequential positions in order of first appearance" do
          expect(message.reload.message_citations.pluck(:position)).to eq(expected_positions)
        end
      end

      context "when the only referenced chunk is not at position 1" do
        let(:chunks) { create_list(:document_chunk, 3, document: document) }
        let(:stream_result) { { content: "X [3].", chunks: chunks } }
        let(:expected_content) { "X [1]." }

        before { perform }

        it "renumbers the citation to position 1" do
          expect(message.reload.message_citations.pluck(:position)).to eq([ 1 ])
        end

        it "renumbers the citation reference in the content" do
          expect(message.reload.content).to eq(expected_content)
        end
      end

      context "when chunks from two documents are referenced out of original order" do
        let(:second_document) { create(:document, user: user) }
        let(:chunk_uncited) { create(:document_chunk, document: document) }
        let(:chunk_doc_a) { create(:document_chunk, document: document) }
        let(:chunk_doc_b) { create(:document_chunk, document: second_document) }
        let(:chunks) { [ chunk_uncited, chunk_doc_a, chunk_doc_b ] }
        let(:stream_result) { { content: "A [3] and B [2].", chunks: chunks } }
        let(:expected_content) { "A [1] and B [2]." }
        let(:expected_positions) { [ 1, 2 ] }

        before { perform }

        it "creates one citation per referenced chunk" do
          expect(message.reload.message_citations.count).to eq(2)
        end

        it "assigns sequential positions in order of first appearance in content" do
          expect(message.reload.message_citations.pluck(:position)).to eq(expected_positions)
        end

        it "renumbers citation references in the content to match" do
          expect(message.reload.content).to eq(expected_content)
        end
      end

      context "when citations from two documents are interleaved (A B A pattern)" do
        let(:second_document) { create(:document, user: user) }
        let(:chunk_doc_a1) { create(:document_chunk, document: document) }
        let(:chunk_doc_b) { create(:document_chunk, document: second_document) }
        let(:chunk_doc_a2) { create(:document_chunk, document: document) }
        let(:chunks) { [ chunk_doc_a1, chunk_doc_b, chunk_doc_a2 ] }
        let(:stream_result) { { content: "X [3] and Y [2] and Z [1].", chunks: chunks } }
        let(:expected_content) { "X [1] and Y [2] and Z [3]." }
        let(:expected_positions) { [ 1, 2, 3 ] }

        before { perform }

        it "creates one citation per referenced chunk" do
          expect(message.reload.message_citations.count).to eq(3)
        end

        it "assigns positions strictly in order of first appearance in the text" do
          expect(message.reload.message_citations.pluck(:position)).to eq(expected_positions)
        end

        it "renumbers citation references in the content to match" do
          expect(message.reload.content).to eq(expected_content)
        end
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
