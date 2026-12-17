# frozen_string_literal: true

require "rails_helper"

RSpec.describe DocumentTitleSuggester do
  subject(:suggester) { described_class.new(io, chat: chat) }

  let(:io) { file_fixture(fixture_name).open }
  let(:fixture_name) { "sample.pdf" }
  let(:pdf_text) { "Hello PDF" }
  let(:title) { "Hello PDF" }
  let(:temperature) { 0.2 }
  let(:max_title_length) { 80 }
  let(:chat) { instance_double(RubyLLM::Chat) }
  let(:response) { instance_double(RubyLLM::Message, content: title) }

  before do
    allow(chat).to receive_messages(with_instructions: chat, with_temperature: chat, ask: response)
  end

  after { io.close }

  describe "#call" do
    it "returns the generated title" do
      expect(suggester.call).to eq(title)
    end

    it "asks with the text of the first pages" do
      suggester.call
      expect(chat).to have_received(:ask).with(pdf_text)
    end

    it "sets a low temperature" do
      suggester.call
      expect(chat).to have_received(:with_temperature).with(temperature)
    end

    context "when the response has surrounding whitespace" do
      let(:response) { instance_double(RubyLLM::Message, content: "  #{title}\n") }

      it "strips it" do
        expect(suggester.call).to eq(title)
      end
    end

    context "when the response is longer than the maximum title length" do
      let(:response) { instance_double(RubyLLM::Message, content: "A" * (max_title_length + 20)) }

      it "truncates the title" do
        expect(suggester.call.length).to eq(max_title_length)
      end
    end

    context "when the response is blank" do
      let(:response) { instance_double(RubyLLM::Message, content: "") }

      it "returns nil" do
        expect(suggester.call).to be_nil
      end
    end

    context "when the PDF has no readable text" do
      let(:fixture_name) { "pages_100.pdf" }

      it "returns nil" do
        expect(suggester.call).to be_nil
      end

      it "does not call the model" do
        suggester.call
        expect(chat).not_to have_received(:ask)
      end
    end

    context "when the file is not a valid PDF" do
      let(:fixture_name) { "sample.txt" }

      it "returns nil" do
        expect(suggester.call).to be_nil
      end
    end
  end

  describe "system prompt" do
    let(:own_title_rule) { "If the document states its own title" }
    let(:document_kind_rule) { "Do not start\nwith the kind of document" }
    let(:date_rule) { "do\nnot include dates" }
    let(:language_rule) { "never translate it" }

    before { suggester.call }

    it "prefers the title the document already states" do
      expect(chat).to have_received(:with_instructions).with(include(own_title_rule))
    end

    it "forbids opening with the kind of document" do
      expect(chat).to have_received(:with_instructions).with(include(document_kind_rule))
    end

    it "forbids dates that are not the subject" do
      expect(chat).to have_received(:with_instructions).with(include(date_rule))
    end

    it "keeps the language of the document" do
      expect(chat).to have_received(:with_instructions).with(include(language_rule))
    end
  end
end
