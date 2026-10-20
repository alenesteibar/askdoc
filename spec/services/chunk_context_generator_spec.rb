# frozen_string_literal: true

require "rails_helper"

RSpec.describe ChunkContextGenerator do
  subject(:generator) { described_class.new(document_content, chunk_text) }

  let(:document_content) { "This is a contract about software licensing." }
  let(:chunk_text) { "The deadline is extended to 30 days." }
  let(:context_text) { "This excerpt appears in Section 8 and covers the notice period for termination." }
  let(:chat) { instance_double(RubyLLM::Chat) }
  let(:response) { instance_double(RubyLLM::Message, content: context_text) }
  let(:expected_model) { "claude-haiku-4-5" }
  let(:expected_temperature) { 0.1 }

  before do
    allow(RubyLLM).to receive(:chat).and_return(chat)
    allow(chat).to receive(:with_caching).and_return(chat)
    allow(chat).to receive(:with_instructions).and_return(chat)
    allow(chat).to receive(:with_temperature).and_return(chat)
    allow(chat).to receive(:ask).and_return(response)
  end

  describe "#call" do
    subject(:result) { generator.call }

    before { result }

    it "calls RubyLLM.chat with the configured model" do
      expect(RubyLLM).to have_received(:chat).with(model: expected_model)
    end

    it "enables prompt caching" do
      expect(chat).to have_received(:with_caching)
    end

    it "sets instructions with cache_until_here: true" do
      expect(chat).to have_received(:with_instructions).with(a_kind_of(String), cache_until_here: true)
    end

    it "includes document content in the system prompt" do
      expect(chat).to have_received(:with_instructions).with(a_string_including(document_content), cache_until_here: true)
    end

    it "sets the temperature" do
      expect(chat).to have_received(:with_temperature).with(expected_temperature)
    end

    it "asks with the chunk text" do
      expect(chat).to have_received(:ask).with(chunk_text)
    end

    it "returns the response content" do
      expect(result).to eq(context_text)
    end

    context "when document content exceeds DOCUMENT_TRUNCATION_LIMIT" do
      let(:truncation_limit) { described_class::DOCUMENT_TRUNCATION_LIMIT }
      let(:document_content) { "x" * (truncation_limit + 1000) }
      let(:expected_content) { "x" * truncation_limit }

      it "truncates document content to DOCUMENT_TRUNCATION_LIMIT characters" do
        expect(chat).to have_received(:with_instructions)
          .with(a_string_including(expected_content), cache_until_here: true)
      end

      it "does not include content beyond the truncation limit" do
        expect(chat).not_to have_received(:with_instructions)
          .with(a_string_including("x" * (truncation_limit + 1)), cache_until_here: true)
      end
    end
  end
end
