# frozen_string_literal: true

require "rails_helper"

RSpec.describe DocumentSummarizer do
  subject(:summarizer) { described_class.new(content) }

  let(:content) { "This is a document about Ruby on Rails." }
  let(:parsed) do
    {
      "summary" => "A concise summary.",
      "key_points" => [ "First point", "Second point" ],
      "document_type" => "technical manual",
      "entities" => [ "Rails 8" ],
      "title" => "Rails Guide"
    }
  end
  let(:chat) { instance_double(RubyLLM::Chat) }
  let(:response) { instance_double(RubyLLM::Message, parsed: parsed) }
  let(:expected_model) { "gpt-4.1-mini" }
  let(:expected_protocol) { :chat_completions }
  let(:expected_temperature) { 0.2 }
  let(:unavailable_result) { { summary: "Could not generate summary", key_points: [], document_type: nil, entities: [], title: nil } }
  let(:expected_required) { %w[summary key_points document_type entities title] }
  let(:expected_result) do
    { summary: "A concise summary.", key_points: [ "First point", "Second point" ], document_type: "technical manual", entities: [ "Rails 8" ], title: "Rails Guide" }
  end

  before do
    allow(RubyLLM).to receive(:chat).and_return(chat)
    allow(chat).to receive(:with_instructions).and_return(chat)
    allow(chat).to receive(:with_temperature).and_return(chat)
    allow(chat).to receive(:with_schema).and_return(chat)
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

    it "asks for the language of the document" do
      expect(chat).to have_received(:with_instructions).with(a_string_including("language of the document"))
    end

    it "no longer forces English" do
      expect(chat).not_to have_received(:with_instructions).with(a_string_including("in English"))
    end

    it "sets the temperature" do
      expect(chat).to have_received(:with_temperature).with(expected_temperature)
    end

    it "requires all fields in the schema" do
      expect(chat).to have_received(:with_schema).with(hash_including(required: expected_required))
    end

    it "forbids additional properties in the schema" do
      expect(chat).to have_received(:with_schema).with(hash_including(additionalProperties: false))
    end

    it "passes the content to ask" do
      expect(chat).to have_received(:ask).with(content)
    end

    it "returns all fields" do
      expect(result).to eq(expected_result)
    end

    context "when content is longer than 8000 characters" do
      let(:content) { "a" * 9000 }

      it "sends the full content to the model without cutting it" do
        expect(chat).to have_received(:ask).with(content)
      end
    end

    context "when the response cannot be parsed" do
      before { allow(response).to receive(:parsed).and_raise(JSON::ParserError) }

      it "returns the unavailable result" do
        expect(summarizer.call).to eq(unavailable_result)
      end
    end

    context "when the parsed response is a string" do
      let(:parsed) { "not json" }

      it "returns the unavailable result" do
        expect(result).to eq(unavailable_result)
      end
    end

    context "when the parsed response is nil" do
      let(:parsed) { nil }

      it "returns the unavailable result" do
        expect(result).to eq(unavailable_result)
      end
    end

    context "when the summary is missing" do
      let(:parsed) { { "key_points" => [ "A point" ] } }

      it "returns the unavailable result" do
        expect(result).to eq(unavailable_result)
      end
    end

    context "when the summary is blank" do
      let(:parsed) { { "summary" => "  ", "key_points" => [ "A point" ] } }

      it "returns the unavailable result" do
        expect(result).to eq(unavailable_result)
      end
    end

    context "when key_points is not an array of strings" do
      let(:parsed) { { "summary" => "A summary.", "key_points" => "one, two", "entities" => [ 1, 2 ] } }

      it "normalizes key_points to an empty array" do
        expect(result[:key_points]).to eq([])
      end

      it "normalizes entities to an empty array" do
        expect(result[:entities]).to eq([])
      end
    end

    context "when the title has surrounding whitespace" do
      let(:parsed) { { "summary" => "A summary.", "title" => "  Padded Title  " } }

      it "strips the title" do
        expect(result[:title]).to eq("Padded Title")
      end
    end

    context "when the title is too long" do
      let(:parsed) { { "summary" => "A summary.", "title" => "a" * 150 } }
      let(:expected_length) { 100 }

      it "truncates the title" do
        expect(result[:title].length).to eq(expected_length)
      end
    end

    context "when the title is missing" do
      let(:parsed) { { "summary" => "A summary." } }

      it "returns a nil title" do
        expect(result[:title]).to be_nil
      end
    end

    context "when the title is blank" do
      let(:parsed) { { "summary" => "A summary.", "title" => "  " } }

      it "returns a nil title" do
        expect(result[:title]).to be_nil
      end
    end

    context "when document_type is an empty string" do
      let(:parsed) { { "summary" => "A summary.", "document_type" => "" } }

      it "returns a nil document type" do
        expect(result[:document_type]).to be_nil
      end
    end
  end
end
