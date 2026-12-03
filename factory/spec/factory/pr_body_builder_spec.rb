# frozen_string_literal: true

require_relative "../factory_helper"
require "fileutils"
require "tmpdir"

RSpec.describe Factory::PrBodyBuilder do
  subject(:result) { described_class.new(run_dir, base: "abc123", diff_stat: diff_stat).build }

  let(:run_dir) { Dir.mktmpdir }
  let(:diff_stat) { " app/models/user.rb | 4 ++--\n 1 file changed, 2 insertions(+), 2 deletions(-)" }
  let(:pr_writer_content) do
    <<~MD
      ## What was wrong
      Users could delete other accounts.

      ## What changes
      Deleting another user now returns 404.

      ## Why this way
      Scoping the lookup to the current user is simpler than a custom policy.

      ## Technical notes
      - Returns 404 instead of 403 to avoid leaking account IDs.

      ## Worth improving later
      - Extract the inline test string into a let variable.

      ## QA
      1. **Try deleting another user to confirm it fails.**
         `curl -X DELETE http://localhost:3000/users/2`
         Expect a 404 response.
    MD
  end
  let(:plan_content) do
    <<~MD
      ## Summary
      Scope the user lookup.

      ```json
      {"status": "PROCEED", "qa": "http"}
      ```
    MD
  end
  let(:plan_review_1) do
    {
      decision: "CHANGES_REQUESTED",
      errors: [],
      output: {
        verdict: "CHANGES_REQUESTED",
        issues: [ { id: "I1", severity: "blocking", location: "criterion 3", problem: "Old blocking issue." } ]
      }
    }
  end
  let(:plan_review_2) do
    {
      decision: "APPROVED",
      errors: [],
      output: {
        verdict: "APPROVED",
        issues: [ { id: "I1", severity: "suggestion", location: "criterion 6", problem: "Keep guard simple." } ]
      }
    }
  end
  let(:review_1) do
    {
      decision: "APPROVED",
      errors: [],
      output: {
        verdict: "APPROVED",
        issues: [ { id: "I1", severity: "suggestion", location: "spec/requests/users_spec.rb:12", problem: "Inline string." } ]
      }
    }
  end
  let(:qa_1) do
    {
      decision: "PASS",
      errors: [],
      output: {
        result: "PASS",
        checks: [
          { id: "C1", name: "http: DELETE another user", passed: true, expected: "404", actual: "404" }
        ]
      }
    }
  end
  let(:include_qa) { true }
  let(:include_screenshots) { true }

  before do
    File.write(File.join(run_dir, "pr-writer.md"), pr_writer_content)
    File.write(File.join(run_dir, "plan.md"), plan_content)
    File.write(File.join(run_dir, "plan-review-1.json"), JSON.generate(plan_review_1))
    File.write(File.join(run_dir, "plan-review-2.json"), JSON.generate(plan_review_2))
    File.write(File.join(run_dir, "review-1.json"), JSON.generate(review_1))

    if include_qa
      File.write(File.join(run_dir, "qa-1.json"), JSON.generate(qa_1))
    end

    if include_screenshots
      screenshots_dir = File.join(run_dir, "screenshots")
      FileUtils.mkdir_p(screenshots_dir)
      File.write(File.join(screenshots_dir, "users.png"), "png")
    end
  end

  after { FileUtils.rm_rf(run_dir) }

  context "when all artefacts are present" do
    let(:expected_sections_order) do
      [
        "## What was wrong",
        "## Technical notes",
        "## Worth improving later",
        "## QA",
        "<details><summary>Plan</summary>",
        "<details><summary>Reviews</summary>",
        "<details><summary>Automated QA</summary>",
        "<details><summary>Files changed</summary>"
      ]
    end
    let(:expected_plan_review_bullet) { "- suggestion | criterion 6 - Keep guard simple." }
    let(:expected_code_review_bullet) { "- suggestion | spec/requests/users_spec.rb:12 - Inline string." }
    let(:expected_qa_bullet) { "- C1 | http: DELETE another user | true | 404 | 404" }
    let(:expected_screenshot_line) { "- #{File.join(run_dir, 'screenshots', 'users.png')}" }

    it "is valid" do
      expect(result).to be_valid
    end

    it "places all sections in order" do
      positions = expected_sections_order.map { |heading| result.body.index(heading) }
      expect(positions).to eq(positions.compact.sort)
    end

    it "strips the json block from the plan" do
      expect(result.body).not_to include('"status": "PROCEED"')
    end

    it "uses only the final plan review in Reviews" do
      expect(result.body).not_to include("Old blocking issue.")
    end

    it "includes the final plan review issue bullet" do
      expect(result.body).to include(expected_plan_review_bullet)
    end

    it "includes the final code review issue bullet" do
      expect(result.body).to include(expected_code_review_bullet)
    end

    it "includes the automated QA check bullet" do
      expect(result.body).to include(expected_qa_bullet)
    end

    it "includes screenshot paths in Automated QA" do
      expect(result.body).to include(expected_screenshot_line)
    end

    it "includes the diff stat in Files changed" do
      expect(result.body).to include(diff_stat.strip)
    end
  end

  context "when optional pr-writer sections are omitted" do
    let(:pr_writer_content) do
      <<~MD
        ## What was wrong
        Users could delete other accounts.

        ## What changes
        Deleting another user now returns 404.

        ## Why this way
        Scoping the lookup is simpler than a custom policy.

        ## QA
        1. **Confirm deleting another user returns 404.**
           Expect a 404 response.
      MD
    end

    it "is valid" do
      expect(result).to be_valid
    end

    it "does not include Technical notes" do
      expect(result.body).not_to include("## Technical notes")
    end

    it "does not include Worth improving later" do
      expect(result.body).not_to include("## Worth improving later")
    end
  end

  context "when QA did not run" do
    let(:include_qa) { false }
    let(:include_screenshots) { false }

    it "is valid" do
      expect(result).to be_valid
    end

    it "omits the Automated QA section" do
      expect(result.body).not_to include("<details><summary>Automated QA</summary>")
    end
  end

  context "when a required section is missing" do
    let(:pr_writer_content) do
      <<~MD
        ## What was wrong
        Problem.

        ## What changes
        Fix.

        ## QA
        1. **Check it.**
           Expect pass.
      MD
    end
    let(:expected_error) { "missing required sections: Why this way" }

    it "is invalid" do
      expect(result).not_to be_valid
    end

    it "reports the missing section" do
      expect(result.errors).to include(expected_error)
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

        ## Extra notes
        Not allowed.

        ## QA
        1. **Check it.**
           Expect pass.
      MD
    end
    let(:expected_error) { "unknown sections: Extra notes" }

    it "is invalid" do
      expect(result).not_to be_valid
    end

    it "reports the unknown section" do
      expect(result.errors).to include(expected_error)
    end
  end
end
