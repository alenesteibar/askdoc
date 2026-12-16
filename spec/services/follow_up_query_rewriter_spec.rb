# frozen_string_literal: true

require "rails_helper"

RSpec.describe FollowUpQueryRewriter do
  subject(:rewriter) { described_class.new }

  let(:question) { "Y 6 años antes?" }
  let(:history) do
    [
      build(:message, role: "user", content: "Y quien ganó la nba en 2026"),
      build(:message, role: "assistant", content: "Los New York Knicks ganaron la NBA en 2026 [1][2]")
    ]
  end
  let(:rewritten) { "Quién ganó la NBA en 2020" }
  let(:model) { "claude-haiku-4-5" }
  let(:temperature) { 0.0 }
  let(:chat) { instance_double(RubyLLM::Chat) }
  let(:response) { instance_double(RubyLLM::Message, content: rewritten) }

  before do
    allow(RubyLLM).to receive(:chat).and_return(chat)
    allow(chat).to receive(:with_instructions).and_return(chat)
    allow(chat).to receive(:with_temperature).and_return(chat)
    allow(chat).to receive(:ask).and_return(response)
  end

  describe "#call" do
    let(:standalone_rule) { "self-contained search" }
    let(:language_rule) { "same language" }
    let(:recent_turns_rule) { "most recent turns" }
    let(:relative_rule) { "relative" }
    let(:translation_rule) { "Never translate" }

    it "uses the rewrite model" do
      rewriter.call(question, history)
      expect(RubyLLM).to have_received(:chat).with(model: model)
    end

    it "uses temperature 0" do
      rewriter.call(question, history)
      expect(chat).to have_received(:with_temperature).with(temperature)
    end

    it "instructs the model on standalone queries, language, recent turns and relative references" do
      rewriter.call(question, history)
      expect(chat).to have_received(:with_instructions).with(
        include(standalone_rule).and(include(language_rule)).and(include(recent_turns_rule)).and(include(relative_rule))
      )
    end

    it "forbids translating the query" do
      rewriter.call(question, history)
      expect(chat).to have_received(:with_instructions).with(include(translation_rule))
    end

    context "when the history has user and assistant turns" do
      let(:expected_prompt) do
        "User: Y quien ganó la nba en 2026\nAssistant: Los New York Knicks ganaron la NBA en 2026\nQuestion: Y 6 años antes?"
      end

      it "sends both roles and then the question, without citation markers" do
        rewriter.call(question, history)
        expect(chat).to have_received(:ask).with(expected_prompt)
      end
    end

    context "when the history is longer than the context window" do
      let(:history) { Array.new(8) { |i| build(:message, role: "user", content: "turn #{i}") } }
      let(:expected_prompt) { "turn 2\nturn 3\nturn 4\nturn 5\nturn 6\nturn 7\nQuestion: #{question}".gsub(/^turn/, "User: turn") }

      it "includes only the last 6 messages" do
        rewriter.call(question, history)
        expect(chat).to have_received(:ask).with(expected_prompt)
      end
    end

    context "when an assistant message is long" do
      let(:history) { [ build(:message, role: "assistant", content: "a" * 500) ] }
      let(:expected_prompt) { "Assistant: #{'a' * 297}...\nQuestion: #{question}" }

      it "truncates it to 300 characters" do
        rewriter.call(question, history)
        expect(chat).to have_received(:ask).with(expected_prompt)
      end
    end

    context "when the response has extra whitespace" do
      let(:response) { instance_double(RubyLLM::Message, content: "  #{rewritten}\n ") }

      it "returns the squished query" do
        expect(rewriter.call(question, history)).to eq(rewritten)
      end
    end

    context "when the response is blank" do
      let(:response) { instance_double(RubyLLM::Message, content: "") }

      it "returns an empty string, not the question" do
        expect(rewriter.call(question, history)).to eq("")
      end
    end
  end
end
