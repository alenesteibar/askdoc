# frozen_string_literal: true

require "rails_helper"

RSpec.describe ChunkContextGenerator do
  subject(:generator) { described_class.new(summary, prev_context, prev_chunk, next_chunk, chunk_text) }

  let(:summary)      { "A contract covering software licensing." }
  let(:prev_context) { nil }
  let(:prev_chunk)   { nil }
  let(:next_chunk)   { nil }
  let(:chunk_text)   { "The deadline is extended to 30 days." }
  let(:context_text) { "This excerpt is in Section 8 and covers the notice period." }
  let(:chat)         { instance_double(RubyLLM::Chat) }
  let(:response)     { instance_double(RubyLLM::Message, content: context_text) }
  let(:model)        { "claude-haiku-4-5" }

  before do
    allow(RubyLLM).to receive(:chat).and_return(chat)
    allow(chat).to receive(:with_instructions).and_return(chat)
    allow(chat).to receive(:with_temperature).and_return(chat)
    allow(chat).to receive(:ask).and_return(response)
  end

  describe "#call" do
    subject(:result) { generator.call }

    before { result }

    it "calls RubyLLM.chat with the context model" do
      expect(RubyLLM).to have_received(:chat).with(model: model)
    end

    it "sets the temperature" do
      expect(chat).to have_received(:with_temperature).with(described_class::CONTEXT_TEMPERATURE)
    end

    it "asks with the user message" do
      expect(chat).to have_received(:ask).with(a_kind_of(String))
    end

    it "returns the context string from the response" do
      expect(result).to eq(context_text)
    end

    context "when summary is present" do
      it "includes the summary in the system prompt" do
        expect(chat).to have_received(:with_instructions).with(a_string_including(summary))
      end
    end

    context "when summary is blank" do
      let(:summary) { "" }

      it "omits the Document summary section from the system prompt" do
        expect(chat).not_to have_received(:with_instructions).with(a_string_including("Document summary:"))
      end

      it "still sends the instructions" do
        expect(chat).to have_received(:with_instructions).with(a_string_including("Output only the sentences"))
      end
    end

    context "when prev_context is present" do
      let(:prev_context) { "This is the note from the previous chunk." }

      it "includes the previous note in the user message" do
        expect(chat).to have_received(:ask).with(a_string_including("Previous note:\n#{prev_context}"))
      end
    end

    context "when prev_context is nil" do
      it "omits the Previous note section" do
        expect(chat).not_to have_received(:ask).with(a_string_including("Previous note:"))
      end
    end

    context "when prev_chunk is present" do
      let(:prev_chunk) { "Some previous excerpt text." }

      it "includes the previous excerpt in the user message" do
        expect(chat).to have_received(:ask).with(a_string_including("Previous excerpt:\n#{prev_chunk}"))
      end
    end

    context "when prev_chunk is nil" do
      it "omits the Previous excerpt section" do
        expect(chat).not_to have_received(:ask).with(a_string_including("Previous excerpt:"))
      end
    end

    context "when next_chunk is present" do
      let(:next_chunk) { "Some next excerpt text." }

      it "includes the next excerpt in the user message" do
        expect(chat).to have_received(:ask).with(a_string_including("Next excerpt:\n#{next_chunk}"))
      end
    end

    context "when next_chunk is nil" do
      it "omits the Next excerpt section" do
        expect(chat).not_to have_received(:ask).with(a_string_including("Next excerpt:"))
      end
    end

    context "when prev_chunk exceeds NEIGHBOR_LIMIT characters" do
      let(:neighbor_limit)    { described_class::NEIGHBOR_LIMIT }
      let(:long_prev_chunk)   { "x" * (neighbor_limit + 50) }
      let(:expected_truncated) { "x" * neighbor_limit }
      let(:prev_chunk) { long_prev_chunk }

      it "truncates the previous excerpt to NEIGHBOR_LIMIT" do
        expect(chat).to have_received(:ask).with(a_string_including(expected_truncated))
      end

      it "does not include content beyond NEIGHBOR_LIMIT" do
        expect(chat).not_to have_received(:ask).with(a_string_including(long_prev_chunk))
      end
    end

    context "when next_chunk exceeds NEIGHBOR_LIMIT characters" do
      let(:neighbor_limit)    { described_class::NEIGHBOR_LIMIT }
      let(:long_next_chunk)   { "y" * (neighbor_limit + 50) }
      let(:expected_truncated) { "y" * neighbor_limit }
      let(:next_chunk) { long_next_chunk }

      it "truncates the next excerpt to NEIGHBOR_LIMIT" do
        expect(chat).to have_received(:ask).with(a_string_including(expected_truncated))
      end
    end

    it "includes chunk text in the user message under Target excerpt" do
      expect(chat).to have_received(:ask).with(a_string_including("Target excerpt:\n#{chunk_text}"))
    end
  end
end
