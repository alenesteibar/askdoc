# frozen_string_literal: true

require_relative "../factory_helper"
require "fileutils"
require "open3"
require "tmpdir"

RSpec.describe "factory/bin/validate-output" do
  subject(:run) { Open3.capture3(script_path, *arguments) }

  let(:script_path) { File.expand_path("../../bin/validate-output", __dir__) }
  let(:run_dir) { Dir.mktmpdir }
  let(:step_dir) { File.join(run_dir, "05-review-1") }
  let(:output_path) { File.join(step_dir, "output.md") }
  let(:decision_path) { File.join(step_dir, "output.json") }
  let(:kind) { "review" }
  let(:arguments) { [ kind, output_path ] }
  let(:verdict) { "APPROVED" }
  let(:issues) { [] }
  let(:blocking) { { id: "I1", severity: "blocking", location: "app/models/user.rb:3", problem: "Bug" } }
  let(:stdout) { JSON.parse(run[0]) }
  let(:written_decision) { run && JSON.parse(File.read(decision_path)) }
  let(:exit_code) { run[2].exitstatus }

  before do
    FileUtils.mkdir_p(step_dir)
    File.write(output_path, agent_output({ verdict: verdict, issues: issues }))
  end

  after { FileUtils.rm_rf(run_dir) }

  context "when the output lets the factory continue" do
    let(:expected_decision) { { "decision" => "APPROVED", "errors" => [], "output" => { "verdict" => "APPROVED", "issues" => [] } } }

    it "exits with 0" do
      expect(exit_code).to eq(0)
    end

    it "prints the decision as JSON" do
      expect(stdout).to eq(expected_decision)
    end

    it "writes the decision to output.json in the step folder" do
      expect(written_decision).to eq(expected_decision)
    end
  end

  context "when a plan review is valid but requests changes" do
    let(:kind) { "plan_review" }
    let(:verdict) { "CHANGES_REQUESTED" }
    let(:issues) { [ blocking.merge(location: "criterion 3") ] }

    it "exits with 1" do
      expect(exit_code).to eq(1)
    end
  end

  context "when the output is invalid" do
    let(:issues) { [ blocking ] }
    let(:expected_decision) { { "decision" => "INVALID", "output" => nil } }

    it "exits with 2" do
      expect(exit_code).to eq(2)
    end

    it "writes the INVALID decision without the output" do
      expect(written_decision).to include(expected_decision)
    end
  end

  context "when the file is not named output.md" do
    let(:output_path) { File.join(step_dir, "review-1.md") }

    it "exits with 2" do
      expect(exit_code).to eq(2)
    end

    it "writes no decision file" do
      run
      expect(Dir.children(step_dir)).to eq([ "review-1.md" ])
    end
  end

  context "when the file does not exist" do
    let(:arguments) { [ kind, "missing.md" ] }

    it "exits with 2" do
      expect(exit_code).to eq(2)
    end
  end

  context "when the kind is unknown" do
    let(:kind) { "implementer" }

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

  context "when validating qa with --mode" do
    let(:kind) { "qa" }
    let(:step_dir) { File.join(run_dir, "06-qa-1") }
    let(:mode) { "ui" }
    let(:arguments) { [ kind, output_path, "--mode", mode ] }
    let(:qa_result) { "PASS" }
    let(:checks) { [ { id: "C1", name: "http: health check", passed: true, expected: "200", actual: "200" } ] }

    before do
      File.write(output_path, agent_output({ result: qa_result, checks: checks }))
    end

    context "when mode is ui and no ui: check is present on PASS" do
      let(:expected_exit_code) { 2 }

      it "exits with 2" do
        expect(exit_code).to eq(expected_exit_code)
      end
    end

    context "when mode is ui and a ui: check is present on PASS" do
      let(:checks) { [ { id: "C1", name: "ui: banner visible", passed: true, expected: "shown", actual: "shown" } ] }
      let(:expected_exit_code) { 0 }

      it "exits with 0" do
        expect(exit_code).to eq(expected_exit_code)
      end
    end

    context "when mode is ui and it fails on an http check" do
      let(:qa_result) { "FAIL" }
      let(:checks) { [ { id: "C1", name: "http: health check", passed: false, expected: "200", actual: "500" } ] }
      let(:expected_exit_code) { 1 }

      it "exits with 1" do
        expect(exit_code).to eq(expected_exit_code)
      end
    end

    context "when mode is http with only http checks" do
      let(:mode) { "http" }
      let(:expected_exit_code) { 0 }

      it "exits with 0" do
        expect(exit_code).to eq(expected_exit_code)
      end
    end
  end

  context "when --mode is missing its argument" do
    let(:kind) { "qa" }
    let(:arguments) { [ kind, output_path, "--mode" ] }
    let(:expected_exit_code) { 2 }

    it "exits with 2" do
      expect(exit_code).to eq(expected_exit_code)
    end
  end

  context "when --mode is passed for a non-qa kind" do
    let(:arguments) { [ kind, output_path, "--mode", "ui" ] }
    let(:expected_exit_code) { 2 }

    it "exits with 2" do
      expect(exit_code).to eq(expected_exit_code)
    end
  end

  context "when --mode has an unknown value" do
    let(:kind) { "qa" }
    let(:arguments) { [ kind, output_path, "--mode", "none" ] }
    let(:expected_exit_code) { 2 }

    it "exits with 2" do
      expect(exit_code).to eq(expected_exit_code)
    end
  end
end
