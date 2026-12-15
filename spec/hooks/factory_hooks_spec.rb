# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "tmpdir"

RSpec.describe "Claude factory PreToolUse hooks" do
  subject(:exit_code) do
    _stdout, _stderr, status = Open3.capture3(script_path, stdin_data: payload)
    status.exitstatus
  end

  let(:allowed_exit_code) { 0 }
  let(:blocked_exit_code) { 2 }
  let(:payload) { JSON.generate(tool_input: { command: command }) }

  shared_examples "a fail-closed hook" do
    context "when stdin is invalid JSON" do
      let(:payload) { "{not valid json" }

      it "fails closed" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when a sourced helper is missing" do
      let(:command) { "ls" }
      let(:isolated_dir) { Dir.mktmpdir }
      let(:script_path) do
        isolated_script = File.join(isolated_dir, File.basename(source_script_path))
        FileUtils.cp(source_script_path, isolated_script)
        isolated_script
      end

      after { FileUtils.rm_rf(isolated_dir) }

      it "fails closed" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end
  end

  shared_examples "a hook that only lists issue numbers" do
    context "when picking the next issue as factory-run step 0 does" do
      let(:command) do
        <<~SH
          for n in $(gh issue list --state open --search 'sort:created-asc' --limit 100 --json number --jq '.[].number'); do
            echo "$n"; break
          done
        SH
      end

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end

    context "when listing issues with titles" do
      let(:command) { "gh issue list --json number,title" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when listing issue bodies and comments" do
      let(:command) { "gh issue list --json body,comments" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when listing issues without --json" do
      let(:command) { "gh issue list" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when repeating --json to request more fields" do
      let(:command) { "gh issue list --json number --json body" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when a subcommand merely starts with list" do
      let(:command) { "gh issue listx --json number" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when chaining issue list with a disallowed gh command" do
      let(:command) { "gh issue list --json number; gh pr merge 1" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end
  end

  describe ".claude/hooks/factory-guard.sh" do
    let(:source_script_path) { File.expand_path("../../.claude/hooks/factory-guard.sh", __dir__) }
    let(:script_path) { source_script_path }

    it_behaves_like "a fail-closed hook"

    context "when merging a PR" do
      let(:command) { "gh pr merge 123" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when calling gh api" do
      let(:command) { "gh api repos/owner/repo/pulls/1/merge" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when listing PRs with gh" do
      let(:command) { "gh pr list" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when commenting on an issue with gh" do
      let(:command) { "gh issue comment 123 --body 'hi'" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when invoking bare gh" do
      let(:command) { "gh" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when chaining an allowed gh command with a disallowed one" do
      let(:command) { "gh issue view 123 && gh pr merge 123" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when nesting a disallowed gh command inside command substitution" do
      let(:command) { 'gh pr create --title "$(gh api /user)"' }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when nesting a disallowed gh command inside backticks" do
      let(:command) { 'gh pr create --title "`gh pr list`"' }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running a disallowed gh command on a second line" do
      let(:command) { "gh issue view 123\ngh api /user" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running a disallowed gh command by absolute path" do
      let(:command) { "/usr/bin/gh api /user" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running a disallowed gh command through env" do
      let(:command) { "env gh pr merge 123" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when force-pushing with --force" do
      let(:command) { "git push --force origin feat" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when force-pushing with git -C" do
      let(:command) { "git -C . push --force origin feat" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when force-pushing inside backticks" do
      let(:command) { "`git push -f origin feat`" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when force-pushing with --force-with-lease" do
      let(:command) { "git push --force-with-lease origin feat" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when force-pushing with -f" do
      let(:command) { "git push -f origin feat" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when force-pushing with combined short flags" do
      let(:command) { "git push -uf origin feat" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when force-pushing with a + refspec" do
      let(:command) { "git push origin +HEAD:feat" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when pushing directly to main" do
      let(:command) { "git push origin main" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when pushing to main with git -C" do
      let(:command) { "git -C /tmp/repo push origin main" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when pushing to main inside command substitution" do
      let(:command) { "x=$(git push origin main)" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when pushing via HEAD:main refspec" do
      let(:command) { "git push origin HEAD:main" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when pushing to main via a full ref" do
      let(:command) { "git push origin HEAD:refs/heads/main" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running rm -rf" do
      let(:command) { "rm -rf tmp" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running rm -rf inside command substitution" do
      let(:command) { "x=$(rm -rf tmp)" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running rm -fr" do
      let(:command) { "rm -fr tmp" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running rm -r -f" do
      let(:command) { "rm -r -f tmp" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running rm -Rf" do
      let(:command) { "rm -Rf tmp" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running a harmless command" do
      let(:command) { "ls" }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end

    context "when a word merely contains gh" do
      let(:command) { "echo high" }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end

    context "when pushing a factory branch" do
      let(:command) { "git push -u origin factory/123-fix" }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end

    context "when chaining git push of a factory branch with gh pr create --base main" do
      let(:command) { "git push -u origin factory/123-fix && gh pr create --base main --body-file .factory/runs/123/07-pr/pr-body.md" }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end

    context "when chaining git push of a factory branch with a command using -f" do
      let(:command) { "git push -u origin factory/123-fix && rm -f tmp/file.txt" }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end

    context "when chaining a safe git push with a push to main" do
      let(:command) { "git push -u origin factory/123-fix && git push origin main" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when chaining a safe git push with a force push" do
      let(:command) { "git push -u origin factory/123-fix; git push -f origin factory/123-fix" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when pushing to main across a line continuation" do
      let(:command) { "git push \\\norigin main" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when force-pushing after a redirection" do
      let(:command) { "git push >/dev/null 2>&1 --force origin feat" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when pushing to main after a command substitution" do
      let(:command) { "git push $(echo origin) main" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when pushing to main after backticks" do
      let(:command) { "git push `echo origin` main" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when pushing to main after a quoted semicolon" do
      let(:command) { 'git push -o "a;b" origin main' }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when pushing to a quoted main ref" do
      let(:command) { 'git push origin "main"' }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when viewing an issue with gh" do
      let(:command) { "gh issue view 123 --json title,body" }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end

    it_behaves_like "a hook that only lists issue numbers"

    context "when creating a PR" do
      let(:command) { "gh pr create --title 'Fix bug'" }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end

    context "when removing a single file" do
      let(:command) { "rm tmp/file.txt" }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end

    context "when pushing a branch whose name starts with main" do
      let(:command) { "git push origin main-fix" }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end

    context "when recording the base commit of the run" do
      let(:command) { "mkdir -p .factory/runs/123 && git rev-parse HEAD > .factory/runs/123/base-sha" }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end

    context "when diffing against the recorded base commit" do
      let(:command) { 'git diff "$(cat .factory/runs/123/base-sha)"...HEAD' }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end
  end

  describe ".claude/hooks/implementer-guard.sh" do
    let(:source_script_path) { File.expand_path("../../.claude/hooks/implementer-guard.sh", __dir__) }
    let(:script_path) { source_script_path }

    it_behaves_like "a fail-closed hook"

    context "when running git push" do
      let(:command) { "git push -u origin factory/123-fix" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running git push with -C" do
      let(:command) { "git -C /tmp/repo push origin HEAD" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running git push inside command substitution" do
      let(:command) { "x=$(git -C . push)" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running git push inside backticks" do
      let(:command) { "x=`git push`" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running gh pr create" do
      let(:command) { "gh pr create --title 'Fix bug'" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running gh issue view" do
      let(:command) { "gh issue view 123" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running gh inside command substitution" do
      let(:command) { "x=$(gh pr list)" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running gh inside backticks" do
      let(:command) { "x=`gh api /user`" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running gh on a second line" do
      let(:command) { "echo ok\ngh issue view 123" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running gh through env" do
      let(:command) { "env gh pr list" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running gh by absolute path" do
      let(:command) { "/usr/bin/gh pr list" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running rm -rf" do
      let(:command) { "rm -rf tmp" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running rm -rf inside command substitution" do
      let(:command) { "x=$(rm -rf tmp)" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when removing a single file" do
      let(:command) { "rm tmp/file.txt" }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end

    context "when committing locally" do
      let(:command) { "git commit -m 'Implement fix'" }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end

    context "when running specs in Docker" do
      let(:command) { "docker compose exec -T web bin/rspec" }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end
  end

  describe ".claude/hooks/qa-guard.sh" do
    let(:source_script_path) { File.expand_path("../../.claude/hooks/qa-guard.sh", __dir__) }
    let(:script_path) { source_script_path }

    it_behaves_like "a fail-closed hook"

    context "when running git push" do
      let(:command) { "git push -u origin factory/123-fix" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running git push inside command substitution" do
      let(:command) { "x=$(git push)" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running git push inside backticks" do
      let(:command) { "x=`git push`" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running gh pr create" do
      let(:command) { "gh pr create --title 'Fix bug'" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running gh issue view" do
      let(:command) { "gh issue view 123" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when gh runs on a second line" do
      let(:command) { "echo ok\ngh pr create --fill" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when gh runs inside a command substitution" do
      let(:command) { "x=$(gh pr list)" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when gh runs inside backticks" do
      let(:command) { "x=`gh pr list`" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when gh runs inside a subshell" do
      let(:command) { "(gh pr list)" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when gh runs through env" do
      let(:command) { "env gh pr list" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when gh runs by absolute path" do
      let(:command) { "/usr/bin/gh pr list" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when git push has global flags before it" do
      let(:command) { "git -C . push origin HEAD" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when committing" do
      let(:command) { "git commit -m 'qa'" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when stashing changes" do
      let(:command) { "git stash" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when checking out files" do
      let(:command) { "git checkout ." }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when resetting the branch" do
      let(:command) { "git reset --hard HEAD~1" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when curling the production domain" do
      let(:command) { "curl -s https://askdoc.alenesteibar.com/up" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when curling the production domain in uppercase" do
      let(:command) { "curl -s https://ASKDOC.ALENESTEIBAR.COM/up" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when curling a fly.dev URL" do
      let(:command) { "curl -s https://askdoc-alen-esteibar.fly.dev/up" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    describe "Playwright browser_navigate" do
      let(:payload) { JSON.generate(tool_name: "mcp__playwright__browser_navigate", tool_input: { url: url }) }

      context "when navigating to the production domain" do
        let(:url) { "https://askdoc.alenesteibar.com/documents" }

        it "blocks the tool call" do
          expect(exit_code).to eq(blocked_exit_code)
        end
      end

      context "when navigating to a fly.dev URL" do
        let(:url) { "https://askdoc-alen-esteibar.fly.dev/login" }

        it "blocks the tool call" do
          expect(exit_code).to eq(blocked_exit_code)
        end
      end

      context "when navigating to localhost" do
        let(:url) { "http://localhost:3000/documents" }

        it "allows the tool call" do
          expect(exit_code).to eq(allowed_exit_code)
        end
      end
    end

    context "when curling localhost" do
      let(:command) { "curl -s http://localhost:3000/up" }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end

    context "when reading the branch diff" do
      let(:command) { "git diff main...HEAD" }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end

    context "when searching git history for a word like push" do
      let(:command) { "git log --grep push" }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end

    context "when running rm -rf" do
      let(:command) { "rm -rf tmp" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running rm -rf inside command substitution" do
      let(:command) { "x=$(rm -rf tmp)" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when removing a single file" do
      let(:command) { "rm tmp/file.txt" }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end

    context "when running rails runner in Docker" do
      let(:command) { "docker compose exec -T web bin/rails runner 'puts User.count'" }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end
  end

  describe ".claude/hooks/block-publish.sh" do
    let(:source_script_path) { File.expand_path("../../.claude/hooks/block-publish.sh", __dir__) }
    let(:script_path) { source_script_path }

    it_behaves_like "a fail-closed hook"

    context "when running git push" do
      let(:command) { "git push -u origin factory-test/211-fix" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running gh pr create" do
      let(:command) { "gh pr create --body-file .factory/runs/211-test/pr-body.md" }

      it "blocks the command" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running gh issue view" do
      let(:command) { "gh issue view 211 --json title,body" }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end

    it_behaves_like "a hook that only lists issue numbers"

    context "when running a harmless command" do
      let(:command) { "ls" }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end

    context "when recording the base commit of the run" do
      let(:command) { "mkdir -p .factory/runs/211-test && git rev-parse HEAD > .factory/runs/211-test/base-sha" }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end

    context "when diffing against the recorded base commit" do
      let(:command) { 'git diff "$(cat .factory/runs/211-test/base-sha)"...HEAD' }

      it "allows the command" do
        expect(exit_code).to eq(allowed_exit_code)
      end
    end
  end
end
