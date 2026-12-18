# frozen_string_literal: true

require "rails_helper"

RSpec.describe LexicalQueryBuilder do
  subject(:query) { described_class.new(question).call }

  let(:question) { "annex parking rules" }

  context "when the question has several keywords" do
    let(:expected_query) { "annex | parking | rules" }

    it { is_expected.to eq(expected_query) }
  end

  context "when the question has English stopwords" do
    let(:question) { "What is the parking policy?" }
    let(:expected_query) { "parking | policy" }

    it { is_expected.to eq(expected_query) }
  end

  context "when the question has Spanish stopwords" do
    let(:question) { "¿Cuál es la penalización del garaje?" }
    let(:expected_query) { "penalización | garaje" }

    it { is_expected.to eq(expected_query) }
  end

  context "when the question has error codes" do
    let(:question) { "What does E04 mean for A100?" }
    let(:expected_query) { "e04 | mean | a100" }

    it { is_expected.to eq(expected_query) }
  end

  context "when the question has hyphenated codes" do
    let(:question) { "Check ALM-114 and S-22" }
    let(:expected_query) { "check | alm <-> 114 | s <-> 22" }

    it { is_expected.to eq(expected_query) }
  end

  context "when the question has tsquery metacharacters" do
    let(:question) { "parking:* & !(pool) 'x'" }
    let(:expected_query) { "parking | pool | x" }

    it { is_expected.to eq(expected_query) }
  end

  context "when a token is repeated" do
    let(:question) { "pool Pool POOL" }
    let(:expected_query) { "pool" }

    it { is_expected.to eq(expected_query) }
  end

  context "when the question is punctuation only" do
    let(:question) { "???" }

    it { is_expected.to be_nil }
  end

  context "when the question has contractions or possessives" do
    let(:question) { "What's the user's parking policy?" }
    let(:expected_query) { "user | parking | policy" }

    it { is_expected.to eq(expected_query) }
  end

  context "when the question is blank" do
    let(:question) { nil }

    it { is_expected.to be_nil }
  end

  context "when the question is stopwords only" do
    let(:question) { "what is the" }

    it { is_expected.to be_nil }
  end
end
