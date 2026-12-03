# frozen_string_literal: true

require_relative "../factory_helper"
require "fileutils"
require "open3"
require "tmpdir"

RSpec.describe Factory::ProtectedPathsChecker do
  subject(:result) do
    described_class.new(
      run_dir,
      allow_protected: allow_protected,
      config_path: config_path,
      root: root,
      diff_output: diff_output
    ).check
  end

  let(:root) { Dir.mktmpdir }
  let(:run_dir) { File.join(root, ".factory", "runs", "7") }
  let(:config_path) { File.expand_path("../../config.yml", __dir__) }
  let(:allow_protected) { false }
  let(:diff_output) { "app/models/user.rb\0" }

  before { FileUtils.mkdir_p(run_dir) }

  after { FileUtils.rm_rf(root) }

  describe "#check" do
    context "when no protected path is touched" do
      it "returns status ok and exit code 0" do
        expect(result).to have_attributes(status: :ok, exit_code: 0, matched_paths: [], errors: [])
      end
    end

    context "when a protected path is touched without --allow-protected" do
      let(:diff_output) { "Gemfile\0app/models/user.rb\0" }

      it "returns status blocked and exit code 2" do
        expect(result).to have_attributes(status: :blocked, exit_code: 2, matched_paths: [ "Gemfile" ], errors: [])
      end
    end

    context "when a protected path is touched with --allow-protected" do
      let(:diff_output) { "Gemfile\0config/credentials/production.key\0config/master.key\0.env.local\0" }
      let(:allow_protected) { true }
      let(:expected_paths) { [ ".env.local", "Gemfile", "config/credentials/production.key", "config/master.key" ] }

      it "returns status allowed and exit code 1" do
        expect(result).to have_attributes(status: :allowed, exit_code: 1, matched_paths: expected_paths, errors: [])
      end
    end

    context "when a never_allowed path is touched with --allow-protected" do
      let(:diff_output) { ".claude/skills/factory-run/SKILL.md\0Gemfile\0" }
      let(:allow_protected) { true }
      let(:expected_paths) { [ ".claude/skills/factory-run/SKILL.md", "Gemfile" ] }

      it "returns status blocked and exit code 2" do
        expect(result).to have_attributes(status: :blocked, exit_code: 2, matched_paths: expected_paths, errors: [])
      end
    end

    context "when a file is moved from a protected path to an unprotected path" do
      let(:diff_output) { nil }
      let(:allow_protected) { false }

      before do
        Open3.capture3("git", "init", chdir: root)
        Open3.capture3("git", "config", "user.email", "test@example.com", chdir: root)
        Open3.capture3("git", "config", "user.name", "Test", chdir: root)
        FileUtils.mkdir_p(File.join(root, "bin"))
        File.write(File.join(root, "bin/ci"), "#!/bin/sh\n")
        Open3.capture3("git", "add", "bin/ci", chdir: root)
        Open3.capture3("git", "commit", "-m", "base", chdir: root)
        base_sha, = Open3.capture3("git", "rev-parse", "HEAD", chdir: root)
        File.write(File.join(run_dir, "base-sha"), base_sha)

        FileUtils.mkdir_p(File.join(root, "app"))
        Open3.capture3("git", "mv", "bin/ci", "app/ci_copy", chdir: root)
        Open3.capture3("git", "commit", "-m", "move", chdir: root)
      end

      it "checks the old path and returns exit code 2" do
        expect(result).to have_attributes(status: :blocked, exit_code: 2, matched_paths: [ "bin/ci" ])
      end

      context "when --allow-protected is enabled" do
        let(:allow_protected) { true }

        it "allows the move and returns exit code 1" do
          expect(result).to have_attributes(status: :allowed, exit_code: 1, matched_paths: [ "bin/ci" ])
        end
      end
    end

    context "when the config file is missing" do
      let(:config_path) { File.join(root, "missing.yml") }
      let(:expected_error) { "missing config: #{config_path}" }

      it "fails closed with exit code 2" do
        expect(result).to have_attributes(status: :blocked, exit_code: 2, errors: [ expected_error ])
      end
    end

    context "when the config file is invalid YAML" do
      let(:config_path) { File.join(root, "invalid.yml") }

      before { File.write(config_path, "protected_paths: [\n") }

      it "fails closed with exit code 2" do
        expect(result.exit_code).to eq(2)
        expect(result.errors.first).to include("invalid config:")
      end
    end

    context "when the config file is missing required keys" do
      let(:config_path) { File.join(root, "incomplete.yml") }
      let(:expected_error) { "invalid config: never_allowed must be a list of patterns" }

      before { File.write(config_path, "protected_paths:\n  - Gemfile\n") }

      it "fails closed with exit code 2" do
        expect(result).to have_attributes(status: :blocked, exit_code: 2, errors: [ expected_error ])
      end
    end
  end
end
