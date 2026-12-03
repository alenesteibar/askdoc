# frozen_string_literal: true

require "json"
require "open3"
require "tmpdir"

RSpec.describe "factory/bin/validate-output" do
  subject(:run) { Open3.capture3(script_path, *arguments) }

  let(:script_path) { File.expand_path("../../bin/validate-output", __dir__) }
  let(:output_path) { File.join(Dir.mktmpdir, "review-1.json") }
  let(:arguments) { [ "review", output_path ] }
  let(:verdict) { "APPROVED" }
  let(:issues) { [] }
  let(:stdout) { JSON.parse(run[0]) }
  let(:exit_code) { run[2].exitstatus }

  before { File.write(output_path, JSON.generate(verdict: verdict, issues: issues)) }

  context "when the output lets the factory continue" do
    let(:expected_decision) { { "decision" => "APPROVED", "errors" => [] } }

    it "exits with 0" do
      expect(exit_code).to eq(0)
    end

    it "prints the decision as JSON" do
      expect(stdout).to eq(expected_decision)
    end
  end

  context "when the output is valid but requests changes" do
    let(:verdict) { "CHANGES_REQUESTED" }
    let(:issues) { [ { severity: "blocking", location: "app/models/user.rb:3", problem: "Bug" } ] }

    it "exits with 1" do
      expect(exit_code).to eq(1)
    end
  end

  context "when the output is invalid" do
    let(:issues) { [ { severity: "blocking", location: "app/models/user.rb:3", problem: "Bug" } ] }
    let(:expected_decision) { "INVALID" }

    it "exits with 2" do
      expect(exit_code).to eq(2)
    end

    it "prints the INVALID decision" do
      expect(stdout).to include("decision" => expected_decision)
    end
  end

  context "when the file does not exist" do
    let(:arguments) { [ "review", "missing.json" ] }

    it "exits with 2" do
      expect(exit_code).to eq(2)
    end
  end

  context "when the kind is unknown" do
    let(:arguments) { [ "implementer", output_path ] }

    it "exits with 2" do
      expect(exit_code).to eq(2)
    end
  end

  context "when arguments are missing" do
    let(:arguments) { [] }

    it "exits with 2" do
      expect(exit_code).to eq(2)
    end
  end
end
