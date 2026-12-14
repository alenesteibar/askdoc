# frozen_string_literal: true

require "rails_helper"

RSpec.describe DocumentSummarizer do
  subject(:summarizer) { described_class.new(content) }

  let(:content) { "This is a document about Ruby on Rails." }
  let(:summary) { "A concise summary." }
  let(:chat) { instance_double(RubyLLM::Chat) }
  let(:response) { instance_double(RubyLLM::Message, content: summary) }
  let(:expected_model) { "gpt-4.1-mini" }
  let(:expected_protocol) { :chat_completions }
  let(:expected_temperature) { 0.2 }

  before do
    allow(RubyLLM).to receive(:chat).and_return(chat)
    allow(chat).to receive(:with_instructions).and_return(chat)
    allow(chat).to receive(:with_temperature).and_return(chat)
    allow(chat).to receive(:ask).and_return(response)
  end

  describe "#call" do
    subject(:result) { summarizer.call }

    before { result }

    it "calls RubyLLM.chat with the configured model" do
      expect(RubyLLM).to have_received(:chat).with(hash_including(model: expected_model))
    end

    it "uses the Chat Completions protocol so gpt-4.1-mini accepts the request" do
      expect(RubyLLM).to have_received(:chat).with(hash_including(protocol: expected_protocol))
    end

    it "sets the system prompt" do
      expect(chat).to have_received(:with_instructions).with(a_string_including("summarizes documents"))
    end

    it "sets the temperature" do
      expect(chat).to have_received(:with_temperature).with(expected_temperature)
    end

    it "passes the content to ask" do
      expect(chat).to have_received(:ask).with(content)
    end

    it "returns the response content" do
      expect(result).to eq(summary)
    end

    context "when content exceeds the truncation limit" do
      let(:truncation_limit) { 8000 }
      let(:content) { "a" * 9000 }
      let(:expected_content) { "a" * truncation_limit }

      it "truncates the content before sending" do
        result
        expect(chat).to have_received(:ask).with(expected_content)
      end
    end
  end
end
