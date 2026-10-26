# frozen_string_literal: true

require "rails_helper"

RSpec.describe ChunkContextGenerator do
  subject(:generator) { described_class.new(summary, previous_note, excerpts) }

  let(:summary)       { "A contract covering software licensing." }
  let(:previous_note) { nil }
  let(:excerpts)      { [ "The deadline is extended to 30 days.", "Fees are due on receipt." ] }
  let(:contexts)      { [ "Section 8; notice period extension.", "Section 9; payment terms." ] }
  let(:chat)          { instance_double(RubyLLM::Chat) }
  let(:response)      { instance_double(RubyLLM::Message, content: contexts.to_json) }

  before do
    allow(RubyLLM).to receive(:chat).and_return(chat)
    allow(chat).to receive(:with_instructions).and_return(chat)
    allow(chat).to receive(:with_temperature).and_return(chat)
    allow(chat).to receive(:ask).and_return(response)
  end

  describe "#call" do
    subject(:result) { generator.call }

    context "when the LLM returns a valid JSON array" do
      before { result }

      it "calls RubyLLM.chat with CONTEXT_MODEL" do
        expect(RubyLLM).to have_received(:chat).with(model: described_class::CONTEXT_MODEL)
      end

      it "sets the temperature" do
        expect(chat).to have_received(:with_temperature).with(described_class::CONTEXT_TEMPERATURE)
      end

      it "returns an array of context strings" do
        expect(result).to eq(contexts)
      end

      context "when summary is present" do
        it "includes the summary in the system prompt" do
          expect(chat).to have_received(:with_instructions).with(a_string_including(summary))
        end
      end

      context "when summary is blank" do
        let(:summary) { "" }

        it "omits the Document summary section" do
          expect(chat).not_to have_received(:with_instructions).with(a_string_including("Document summary:"))
        end

        it "still sends the instructions" do
          expect(chat).to have_received(:with_instructions).with(a_string_including("JSON array"))
        end
      end

      context "when previous_note is present" do
        let(:previous_note) { "Section 7 covers definitions." }

        it "includes Previous note in the user message" do
          expect(chat).to have_received(:ask).with(a_string_including("Previous note:\n#{previous_note}"))
        end
      end

      context "when previous_note is nil" do
        it "omits the Previous note section" do
          expect(chat).not_to have_received(:ask).with(a_string_including("Previous note:"))
        end
      end

      it "labels each excerpt with its 1-based index" do
        expect(chat).to have_received(:ask).with(
          a_string_including("Excerpt 1:\n#{excerpts[0]}").and(a_string_including("Excerpt 2:\n#{excerpts[1]}"))
        )
      end
    end

    context "when the response is wrapped in a ```json fence" do
      let(:response) { instance_double(RubyLLM::Message, content: "```json\n#{contexts.to_json}\n```") }

      it "strips the fence and returns the parsed array" do
        expect(result).to eq(contexts)
      end
    end

    context "when the array has fewer items than the number of excerpts" do
      let(:response) { instance_double(RubyLLM::Message, content: [ contexts.first ].to_json) }

      it "raises InvalidResponseError" do
        expect { result }.to raise_error(described_class::InvalidResponseError)
      end
    end

    context "when the array has more items than the number of excerpts" do
      let(:extra_contexts) { contexts + [ "extra note the LLM added" ] }
      let(:response)       { instance_double(RubyLLM::Message, content: extra_contexts.to_json) }

      it "returns only the first excerpts.length items" do
        expect(result).to eq(contexts)
      end
    end

    context "when the response is not valid JSON" do
      let(:response) { instance_double(RubyLLM::Message, content: "not json at all") }

      it "raises JSON::ParserError" do
        expect { result }.to raise_error(JSON::ParserError)
      end
    end
  end
end
