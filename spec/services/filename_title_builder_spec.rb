# frozen_string_literal: true

require "rails_helper"

RSpec.describe FilenameTitleBuilder do
  subject(:title) { described_class.new(filename).call }

  let(:filename) { "scan_0042.pdf" }
  let(:expected_title) { "Scan 0042" }

  it { is_expected.to eq(expected_title) }

  context "when the filename uses hyphens and underscores" do
    let(:filename) { "my-file_name.pdf" }
    let(:expected_title) { "My file name" }

    it { is_expected.to eq(expected_title) }
  end

  context "when the filename has extra whitespace" do
    let(:filename) { "  my   report  .pdf" }
    let(:expected_title) { "My report" }

    it { is_expected.to eq(expected_title) }
  end

  context "when the filename is nil" do
    let(:filename) { nil }
    let(:expected_title) { "Untitled document" }

    it { is_expected.to eq(expected_title) }
  end

  context "when the filename has no readable characters" do
    let(:filename) { "___.pdf" }
    let(:expected_title) { "Untitled document" }

    it { is_expected.to eq(expected_title) }
  end
end
