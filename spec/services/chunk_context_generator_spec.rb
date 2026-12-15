# frozen_string_literal: true

require "rails_helper"

RSpec.describe ChunkContextGenerator do
  subject(:generator) { described_class.new(document_context, preceding_text, chunk_texts) }

  let(:document_context) { "A contract covering software licensing." }
  let(:preceding_text) { nil }
  let(:chunk_texts) { [ "The deadline is extended to 30 days.", "Fees are due monthly." ] }
  let(:contexts) { [ "Section 8; notice period.", "Section 9; fees." ] }
  let(:parsed) { { "excerpt_1" => "Section 8; notice period.", "excerpt_2" => "Section 9; fees." } }
  let(:chat) { instance_double(RubyLLM::Chat) }
  let(:response) { instance_double(RubyLLM::Message, content: parsed.to_json, parsed: parsed) }
  let(:model) { "claude-haiku-4-5" }

  before do
    allow(RubyLLM).to receive(:chat).and_return(chat)
    allow(chat).to receive(:with_instructions).and_return(chat)
    allow(chat).to receive(:with_temperature).and_return(chat)
    allow(chat).to receive(:with_schema).and_return(chat)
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

    describe "structured output schema" do
      let(:expected_keys) { %w[excerpt_1 excerpt_2] }
      let(:schema) do
        schema = nil
        expect(chat).to have_received(:with_schema) { |arg| schema = arg }
        schema
      end

      it "requires one key per excerpt" do
        expect(schema[:required]).to eq(expected_keys)
      end

      it "defines a property for each excerpt" do
        expect(schema[:properties].keys).to eq(expected_keys)
      end

      it "types each property as a string" do
        expect(schema[:properties].values).to all(eq({ type: "string" }))
      end

      it "forbids additional properties" do
        expect(schema[:additionalProperties]).to be(false)
      end

      context "when the window has three excerpts" do
        let(:chunk_texts) { [ "One.", "Two.", "Three." ] }
        let(:parsed) { { "excerpt_1" => "a", "excerpt_2" => "b", "excerpt_3" => "c" } }
        let(:expected_keys) { %w[excerpt_1 excerpt_2 excerpt_3] }

        it "requires one key per excerpt" do
          expect(schema[:required]).to eq(expected_keys)
        end
      end
    end

    it "returns the contexts from the response" do
      expect(result).to eq(contexts)
    end

    it "numbers the first excerpt with its full text" do
      expect(chat).to have_received(:ask).with(a_string_including("Excerpt 1:\n#{chunk_texts[0]}"))
    end

    it "numbers the second excerpt with its full text" do
      expect(chat).to have_received(:ask).with(a_string_including("Excerpt 2:\n#{chunk_texts[1]}"))
    end

    context "when a chunk is longer than the old neighbour limit" do
      let(:long_text) { "x" * 1000 }
      let(:chunk_texts) { [ long_text ] }
      let(:contexts) { [ "One." ] }
      let(:parsed) { { "excerpt_1" => "One." } }

      it "does not truncate it" do
        expect(chat).to have_received(:ask).with(a_string_including(long_text))
      end
    end

    context "when document context is present" do
      it "includes the document context in the system prompt" do
        expect(chat).to have_received(:with_instructions).with(a_string_including(document_context))
      end
    end

    context "when document context is blank" do
      let(:document_context) { "" }

      it "omits the Document context section from the system prompt" do
        expect(chat).not_to have_received(:with_instructions).with(a_string_including("Document context:"))
      end
    end

    context "when preceding_text is present" do
      let(:preceding_text) { "The raw end of the previous window." }
      let(:expected_label) { "Preceding text (context only, do not write notes for it):\n#{preceding_text}" }

      it "includes the raw text in the user message" do
        expect(chat).to have_received(:ask).with(a_string_including(expected_label))
      end
    end

    context "when preceding_text is nil" do
      let(:expected_label) { "Preceding text" }

      it "omits the preceding text section" do
        expect(chat).not_to have_received(:ask).with(a_string_including(expected_label))
      end
    end

    describe "system prompt" do
      let(:expected_rule) { "one note per numbered excerpt" }

      it "limits notes to the numbered excerpts" do
        expect(chat).to have_received(:with_instructions).with(a_string_including(expected_rule))
      end

      context "when checking the merge rule" do
        let(:expected_rule) { "merge" }

        it "tells the model to merge topics into one note" do
          expect(chat).to have_received(:with_instructions).with(a_string_including(expected_rule))
        end
      end

      context "when checking the length rule" do
        let(:expected_rule) { "single concise sentence (maximum 20 words)" }

        it "limits each note to a single concise sentence" do
          expect(chat).to have_received(:with_instructions).with(a_string_including(expected_rule))
        end
      end
    end

    context "when the keys come back out of order" do
      let(:parsed) { { "excerpt_2" => "Section 9; fees.", "excerpt_1" => "Section 8; notice period." } }

      it "returns the notes in excerpt order" do
        expect(result).to eq(contexts)
      end
    end

    context "when a required key is missing" do
      let(:parsed) { { "excerpt_1" => "Section 8; notice period." } }

      it "returns an empty array" do
        expect(result).to eq([])
      end
    end

    context "when a value is not a string" do
      let(:parsed) { { "excerpt_1" => "Section 8; notice period.", "excerpt_2" => nil } }

      it "returns an empty array" do
        expect(result).to eq([])
      end
    end

    context "when the response uses the old contexts array shape" do
      let(:parsed) { { "contexts" => contexts } }

      it "returns an empty array" do
        expect(result).to eq([])
      end
    end

    context "when the response is not a JSON object" do
      let(:parsed) { "plain text" }

      it "returns an empty array" do
        expect(result).to eq([])
      end
    end

    context "when the response text is not valid JSON" do
      let(:response) { RubyLLM::Message.new(role: :assistant, content: "not json") }

      it "returns an empty array" do
        expect(result).to eq([])
      end
    end
  end
end
