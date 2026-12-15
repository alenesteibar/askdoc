# frozen_string_literal: true

require_relative "../factory_helper"
require "fileutils"
require "open3"
require "tmpdir"

RSpec.describe "factory/bin/pr-body" do
  subject(:run) { Open3.capture3(script_path, *arguments) }

  let(:script_path) { File.expand_path("../../bin/pr-body", __dir__) }
  let(:root) { Dir.mktmpdir }
  let(:run_dir) { File.join(root, "7") }
  let(:pr_body_path) { File.join(run_dir, "07-pr", "pr-body.md") }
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
  let(:qa_decision) do
    JSON.generate(
      decision: "PASS",
      errors: [],
      output: { result: "PASS", checks: [ { id: "C1", name: "http: health", passed: true, expected: "200", actual: "200" } ] }
    )
  end
  let(:run_files) do
    {
      "07-pr/output.md" => pr_writer_content,
      "01-planner-1/output.md" => "## Summary\nPlan.\n",
      "02-plan-review-1/output.json" => review_decision,
      "05-review-1/output.json" => review_decision,
      "06-qa-1/output.json" => qa_decision
    }
  end

  before do
    run_files.each do |relative_path, content|
      path = File.join(run_dir, relative_path)
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, content)
    end
  end

  after { FileUtils.rm_rf(root) }

  context "when the pr-writer output is valid" do
    it "exits with 0" do
      expect(exit_code).to eq(0)
    end

    it "writes pr-body.md inside the 07-pr folder with all collapsed sections" do
      run
      body = File.read(pr_body_path)
      expect(body).to include(
        "## What was wrong",
        "<details><summary>Plan</summary>",
        "<details><summary>Reviews</summary>",
        "<details><summary>Automated QA</summary>",
        "<details><summary>Files changed</summary>"
      )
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
    shared_examples "rejects incomplete run" do |missing_path, expected_message|
      let(:run_files) { super().except(missing_path) }

      it "exits with 2" do
        expect(exit_code).to eq(2)
      end

      it "prints a clear error to stderr" do
        expect(stderr).to include(expected_message)
      end

      it "does not write pr-body.md" do
        run
        expect(File.exist?(pr_body_path)).to be(false)
      end
    end

    context "when the plan is missing" do
      include_examples "rejects incomplete run", "01-planner-1/output.md", "missing 01-planner-<n>/output.md"
    end

    context "when the plan review decision is missing" do
      include_examples "rejects incomplete run", "02-plan-review-1/output.json", "missing 02-plan-review-<n>/output.json"
    end

    context "when the code review decision is missing" do
      include_examples "rejects incomplete run", "05-review-1/output.json", "missing 05-review-<n>/output.json"
    end

    context "when QA ran but its decision is missing" do
      before { FileUtils.mkdir_p(File.join(run_dir, "06-qa-1")) }

      include_examples "rejects incomplete run", "06-qa-1/output.json", "missing 06-qa-1/output.json"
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

  context "when 07-pr/protected-paths.txt lists protected files" do
    let(:run_files) { super().merge("07-pr/protected-paths.txt" => "Gemfile\n") }

    it "prepends a warning block to pr-body.md" do
      expect(exit_code).to eq(0)
      expect(File.read(pr_body_path)).to start_with("> [!WARNING]\n")
      expect(File.read(pr_body_path)).to include("- `Gemfile`")
    end
  end
end
