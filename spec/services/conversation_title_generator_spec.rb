# frozen_string_literal: true

require "rails_helper"

RSpec.describe ConversationTitleGenerator do
  subject(:generator) { described_class.new(content) }

  let(:content) { "What is the remote work policy for full-time employees?" }
  let(:title) { "Remote Work Policy for Full-Time Employees" }
  let(:model) { "claude-haiku-4-5" }
  let(:temperature) { 0.3 }
  let(:max_input_length) { 500 }
  let(:max_title_length) { 60 }
  let(:chat) { instance_double(RubyLLM::Chat) }
  let(:response) { instance_double(RubyLLM::Message, content: title) }

  before do
    allow(RubyLLM).to receive(:chat).and_return(chat)
    allow(chat).to receive(:with_instructions).and_return(chat)
    allow(chat).to receive(:with_temperature).and_return(chat)
    allow(chat).to receive(:ask).and_return(response)
  end

  describe "#call" do
    it "calls RubyLLM.chat with claude-haiku-4-5" do
      generator.call
      expect(RubyLLM).to have_received(:chat).with(model: model)
    end

    it "instructs the model to produce a title of maximum 60 characters without quotes" do
      generator.call
      expect(chat).to have_received(:with_instructions).with(
        include("maximum #{max_title_length} characters").and(include("no quotes"))
      )
    end

    it "sets temperature to 0.3" do
      generator.call
      expect(chat).to have_received(:with_temperature).with(temperature)
    end

    it "asks with the message content" do
      generator.call
      expect(chat).to have_received(:ask).with(content)
    end

    it "returns the generated title" do
      expect(generator.call).to eq(title)
    end

    context "when content exceeds 500 characters" do
      subject(:generator) { described_class.new(long_content) }

      let(:long_content) { "a" * (max_input_length + 100) }
      let(:expected_input) { "a" * max_input_length }

      it "truncates content to 500 characters before sending" do
        generator.call
        expect(chat).to have_received(:ask).with(expected_input)
      end
    end

    context "when response exceeds 60 characters" do
      let(:long_title) { "A" * (max_title_length + 20) }
      let(:response) { instance_double(RubyLLM::Message, content: long_title) }

      it "truncates the returned title to 60 characters" do
        expect(generator.call.length).to be <= max_title_length
      end
    end

    context "when response has leading/trailing whitespace" do
      let(:response) { instance_double(RubyLLM::Message, content: "  #{title}  ") }

      it "strips whitespace from the title" do
        expect(generator.call).to eq(title)
      end
    end
  end
end
