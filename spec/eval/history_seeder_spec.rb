# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("eval/harness/history_seeder").to_s

RSpec.describe HistorySeeder do
  subject(:result) { described_class.new(user).call(history) }

  let(:user) { create(:user) }
  let(:history) do
    [
      { "role" => "user", "content" => "First question" },
      { "role" => "assistant", "content" => "First answer" },
      { "role" => "user", "content" => "Second question" }
    ]
  end

  describe "#call" do
    let(:expected_contents) { [ "First question", "First answer", "Second question" ] }
    let(:expected_assistant_status) { "complete" }

    it "creates one conversation for the user" do
      expect(result.conversation).to have_attributes(user: user)
    end

    it "creates the messages in order" do
      expect(result.messages.map(&:content)).to eq(expected_contents)
    end

    it "leaves user turns without a status" do
      expect(result.messages.select { |m| m.role == "user" }.map(&:status)).to all(be_nil)
    end

    it "marks assistant turns as complete" do
      expect(result.messages.find { |m| m.role == "assistant" }.status).to eq(expected_assistant_status)
    end

    it "backdates every message beyond 24 hours" do
      expect(result.messages.map(&:created_at)).to all(be < 24.hours.ago)
    end

    it "keeps created_at strictly ascending" do
      times = result.messages.map(&:created_at)
      expect(times).to eq(times.sort.uniq)
    end

    it "does not count towards the daily question limit" do
      result
      expect(user.daily_question_count).to eq(0)
    end

    context "when the history is long" do
      let(:history) { Array.new(60) { |i| { "role" => "user", "content" => "Question #{i}" } } }

      it "stays under the daily question limit" do
        result
        expect(user.daily_question_count).to be < Message::DAILY_QUESTION_LIMIT
      end
    end

    context "when a turn has an unknown role" do
      let(:history) { [ { "role" => "system", "content" => "Hi" } ] }

      it "raises a validation error" do
        expect { result }.to raise_error(ActiveRecord::RecordInvalid)
      end
    end
  end
end
