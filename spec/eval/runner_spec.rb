# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("eval/harness/api_client").to_s
require Rails.root.join("eval/harness/poller").to_s
require Rails.root.join("eval/harness/grader").to_s
require Rails.root.join("eval/harness/history_seeder").to_s
require Rails.root.join("eval/harness/runner").to_s

RSpec.describe Runner do
  subject(:runner) do
    described_class.new(questions: questions, document_dir: "eval/documents", reps: 1, base_url: "http://x", skip_confirm: true)
  end

  let(:questions) { [ question ] }
  let(:question) { { "id" => "q", "document" => "d.pdf", "question" => final_question, "expected" => [ "x" ] } }
  let(:final_question) { "And for the next annex?" }
  let(:user) { create(:user) }
  let(:api) { instance_double(ApiClient, create_conversation: { "id" => create(:conversation, user: user).id }) }
  let(:grader) { instance_double(Grader, grade: :correct, recall_at_k: [ true, [ 7 ] ]) }
  let(:answer) { { "content" => "ok", "status" => "complete", "citations" => [] } }

  describe "MAX_QUESTIONS" do
    let(:expected_maximum) { 48 }

    it "is at most 48" do
      expect(described_class::MAX_QUESTIONS).to be <= expected_maximum
    end

    it "stays below the daily question limit" do
      expect(described_class::MAX_QUESTIONS).to be < Message::DAILY_QUESTION_LIMIT
    end
  end

  describe "#run" do
    let(:questions) { Array.new(described_class::MAX_QUESTIONS + 1) { question } }

    it "raises when there are too many questions" do
      expect { runner.run }.to raise_error(/Too many questions/)
    end
  end

  describe "#ask_question" do
    subject(:entry) { runner.send(:ask_question, api, user, question, 1, {}) }

    before do
      allow(Grader).to receive(:new).and_return(grader)
      allow(api).to receive(:get_messages).and_return([ answer ])
      allow(api).to receive(:send_message) do |conversation_id:, content:|
        conversation = Conversation.find(conversation_id)
        create(:message, conversation: conversation, role: "user", content: content)
        create(:message, :pending, conversation: conversation)
      end
    end

    context "when the case has history" do
      let(:expected_history) { %w[Earlier Reply] }
      let(:expected_query) { "Standalone query" }
      let(:rewriter) { instance_double(FollowUpQueryRewriter, call: expected_query) }
      let(:expected_flag) { { multi_turn: true } }
      let(:question) do
        {
          "id" => "q", "document" => "d.pdf", "question" => final_question, "expected" => [ "x" ],
          "history" => [ { "role" => "user", "content" => "Earlier" }, { "role" => "assistant", "content" => "Reply" } ]
        }
      end

      before do
        allow(FollowUpQueryRewriter).to receive(:new).and_return(rewriter)
        allow(RubyLLM).to receive(:chat)
      end

      it "never calls the LLM directly" do
        entry
        expect(RubyLLM).not_to have_received(:chat)
      end

      it "does not create a conversation through the API" do
        entry
        expect(api).not_to have_received(:create_conversation)
      end

      it "sends only the final question" do
        entry
        expect(api).to have_received(:send_message).with(conversation_id: Conversation.last.id, content: final_question)
      end

      it "seeds the history messages in the DB before the final question" do
        entry
        expect(Conversation.last.messages.order(:created_at).first(2).map(&:content)).to eq(expected_history)
      end

      it "measures recall on the rewritten query production builds from the history" do
        entry
        expect(grader).to have_received(:recall_at_k).with(user, expected_query, expected: [ "x" ])
      end

      it "marks the run as multi-turn" do
        expect(entry).to include(expected_flag)
      end
    end

    context "when the case has no history" do
      let(:expected_flag) { { multi_turn: false } }

      it "creates a conversation through the API" do
        entry
        expect(api).to have_received(:create_conversation)
      end

      it "measures recall on the question itself" do
        entry
        expect(grader).to have_received(:recall_at_k).with(user, final_question, expected: [ "x" ])
      end

      it "marks the run as single-turn" do
        expect(entry).to include(expected_flag)
      end
    end
  end
end
