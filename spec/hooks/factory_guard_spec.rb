# frozen_string_literal: true

require "json"
require "open3"

RSpec.describe "Claude factory PreToolUse hooks" do
  subject(:exit_code) do
    _stdout, _stderr, status = Open3.capture3(script_path, stdin_data: payload)
    status.exitstatus
  end

  let(:allowed_exit_code) { 0 }
  let(:blocked_exit_code) { 2 }
  let(:payload) { JSON.generate(tool_input: { command: command }) }

  describe ".claude/hooks/factory-guard.sh" do
    let(:script_path) { File.expand_path("../../.claude/hooks/factory-guard.sh", __dir__) }

    context "when merging a PR" do
      let(:command) { "gh pr merge 123" }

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

    context "when pushing via HEAD:main refspec" do
      let(:command) { "git push origin HEAD:main" }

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

    context "when stdin is invalid JSON" do
      let(:payload) { "{not valid json" }

      it "fails closed" do
        expect(exit_code).to eq(blocked_exit_code)
      end
    end

    context "when running a harmless command" do
      let(:command) { "ls" }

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
  end

  describe ".claude/hooks/block-implementer-push-and-gh.sh" do
    let(:script_path) { File.expand_path("../../.claude/hooks/block-implementer-push-and-gh.sh", __dir__) }

    context "when running git push" do
      let(:command) { "git push -u origin factory/123-fix" }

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

    context "when stdin is invalid JSON" do
      let(:payload) { "{not valid json" }

      it "fails closed" do
        expect(exit_code).to eq(blocked_exit_code)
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
end
