# frozen_string_literal: true

require "json"
require "open3"

module Factory
  # Assembles <run folder>/pr-body.md from pr-writer.md and the run's artefacts.
  class PrBodyBuilder
    DEFAULT_BASE = "main"
    PR_WRITER_FILE = "pr-writer.md"
    PLAN_FILE = "plan.md"
    PLAN_REVIEW_GLOB = "plan-review-*.json"
    REVIEW_GLOB = "review-*.json"
    QA_GLOB = "qa-*.json"
    SCREENSHOTS_DIR = "screenshots"
    JSON_FENCE_OPENING = "```json\n"
    HEADING_PATTERN = /\A##\s+(.+?)\s*\z/
    FENCE_PATTERN = /\A```/
    ROUND_NUMBER_PATTERN = /(\d+)\.json\z/

    REQUIRED_SECTIONS = [
      "What was wrong",
      "What changes",
      "Why this way",
      "QA"
    ].freeze

    OPTIONAL_SECTIONS = [
      "Technical notes",
      "Worth improving later"
    ].freeze

    ALLOWED_SECTIONS = (REQUIRED_SECTIONS + OPTIONAL_SECTIONS).freeze

    MISSING_PR_WRITER = "missing #{PR_WRITER_FILE}"
    NO_ISSUES = "No issues."

    Result = Data.define(:body, :errors) do
      def valid? = errors.empty?
    end

    def initialize(run_dir, base: DEFAULT_BASE, diff_stat: nil)
      @run_dir = run_dir
      @base = base
      @diff_stat = diff_stat
      @errors = []
    end

    def build
      pr_writer_text = read_pr_writer
      validate_sections(pr_writer_text) if pr_writer_text
      sections = @errors.empty? ? assemble_sections(pr_writer_text) : []

      @errors.empty? ? Result.new(body: "#{sections.join("\n\n")}\n", errors: []) : Result.new(body: nil, errors: @errors)
    end

    private

    def read_pr_writer
      path = File.join(@run_dir, PR_WRITER_FILE)
      return File.read(path).strip if File.file?(path)

      add_error("#{MISSING_PR_WRITER} in #{@run_dir}")
    end

    def validate_sections(text)
      headings = extract_headings(text)
      missing = REQUIRED_SECTIONS - headings
      unknown = headings - ALLOWED_SECTIONS

      add_error("missing required sections: #{missing.join(', ')}") if missing.any?
      add_error("unknown sections: #{unknown.join(', ')}") if unknown.any?
    end

    def extract_headings(text)
      headings = []
      in_fence = false

      text.each_line do |line|
        if line.match?(FENCE_PATTERN)
          in_fence = !in_fence
          next
        end
        next if in_fence

        match = HEADING_PATTERN.match(line)
        headings << match[1] if match
      end

      headings
    end

    def assemble_sections(pr_writer_text)
      [
        pr_writer_text,
        plan_section,
        reviews_section,
        qa_section,
        files_changed_section
      ].compact
    end

    def plan_section
      path = File.join(@run_dir, PLAN_FILE)
      return unless File.file?(path)

      content = strip_json_block(File.read(path))
      details_block("Plan", content)
    end

    def strip_json_block(text)
      start = text.rindex(JSON_FENCE_OPENING)
      (start ? text[0...start] : text).strip
    end

    def reviews_section
      paths = [ latest_json_path(PLAN_REVIEW_GLOB), latest_json_path(REVIEW_GLOB) ].compact
      return if paths.empty?

      bullets = paths.flat_map { |path| read_review_bullets(path) }
      content = bullets.empty? ? NO_ISSUES : bullets.join("\n")
      details_block("Reviews", content)
    end

    def read_review_bullets(path)
      issues = read_json_output(path).fetch("issues", [])
      issues.map { |issue| "- #{issue['severity']} | #{issue['location']} - #{issue['problem']}" }
    end

    def qa_section
      path = latest_json_path(QA_GLOB)
      return unless path

      checks = read_json_output(path).fetch("checks", [])
      lines = checks.map { |check| format_qa_check(check) }
      screenshots = screenshot_paths

      parts = [ lines.join("\n") ]
      parts << format_screenshots(screenshots) if screenshots.any?
      details_block("Automated QA", parts.reject(&:empty?).join("\n\n"))
    end

    def format_qa_check(check)
      "- #{check['id']} | #{check['name']} | #{check['passed']} | #{check['expected']} | #{check['actual']}"
    end

    def screenshot_paths
      Dir.glob(File.join(@run_dir, SCREENSHOTS_DIR, "*")).select { |path| File.file?(path) }.sort
    end

    def format_screenshots(paths)
      ([ "**Screenshots**" ] + paths.map { |path| "- #{path}" }).join("\n")
    end

    def files_changed_section
      stat = fetch_diff_stat
      return unless stat

      details_block("Files changed", "```\n#{stat}\n```")
    end

    def fetch_diff_stat
      return @diff_stat.rstrip unless @diff_stat.nil?

      stdout, stderr, status = Open3.capture3("git", "diff", "--stat", "#{@base}...HEAD")
      return stdout.rstrip if status.success?

      add_error("git diff failed: #{stderr.strip}")
    end

    def latest_json_path(glob)
      Dir.glob(File.join(@run_dir, glob)).max_by { |path| File.basename(path)[ROUND_NUMBER_PATTERN, 1].to_i }
    end

    def read_json_output(path)
      JSON.parse(File.read(path)).fetch("output") || {}
    end

    def details_block(summary, content)
      "<details><summary>#{summary}</summary>\n\n#{content}\n\n</details>"
    end

    def add_error(message)
      @errors << message
      nil
    end
  end
end
