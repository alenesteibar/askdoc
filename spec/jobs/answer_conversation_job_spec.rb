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
    let(:context) { ConversationContextBuilder::Result.new(user_message.content, [], user_message.content) }
    let(:context_builder) { instance_double(ConversationContextBuilder, call: context) }

    before do
      user_message
      message
      allow(ConversationContextBuilder).to receive(:new).and_return(context_builder)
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

      it "delegates context building to ConversationContextBuilder" do
        perform
        expect(ConversationContextBuilder).to have_received(:new).with(conversation)
      end

      it "retrieves chunks using the retrieval query from context" do
        perform
        expect(ChunkRetriever).to have_received(:new).with(user, context.retrieval_query)
      end

      it "calls QuestionAnswerer with chunks, question, and history from context" do
        perform
        expect(QuestionAnswerer).to have_received(:new).with(chunks, context.question, previous_messages: context.history)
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
      let(:expected_failure_reason) { "llm_error" }

      before { allow(answerer).to receive(:stream).and_raise(StandardError, "LLM error") }

      it "sets message status to failed" do
        suppress(StandardError) { perform }
        expect(message.reload.status).to eq("failed")
      end

      it "sets failure_reason to llm_error" do
        suppress(StandardError) { perform }
        expect(message.reload.failure_reason).to eq(expected_failure_reason)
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

  describe "retries" do
    subject(:perform_now) { job.perform_now }

    let(:job) { described_class.new(message.id) }
    let(:message) { create(:message, :pending) }
    let(:answerer) { instance_double(QuestionAnswerer) }
    let(:rate_limit_key) { "[RubyLLM::RateLimitError]" }
    let(:last_rate_limit_attempt) { 4 }
    let(:expected_error_message) { "LLM error" }

    before do
      allow(ConversationContextBuilder).to receive(:new).and_raise(error)
    end

    context "when a rate limit error is raised" do
      let(:error) { RubyLLM::RateLimitError.new }

      it "enqueues a retry of the job" do
        expect { perform_now }.to have_enqueued_job(described_class)
      end

      context "when it is the last attempt" do
        before { job.exception_executions = { rate_limit_key => last_rate_limit_attempt } }

        it "re-raises the error" do
          expect { perform_now }.to raise_error(RubyLLM::RateLimitError)
        end
      end
    end

    context "when a plain StandardError is raised" do
      let(:error) { StandardError.new(expected_error_message) }

      it "re-raises the error" do
        expect { perform_now }.to raise_error(StandardError, expected_error_message)
      end

      it "does not enqueue a retry" do
        expect { suppress(StandardError) { perform_now } }.not_to have_enqueued_job(described_class)
      end
    end
  end
end
