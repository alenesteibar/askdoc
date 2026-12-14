# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("eval/harness/grader").to_s

RSpec.describe Grader do
  subject(:grader) { described_class.new }

  describe "#grade" do
    subject(:grade) { grader.grade(answer, expected: expected, forbidden: forbidden) }

    let(:expected) { [ "3,750 euros" ] }
    let(:forbidden) { [ "2,500 euros" ] }

    context "when the answer contains the expected string" do
      let(:answer) { "The tenant paid a deposit of 3,750 euros [1]." }

      it { is_expected.to eq(:correct) }
    end

    context "when the answer uses the euro symbol instead of the word" do
      let(:answer) { "The tenant paid a deposit of €3,750 [1]." }

      it { is_expected.to eq(:correct) }
    end

    context "when the answer differs from the expected string only in case" do
      let(:expected) { [ "eleven" ] }
      let(:forbidden) { [ "twelve" ] }
      let(:answer) { "Eleven olive growers founded the cooperative [1]." }

      it { is_expected.to eq(:correct) }
    end

    context "when the answer also contains a forbidden string" do
      let(:answer) { "The deposit is 3,750 euros [1], or 2,500 euros according to [2]." }

      it { is_expected.to eq(:wrong) }
    end

    context "when the forbidden string differs only in case and currency format" do
      let(:answer) { "The deposit is 3,750 euros [1], or €2,500 according to [2]." }

      it { is_expected.to eq(:wrong) }
    end

    context "when the answer misses the expected string" do
      let(:answer) { "The tenant paid a deposit of 1,250 euros [1]." }

      it { is_expected.to eq(:wrong) }
    end

    context "when the answer starts with the unavailable sentence" do
      let(:answer) { "I could not find an answer in your documents.\n\nThe excerpts mention 3,750 euros." }

      it { is_expected.to eq(:not_found) }
    end
  end

  describe "#recall_at_k" do
    subject(:recall) { grader.recall_at_k(user, question, expected: expected) }

    let(:user) { build(:user) }
    let(:question) { "What deposit did the tenant pay?" }
    let(:expected) { [ "3,750 euros" ] }
    let(:chunk_content) { "A deposit of €3,750 is handed over at signature." }
    let(:chunks) { [ build(:document_chunk, id: 7, content: chunk_content) ] }
    let(:retriever) { instance_double(ChunkRetriever, call: chunks) }
    let(:chunk_ids) { [ 7 ] }

    before { allow(ChunkRetriever).to receive(:new).with(user, question).and_return(retriever) }

    context "when the retrieved chunks contain the expected string after normalization" do
      it { is_expected.to eq([ true, chunk_ids ]) }
    end

    context "when the retrieved chunks miss the expected string" do
      let(:chunk_content) { "The monthly rent is 1,250 euros." }

      it { is_expected.to eq([ false, chunk_ids ]) }
    end
  end
end
