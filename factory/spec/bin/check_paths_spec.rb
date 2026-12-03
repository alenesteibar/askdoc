# frozen_string_literal: true

require_relative "../factory_helper"
require "fileutils"
require "open3"
require "tmpdir"

RSpec.describe "factory/bin/check-paths" do
  subject(:run) { Open3.capture3(script_path, *arguments, chdir: repo_dir) }

  let(:script_path) { File.expand_path("../../bin/check-paths", __dir__) }
  let(:repo_dir) { Dir.mktmpdir }
  let(:run_dir) { File.join(repo_dir, ".factory", "runs", "7") }
  let(:arguments) { [ run_dir ] }
  let(:changed_file) { "README.md" }
  let(:stdout) { run[0] }
  let(:stderr) { run[1] }
  let(:exit_code) { run[2].exitstatus }

  before do
    FileUtils.mkdir_p(run_dir)
    git("init")
    git("config", "user.email", "test@example.com")
    git("config", "user.name", "Test")
    commit_file("README.md", "hello\n")
    File.write(File.join(run_dir, "base-sha"), git("rev-parse", "HEAD").first)
    commit_file(changed_file, "changed\n")
  end

  after { FileUtils.rm_rf(repo_dir) }

  def git(*args)
    Open3.capture3("git", *args, chdir: repo_dir)
  end

  def commit_file(path, content)
    full_path = File.join(repo_dir, path)
    FileUtils.mkdir_p(File.dirname(full_path))
    File.write(full_path, content)
    git("add", path)
    git("commit", "-m", "change #{path}")
  end

  context "when no protected path is touched" do
    it "exits with 0 and prints nothing" do
      expect(exit_code).to eq(0)
      expect(stdout).to be_empty
    end
  end

  context "when a protected path is touched without --allow-protected" do
    let(:changed_file) { "Gemfile" }
    let(:expected_output) { "Gemfile\n" }

    it "exits with 2 and prints the matching path" do
      expect(exit_code).to eq(2)
      expect(stdout).to eq(expected_output)
    end
  end

  context "when a protected path is touched with --allow-protected" do
    let(:arguments) { [ run_dir, "--allow-protected" ] }
    let(:changed_file) { "Gemfile" }
    let(:expected_output) { "Gemfile\n" }

    it "exits with 1 and prints the matching path" do
      expect(exit_code).to eq(1)
      expect(stdout).to eq(expected_output)
    end
  end

  context "when a never_allowed path is touched with --allow-protected" do
    let(:arguments) { [ run_dir, "--allow-protected" ] }
    let(:changed_file) { ".claude/test.md" }
    let(:expected_output) { ".claude/test.md\n" }

    it "exits with 2 and prints the matching path" do
      expect(exit_code).to eq(2)
      expect(stdout).to eq(expected_output)
    end
  end

  context "when a never_allowed path has a non-ASCII name" do
    let(:changed_file) { ".claude/évil.md" }
    let(:expected_output) { ".claude/évil.md\n" }

    it "exits with 2 and prints the unquoted path" do
      expect(exit_code).to eq(2)
      expect(stdout.force_encoding(Encoding::UTF_8)).to eq(expected_output)
    end
  end

  context "when arguments are missing" do
    let(:arguments) { [] }
    let(:expected_usage) { "usage: factory/bin/check-paths" }

    it "exits with 2 and prints usage to stderr" do
      expect(exit_code).to eq(2)
      expect(stderr).to include(expected_usage)
    end
  end

  context "when base-sha is missing" do
    let(:expected_error) { "missing base-sha" }

    before { FileUtils.rm_f(File.join(run_dir, "base-sha")) }

    it "exits with 2" do
      expect(exit_code).to eq(2)
      expect(stderr).to include(expected_error)
    end
  end
end
