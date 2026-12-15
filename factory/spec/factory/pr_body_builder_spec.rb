# frozen_string_literal: true

require_relative "../factory_helper"
require "fileutils"
require "tmpdir"

RSpec.describe Factory::PrBodyBuilder do
  subject(:result) { described_class.new(run_dir, base: "abc123", diff_stat: diff_stat, root: root).build }

  let(:root) { Dir.mktmpdir }
  let(:run_dir) { File.join(root, ".factory", "runs", "7") }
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
  let(:initial_plan_content) do
    <<~MD
      ## Summary
      Draft plan.

      ```json
      {"status": "PROCEED", "qa": "http"}
      ```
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
        issues: [ { id: "I1", severity: "blocking", location: "criterion 3 (All entry points)", problem: "Old blocking issue." } ]
      }
    }
  end
  let(:plan_review_2) do
    {
      decision: "APPROVED",
      errors: [],
      output: {
        verdict: "APPROVED",
        issues: [ { id: "I1", severity: "suggestion", location: "criterion 6 (Simplicity)", problem: "Keep guard simple." } ]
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
  let(:run_files) do
    {
      "07-pr/output.md" => pr_writer_content,
      "01-planner-1/output.md" => initial_plan_content,
      "01-planner-2/output.md" => plan_content,
      "02-plan-review-1/output.json" => JSON.generate(plan_review_1),
      "02-plan-review-2/output.json" => JSON.generate(plan_review_2),
      "05-review-1/output.json" => JSON.generate(review_1),
      "06-qa-1/output.json" => JSON.generate(qa_1),
      "06-qa-1/screenshots/users.png" => "png",
      "06-qa-1/playwright/trace.zip" => "zip"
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
    let(:expected_plan_review_list) { "**Plan review**\n- suggestion | criterion 6 (Simplicity) - Keep guard simple." }
    let(:expected_code_review_list) { "**Code review**\n- suggestion | spec/requests/users_spec.rb:12 - Inline string." }
    let(:expected_qa_bullet) { "- C1 | http: DELETE another user | true | 404 | 404" }
    let(:expected_screenshot_line) { "- .factory/runs/7/06-qa-1/screenshots/users.png" }
    let(:expected_playwright_line) { "- .factory/runs/7/06-qa-1/playwright/" }
    let(:expected_final_plan_text) { "Scope the user lookup." }
    let(:expected_draft_plan_text) { "Draft plan." }
    let(:expected_closing_line) { "\n\nCloses #7\n" }

    it "is valid" do
      expect(result).to be_valid
    end

    it "ends by closing the run's issue" do
      expect(result.body).to end_with(expected_closing_line)
    end

    it "places all sections in order" do
      positions = expected_sections_order.map { |heading| result.body.index(heading) }
      expect(positions).to eq(positions.compact.sort)
    end

    it "strips the json block from the plan" do
      expect(result.body).not_to include('"status": "PROCEED"')
    end

    it "includes the final plan in Plan" do
      expect(result.body).to include(expected_final_plan_text)
    end

    it "omits the superseded draft plan from Plan" do
      expect(result.body).not_to include(expected_draft_plan_text)
    end

    it "uses only the final plan review in Reviews" do
      expect(result.body).not_to include("Old blocking issue.")
    end

    it "lists the final plan review issues under Plan review" do
      expect(result.body).to include(expected_plan_review_list)
    end

    it "lists the final code review issues under Code review" do
      expect(result.body).to include(expected_code_review_list)
    end

    it "includes the automated QA check bullet" do
      expect(result.body).to include(expected_qa_bullet)
    end

    it "lists screenshot paths relative to the repo root" do
      expect(result.body).to include(expected_screenshot_line)
    end

    it "lists the playwright folder relative to the repo root" do
      expect(result.body).to include(expected_playwright_line)
    end

    it "includes the diff stat in Files changed" do
      expect(result.body).to include(diff_stat.strip)
    end
  end

  context "when the run folder is a test run" do
    let(:run_dir) { File.join(root, ".factory", "runs", "7-test") }
    let(:expected_final_plan_text) { "Scope the user lookup." }
    let(:expected_draft_plan_text) { "Draft plan." }
    let(:expected_closing_line) { "\n\nCloses #7\n" }

    it "closes the issue the run is for" do
      expect(result.body).to end_with(expected_closing_line)
    end
  end

  context "when the run folder name is not an issue number" do
    let(:run_dir) { File.join(root, ".factory", "runs", "scratch") }
    let(:expected_error) { "run folder name must be the issue number: #{run_dir}" }

    it "reports the error" do
      expect(result.errors).to include(expected_error)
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

  context "when a review has no issues" do
    let(:review_1) { { decision: "APPROVED", errors: [], output: { verdict: "APPROVED", issues: [] } } }
    let(:expected_code_review_list) { "**Code review**\nNo issues." }

    it "says so under Code review" do
      expect(result.body).to include(expected_code_review_list)
    end
  end

  context "when playwright folder is empty" do
    let(:run_files) { super().reject { |relative_path, _| relative_path.start_with?("06-qa-1/playwright/") } }

    before { FileUtils.mkdir_p(File.join(run_dir, "06-qa-1", "playwright")) }

    it "omits the Playwright output section" do
      expect(result.body).not_to include("**Playwright output**")
    end
  end

  context "when QA did not run" do
    let(:run_files) { super().reject { |relative_path, _| relative_path.start_with?("06-qa-") } }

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

  context "when a required run file is missing" do
    let(:run_files) { super().except(missing_file) }

    context "when the pr-writer output is missing" do
      let(:missing_file) { "07-pr/output.md" }
      let(:expected_error) { "missing 07-pr/output.md in #{run_dir}" }

      it "reports the missing file" do
        expect(result.errors).to include(expected_error)
      end
    end

    context "when the latest planner folder has no output.md" do
      let(:missing_file) { "01-planner-2/output.md" }
      let(:expected_error) { "missing 01-planner-2/output.md in #{run_dir}" }

      before { FileUtils.mkdir_p(File.join(run_dir, "01-planner-2")) }

      it "is invalid" do
        expect(result).not_to be_valid
      end

      it "reports the missing file" do
        expect(result.errors).to include(expected_error)
      end
    end

    context "when the code review decision is missing" do
      let(:missing_file) { "05-review-1/output.json" }
      let(:expected_error) { "missing 05-review-<n>/output.json in #{run_dir}" }

      it "reports the missing step" do
        expect(result.errors).to include(expected_error)
      end
    end

    context "when the latest QA folder has no decision" do
      let(:missing_file) { "06-qa-1/output.json" }
      let(:expected_error) { "missing 06-qa-1/output.json in #{run_dir}" }

      it "reports the missing file" do
        expect(result.errors).to include(expected_error)
      end
    end
  end

  context "when every planner folder is missing" do
    let(:run_files) { super().reject { |relative_path, _| relative_path.start_with?("01-planner-") } }
    let(:expected_error) { "missing 01-planner-<n>/output.md in #{run_dir}" }

    it "is invalid" do
      expect(result).not_to be_valid
    end

    it "reports the missing step" do
      expect(result.errors).to include(expected_error)
    end
  end

  context "when every plan review folder is missing" do
    let(:run_files) { super().reject { |relative_path, _| relative_path.start_with?("02-plan-review-") } }
    let(:expected_error) { "missing 02-plan-review-<n>/output.json in #{run_dir}" }

    it "reports the missing step" do
      expect(result.errors).to include(expected_error)
    end
  end

  context "when 07-pr/protected-paths.txt lists changed protected files" do
    let(:run_files) { super().merge("07-pr/protected-paths.txt" => "Gemfile\nGemfile.lock\n") }

    it "starts the PR body with a warning block listing the files" do
      expect(result.body).to start_with("> [!WARNING]\n")
      expect(result.body).to include("- `Gemfile`", "- `Gemfile.lock`")
    end
  end

  context "when 07-pr/protected-paths.txt is empty" do
    let(:run_files) { super().merge("07-pr/protected-paths.txt" => "") }

    it "starts with the pr-writer content without a warning block" do
      expect(result.body).to start_with("## What was wrong")
    end
  end

  context "when planner and pr-writer outputs have uniform harness indentation" do
    let(:pr_writer_content) { super().gsub(/^/, "  ") }
    let(:plan_content) { super().gsub(/^/, "  ") }
    let(:expected_plan_block) { "<details><summary>Plan</summary>\n\n## Summary\nScope the user lookup.\n\n</details>" }

    it "is valid" do
      expect(result).to be_valid
    end

    it "dedents the plan content cleanly" do
      expect(result.body).to include(expected_plan_block)
    end
  end

  context "when planner rounds reach double digits" do
    let(:round_ten_plan) { "## Summary\nTenth revision.\n\n```json\n{\"status\": \"PROCEED\", \"qa\": \"http\"}\n```\n" }
    let(:run_files) { super().merge("01-planner-10/output.md" => round_ten_plan) }
    let(:expected_round_ten_text) { "Tenth revision." }

    it "selects the highest numbered round numerically" do
      expect(result.body).to include(expected_round_ten_text)
    end
  end
end
