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
  let(:api) { instance_double(ApiClient, create_conversation: { "id" => 99 }, send_message: nil) }
  let(:grader) { instance_double(Grader, recall_at_k: [ true, [] ], grade: :correct) }
  let(:answer) { { "content" => "ok", "status" => "complete", "citations" => [] } }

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
    end

    context "when the case has history" do
      let(:expected_seeded_count) { 2 }
      let(:question) do
        {
          "id" => "q", "document" => "d.pdf", "question" => final_question, "expected" => [ "x" ],
          "history" => [ { "role" => "user", "content" => "Earlier" }, { "role" => "assistant", "content" => "Reply" } ]
        }
      end

      it "does not create a conversation through the API" do
        entry
        expect(api).not_to have_received(:create_conversation)
      end

      it "sends only the final question" do
        entry
        expect(api).to have_received(:send_message).with(conversation_id: Conversation.last.id, content: final_question)
      end

      it "seeds the history messages in the DB" do
        expect { entry }.to change { Message.count }.by(expected_seeded_count)
      end
    end

    context "when the case has no history" do
      it "creates a conversation through the API" do
        entry
        expect(api).to have_received(:create_conversation)
      end

      it "seeds no messages" do
        expect { entry }.not_to change { Message.count }
      end
    end
  end
end
