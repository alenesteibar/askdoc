# frozen_string_literal: true

require "rails_helper"

retryable_errors = [
  RubyLLM::RateLimitError,
  RubyLLM::ConnectionError,
  RubyLLM::ServerError,
  RubyLLM::ServiceUnavailableError,
  RubyLLM::OverloadedError
].freeze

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

      # Throttling timing is covered in the FragmentBroadcaster spec.
      context "when fragments are streamed" do
        let(:stream) { "conversation_#{conversation.id}" }
        let(:first_snapshot) { { type: "fragment", seq: 1, content: "The policy " } }
        let(:final_snapshot) { { type: "fragment", seq: 2, content: "The policy is X." } }

        it "broadcasts the first fragment as soon as it arrives" do
          expect { perform }.to have_broadcasted_to(stream).with(first_snapshot)
        end

        it "broadcasts the full streamed text as the final snapshot" do
          expect { perform }.to have_broadcasted_to(stream).with(final_snapshot)
        end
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
      before { allow(answerer).to receive(:stream).and_raise(StandardError, "LLM error") }

      it "re-raises the error" do
        expect { perform }.to raise_error(StandardError, "LLM error")
      end
    end

    retryable_errors.each do |error_class|
      context "when QuestionAnswerer raises #{error_class}" do
        before { allow(answerer).to receive(:stream).and_raise(error_class.new("transient")) }

        it "re-raises the error" do
          expect { perform }.to raise_error(error_class)
        end

        it "returns the message to pending for the retry" do
          suppress(error_class) { perform }
          expect(message.reload.status).to eq("pending")
        end

        it "broadcasts a reset event so the browser clears partial output" do
          expect { suppress(error_class) { perform } }
            .to have_broadcasted_to("conversation_#{conversation.id}").with(type: "reset")
        end
      end
    end
  end

  describe "retries" do
    subject(:perform_now) { job.perform_now }

    let(:job) { described_class.new(message.id) }
    let(:conversation) { create(:conversation) }
    let(:message) { create(:message, :pending, conversation: conversation) }
    let(:stream) { "conversation_#{conversation.id}" }
    let(:retry_key) do
      "[RubyLLM::RateLimitError, RubyLLM::ConnectionError, RubyLLM::ServerError, " \
        "RubyLLM::ServiceUnavailableError, RubyLLM::OverloadedError]"
    end
    let(:last_retry_attempt) { 4 }
    let(:expected_error_message) { "LLM error" }
    let(:expected_failure_reason) { "llm_error" }
    let(:expected_answer) { { content: "Answer", chunks: [] } }

    before do
      allow(ConversationContextBuilder).to receive(:new).and_raise(error)
    end

    retryable_errors.each do |error_class|
      context "when #{error_class} is raised" do
        let(:error) { error_class.new("transient") }

        it "enqueues a retry of the job" do
          expect { perform_now }.to have_enqueued_job(described_class)
        end

        it "leaves the message pending" do
          perform_now
          expect(message.reload.status).to eq("pending")
        end

        it "does not broadcast a failure" do
          expect { perform_now }.not_to have_broadcasted_to(stream).with(type: "failed")
        end

        context "when the retry then succeeds" do
          let(:retried_job) { described_class.new(message.id) }
          let(:question) { "What is the policy?" }
          let(:context_result) { ConversationContextBuilder::Result.new(question, [], question) }
          let(:builder) { instance_double(ConversationContextBuilder, call: context_result) }
          let(:answerer) { instance_double(QuestionAnswerer, stream: expected_answer) }
          let(:built) { CitationBuilder::Result.new([], "Answer") }

          before do
            perform_now
            allow(ConversationContextBuilder).to receive(:new).and_return(builder)
            allow(ChunkRetriever).to receive(:new).and_return(instance_double(ChunkRetriever, call: []))
            allow(QuestionAnswerer).to receive(:new).and_return(answerer)
            allow(CitationBuilder).to receive(:new).and_return(instance_double(CitationBuilder, call: built))
            allow(Turbo::StreamsChannel).to receive(:broadcast_replace_to)
          end

          it "completes the message" do
            retried_job.perform_now
            expect(message.reload.status).to eq("complete")
          end
        end

        context "when it is the last attempt" do
          before { job.exception_executions = { retry_key => last_retry_attempt } }

          it "re-raises the error" do
            expect { perform_now }.to raise_error(error_class)
          end

          it "marks the message failed with llm_error" do
            suppress(error_class) { perform_now }
            expect(message.reload).to have_attributes(status: "failed", failure_reason: expected_failure_reason)
          end

          it "broadcasts the failure exactly once" do
            expect { suppress(error_class) { perform_now } }
              .to have_broadcasted_to(stream).with(type: "failed").exactly(:once)
          end
        end
      end
    end

    [ RubyLLM::BadRequestError, RubyLLM::UnauthorizedError, RubyLLM::ContextLengthExceededError ].each do |error_class|
      context "when non-retryable #{error_class} is raised" do
        let(:error) { error_class.new("permanent") }

        it "does not enqueue a retry" do
          expect { suppress(error_class) { perform_now } }.not_to have_enqueued_job(described_class)
        end

        it "does not broadcast a reset" do
          expect { suppress(error_class) { perform_now } }.not_to have_broadcasted_to(stream).with(type: "reset")
        end

        it "marks the message failed with llm_error" do
          suppress(error_class) { perform_now }
          expect(message.reload).to have_attributes(status: "failed", failure_reason: expected_failure_reason)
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

      it "marks the message failed with llm_error" do
        suppress(StandardError) { perform_now }
        expect(message.reload).to have_attributes(status: "failed", failure_reason: expected_failure_reason)
      end

      it "broadcasts the failure exactly once" do
        expect { suppress(StandardError) { perform_now } }
          .to have_broadcasted_to(stream).with(type: "failed").exactly(:once)
      end
    end
  end
end
