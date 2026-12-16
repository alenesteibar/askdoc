# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("eval/harness/reporter").to_s

RSpec.describe Reporter do
  subject(:reporter) { described_class.new(results, label: "test", settings: {}) }

  let(:output_dir) { Pathname.new(Dir.mktmpdir) }
  let(:single_run) { { run: 1, multi_turn: false, grade: :wrong, recall_at_k: false } }
  let(:multi_turn_hit) { { run: 1, multi_turn: true, grade: :correct, recall_at_k: true } }
  let(:multi_turn_miss) { { run: 1, multi_turn: true, grade: :wrong, recall_at_k: false } }
  let(:results) do
    [
      { id: "s1", document: "a.pdf", runs: [ single_run ] },
      { id: "m1", document: "a.pdf", runs: [ multi_turn_hit ] },
      { id: "m2", document: "a.pdf", runs: [ multi_turn_miss ] }
    ]
  end

  before { stub_const("Reporter::OUTPUT_DIR", output_dir) }

  describe "#print_table" do
    context "when there are multi-turn runs" do
      let(:expected_line) { "Multi-turn: correct 1/2, recall@k 1/2" }

      it { expect { reporter.print_table }.to output(/^#{Regexp.escape(expected_line)}$/).to_stdout }
    end

    context "when there are no multi-turn runs" do
      let(:results) { [ { id: "s1", document: "a.pdf", runs: [ single_run ] } ] }

      it { expect { reporter.print_table }.not_to output(/Multi-turn/).to_stdout }
    end
  end

  describe "#write_json" do
    subject(:json) { JSON.parse(File.read(reporter.write_json)) }

    let(:expected_multi_turn) { { "runs" => 2, "correct" => 1, "recall_hits" => 1 } }
    let(:expected_flag) { { "multi_turn" => true } }

    before { allow($stdout).to receive(:puts) }

    it "includes the multi-turn summary" do
      expect(json["summary"]["multi_turn"]).to eq(expected_multi_turn)
    end

    it "marks multi-turn runs" do
      expect(json["results"][1]["runs"][0]).to include(expected_flag)
    end
  end
end
