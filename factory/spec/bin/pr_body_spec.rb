# frozen_string_literal: true

require_relative "../factory_helper"
require "fileutils"
require "open3"
require "tmpdir"

RSpec.describe "factory/bin/pr-body" do
  subject(:run) { Open3.capture3(script_path, *arguments) }

  let(:script_path) { File.expand_path("../../bin/pr-body", __dir__) }
  let(:run_dir) { Dir.mktmpdir }
  let(:pr_body_path) { File.join(run_dir, "06-pr", "pr-body.md") }
  let(:arguments) { [ run_dir, "HEAD" ] }
  let(:pr_writer_content) do
    <<~MD
      ## What was wrong
      Problem.

      ## What changes
      Fix.

      ## Why this way
      Simpler than alternatives.

      ## QA
      1. **Verify behaviour.**
         Expect pass.
    MD
  end
  let(:exit_code) { run[2].exitstatus }
  let(:stderr) { run[1] }

  let(:review_decision) { JSON.generate(decision: "APPROVED", errors: [], output: { verdict: "APPROVED", issues: [] }) }
  let(:run_files) do
    {
      "06-pr/pr-writer.md" => pr_writer_content,
      "01-planner/output.md" => "## Summary\nPlan.\n",
      "02-plan-review-1/output.json" => review_decision,
      "04-review-1/output.json" => review_decision
    }
  end

  before do
    run_files.each do |relative_path, content|
      path = File.join(run_dir, relative_path)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, content)
    end
  end

  after { FileUtils.rm_rf(run_dir) }

  context "when the pr-writer output is valid" do
    it "exits with 0" do
      expect(exit_code).to eq(0)
    end

    it "writes pr-body.md inside the 06-pr folder" do
      run
      expect(File.read(pr_body_path)).to include("## What was wrong")
    end
  end

  context "when a required section is missing" do
    let(:pr_writer_content) { "## What was wrong\nProblem.\n" }
    let(:expected_error) { "missing required sections: What changes, Why this way, QA" }

    it "exits with 2" do
      expect(exit_code).to eq(2)
    end

    it "prints a clear error to stderr" do
      expect(stderr).to include(expected_error)
    end

    it "does not write pr-body.md" do
      run
      expect(File.exist?(pr_body_path)).to be(false)
    end
  end

  context "when an unknown section is present" do
    let(:pr_writer_content) do
      <<~MD
        ## What was wrong
        Problem.

        ## What changes
        Fix.

        ## Why this way
        Simpler.

        ## Files changed
        Not allowed here.

        ## QA
        1. **Check.**
           Expect pass.
      MD
    end
    let(:expected_error) { "unknown sections: Files changed" }

    it "exits with 2" do
      expect(exit_code).to eq(2)
    end

    it "prints the unknown section to stderr" do
      expect(stderr).to include(expected_error)
    end
  end

  context "when a required step file is missing" do
    let(:run_files) { super().except("01-planner/output.md") }
    let(:expected_error) { "missing 01-planner/output.md" }

    it "exits with 2" do
      expect(exit_code).to eq(2)
    end

    it "prints the missing file to stderr" do
      expect(stderr).to include(expected_error)
    end
  end

  context "when arguments are missing" do
    let(:arguments) { [] }

    it "exits with 2" do
      expect(exit_code).to eq(2)
    end
  end

  context "when the run folder does not exist" do
    let(:arguments) { [ File.join(run_dir, "missing") ] }

    it "exits with 2" do
      expect(exit_code).to eq(2)
    end
  end
end
