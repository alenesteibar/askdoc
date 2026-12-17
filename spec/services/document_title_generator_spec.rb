# frozen_string_literal: true

require "rails_helper"

RSpec.describe DocumentTitleGenerator do
  subject(:generator) { described_class.new(document) }

  let(:document) { create(:document, :summarized) }
  let(:generated) { "Widget Manual" }
  let(:expected_title) { "Widget Manual" }
  let(:expected_model) { "gpt-5.4-nano" }
  let(:summary_text) { "A short overview." }
  let(:chat) { instance_double(RubyLLM::Chat) }
  let(:response) { instance_double(RubyLLM::Message, content: generated) }

  before do
    allow(RubyLLM).to receive(:chat).and_return(chat)
    allow(chat).to receive(:with_instructions).and_return(chat)
    allow(chat).to receive(:with_temperature).and_return(chat)
    allow(chat).to receive(:ask).and_return(response)
  end

  describe "#call" do
    subject(:title) { generator.call }

    it { is_expected.to eq(expected_title) }

    it "uses the title model" do
      title
      expect(RubyLLM).to have_received(:chat).with(model: expected_model)
    end

    it "bases the title on the summary" do
      title
      expect(chat).to have_received(:ask).with(a_string_including(summary_text))
    end

    context "when the title is padded" do
      let(:generated) { "  Widget Manual  " }

      it { is_expected.to eq(expected_title) }
    end

    context "when the title is too long" do
      let(:generated) { "a" * 100 }
      let(:expected_length) { 60 }

      it "truncates the title" do
        expect(title.length).to eq(expected_length)
      end
    end

    context "when the summary is unavailable" do
      let(:document) { create(:document, summary: "Could not generate summary") }
      let(:chunk_content) { "Chunk about gadgets." }

      before { create(:document_chunk, document: document, content: chunk_content) }

      it "falls back to the chunk text" do
        title
        expect(chat).to have_received(:ask).with(a_string_including(chunk_content))
      end
    end

    context "when there is no content" do
      let(:document) { create(:document) }

      it { is_expected.to be_nil }

      it "does not call the model" do
        title
        expect(RubyLLM).not_to have_received(:chat)
      end
    end

    context "when the model returns a blank title" do
      let(:generated) { " " }

      it { is_expected.to be_nil }
    end
  end
end
