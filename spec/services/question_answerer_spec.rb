# frozen_string_literal: true

require "rails_helper"

RSpec.describe QuestionAnswerer do
  subject(:answerer) { described_class.new(chunks, question) }

  let(:question) { "What is the remote work policy?" }
  let(:answer) { "Employees may work remotely [1]." }
  let(:chunks) do
    [
      build_stubbed(:document_chunk, content: "First chunk content."),
      build_stubbed(:document_chunk, content: "Second chunk content."),
      build_stubbed(:document_chunk, content: "Third chunk content.")
    ]
  end
  let(:chat) { instance_double(RubyLLM::Chat) }
  let(:response) { instance_double(RubyLLM::Message, content: answer) }

  before do
    allow(RubyLLM).to receive(:chat).and_return(chat)
    allow(chat).to receive(:with_instructions).and_return(chat)
    allow(chat).to receive(:with_temperature).and_return(chat)
    allow(chat).to receive(:ask).and_return(response)
  end

  describe "constants" do
    it "uses 0.1 as the answer temperature" do
      expect(described_class::ANSWER_TEMPERATURE).to eq(0.1)
    end

    it "defines a non-blank ANSWER_UNAVAILABLE message" do
      expect(described_class::ANSWER_UNAVAILABLE).to be_present
    end

    it "includes ANSWER_UNAVAILABLE in SYSTEM_PROMPT to enforce rule 3" do
      expect(described_class::SYSTEM_PROMPT).to include(described_class::ANSWER_UNAVAILABLE)
    end
  end

  describe "#call" do
    context "when initialized with chunks" do
      it "calls RubyLLM.chat" do
        answerer.call
        expect(RubyLLM).to have_received(:chat)
      end

      it "sets the system prompt" do
        answerer.call
        expect(chat).to have_received(:with_instructions).with(described_class::SYSTEM_PROMPT)
      end

      it "sets the temperature" do
        answerer.call
        expect(chat).to have_received(:with_temperature).with(described_class::ANSWER_TEMPERATURE)
      end

      it "includes the question in the prompt" do
        answerer.call
        expect(chat).to have_received(:ask).with(include(question))
      end

      it "numbers context entries in the prompt" do
        answerer.call
        expect(chat).to have_received(:ask).with(
          include("[1]").and(include("[2]")).and(include("[3]"))
        )
      end

      it "includes each chunk's content in the prompt" do
        answerer.call
        chunks.each do |chunk|
          expect(chat).to have_received(:ask).with(include(chunk.content))
        end
      end

      it "returns the LLM response as :content" do
        result = answerer.call
        expect(result[:content]).to eq(answer)
      end

      it "returns the chunks as :chunks" do
        result = answerer.call
        expect(result[:chunks]).to eq(chunks)
      end

      it "returns a Hash with :content and :chunks keys" do
        result = answerer.call
        expect(result.keys).to contain_exactly(:content, :chunks)
      end
    end

    context "when initialized with no chunks" do
      subject(:answerer) { described_class.new([], question) }

      it "does not call RubyLLM.chat" do
        answerer.call
        expect(RubyLLM).not_to have_received(:chat)
      end

      it "returns ANSWER_UNAVAILABLE as :content" do
        result = answerer.call
        expect(result[:content]).to eq(described_class::ANSWER_UNAVAILABLE)
      end

      it "returns an empty array as :chunks" do
        result = answerer.call
        expect(result[:chunks]).to eq([])
      end

      it "returns a Hash with :content and :chunks keys" do
        result = answerer.call
        expect(result.keys).to contain_exactly(:content, :chunks)
      end
    end
  end

  describe "#stream" do
    let(:fragment_texts) { [ "Employees ", "may work ", "remotely [1]." ] }
    let(:fragments) { fragment_texts.map { |t| double(content: t) } }

    before do
      allow(chat).to receive(:ask) do |_prompt, &blk|
        fragments.each { |fragment| blk.call(fragment) }
        response
      end
    end

    context "when initialized with chunks" do
      it "yields each fragment's content to the block in order" do
        received = []
        answerer.stream { |fragment| received << fragment }
        expect(received).to eq(fragment_texts)
      end

      it "returns the accumulated content as :content" do
        result = answerer.stream { |fragment| fragment }
        expect(result[:content]).to eq(fragment_texts.join)
      end

      it "returns the chunks as :chunks" do
        result = answerer.stream { |fragment| fragment }
        expect(result[:chunks]).to eq(chunks)
      end

      it "returns a Hash with :content and :chunks keys" do
        result = answerer.stream { |fragment| fragment }
        expect(result.keys).to contain_exactly(:content, :chunks)
      end
    end

    context "when initialized with no chunks" do
      subject(:answerer) { described_class.new([], question) }

      it "does not call the block" do
        called = false
        answerer.stream { called = true }
        expect(called).to be(false)
      end

      it "returns ANSWER_UNAVAILABLE as :content" do
        result = answerer.stream { |fragment| fragment }
        expect(result[:content]).to eq(described_class::ANSWER_UNAVAILABLE)
      end

      it "returns an empty array as :chunks" do
        result = answerer.stream { |fragment| fragment }
        expect(result[:chunks]).to eq([])
      end
    end
  end
end
