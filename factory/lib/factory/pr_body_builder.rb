# frozen_string_literal: true

require "json"
require "open3"
require "pathname"

module Factory
  # Assembles 07-pr/pr-body.md from 07-pr/output.md and the step folders of a run.
  class PrBodyBuilder
    DEFAULT_BASE = "main"
    PR_DIR = "07-pr"
    PR_WRITER_FILE = File.join(PR_DIR, "output.md")
    PR_BODY_FILE = File.join(PR_DIR, "pr-body.md")
    PROTECTED_PATHS_FILE = File.join(PR_DIR, "protected-paths.txt")
    PLAN_DIR_GLOB = "01-planner-*"
    PLAN_FILE = "output.md"
    PLAN_REVIEW_DIR_GLOB = "02-plan-review-*"
    REVIEW_DIR_GLOB = "05-review-*"
    QA_DIR_GLOB = "06-qa-*"
    DECISION_FILE = "output.json"
    SCREENSHOTS_DIR = "screenshots"
    PLAYWRIGHT_DIR = "playwright"
    JSON_FENCE_OPENING = "```json\n"
    HEADING_PATTERN = /\A##\s+(.+?)\s*\z/
    FENCE_PATTERN = /\A```/
    ROUND_NUMBER_PATTERN = /-(\d+)\z/
    # Run folders are named after the issue: .factory/runs/210 or .factory/runs/210-test.
    ISSUE_NUMBER_PATTERN = /\A(\d+)(-test)?\z/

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

    NO_ISSUES = "No issues."
    PLAN_REVIEW_LABEL = "Plan review"
    CODE_REVIEW_LABEL = "Code review"

    Result = Data.define(:body, :errors) do
      def valid? = errors.empty?
    end

    # root is the repo root; screenshot paths are listed relative to it.
    def initialize(run_dir, base: DEFAULT_BASE, diff_stat: nil, root: Dir.pwd)
      @run_dir = run_dir
      @base = base
      @diff_stat = diff_stat
      @root = Pathname(root).expand_path
      @errors = []
    end

    def build
      require_run_files
      validate_sections(pr_writer_text) if @errors.empty?
      return Result.new(body: nil, errors: @errors) if @errors.any?

      sections = assemble_sections
      @errors.empty? ? Result.new(body: "#{sections.join("\n\n")}\n", errors: []) : Result.new(body: nil, errors: @errors)
    end

    private

    # Every file the body needs must exist before anything is assembled.
    def require_run_files
      require_issue_number
      require_file(PR_WRITER_FILE)
      require_step_file(PLAN_DIR_GLOB, PLAN_FILE)
      require_step_file(PLAN_REVIEW_DIR_GLOB, DECISION_FILE)
      require_step_file(REVIEW_DIR_GLOB, DECISION_FILE)
      require_qa_decision
    end

    def require_issue_number
      return if issue_number

      add_error("run folder name must be the issue number: #{@run_dir}")
    end

    def issue_number
      File.basename(@run_dir)[ISSUE_NUMBER_PATTERN, 1]
    end

    def require_file(relative_path)
      return if File.file?(run_path(relative_path))

      add_error("missing #{relative_path} in #{@run_dir}")
    end

    def require_step_file(dir_glob, filename)
      dir = latest_step_dir(dir_glob)
      return add_error("missing #{dir_glob.delete_suffix('*')}<n>/#{filename} in #{@run_dir}") unless dir

      require_file(File.join(File.basename(dir), filename))
    end

    # QA is optional (mode none), but a QA folder without its decision is an error.
    def require_qa_decision
      dir = latest_step_dir(QA_DIR_GLOB)
      require_file(File.join(File.basename(dir), DECISION_FILE)) if dir
    end

    def pr_writer_text
      @pr_writer_text ||= Factory.dedent(File.read(run_path(PR_WRITER_FILE))).strip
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

    def assemble_sections
      [
        protected_paths_warning,
        pr_writer_text,
        plan_section,
        reviews_section,
        qa_section,
        files_changed_section,
        closing_line
      ].compact
    end

    # GitHub links the PR to the issue and closes it on merge.
    def closing_line
      "Closes ##{issue_number}"
    end

    def protected_paths_warning
      path = run_path(PROTECTED_PATHS_FILE)
      return unless File.file?(path)

      files = File.read(path).lines.map(&:strip).reject(&:empty?)
      return if files.empty?

      bullets = files.map { |file| "- `#{file}`" }.join("\n")
      "> [!WARNING]\n> **Protected paths changed** (`factory:allow-protected`):\n#{bullets.gsub(/^/, '> ')}"
    end

    def plan_section
      content = strip_json_block(File.read(File.join(latest_step_dir(PLAN_DIR_GLOB), PLAN_FILE)))
      details_block("Plan", content)
    end

    def strip_json_block(text)
      dedented = Factory.dedent(text)
      start = dedented.rindex(JSON_FENCE_OPENING)
      (start ? dedented[0...start] : dedented).strip
    end

    # One labelled list per review, each from its final round.
    def reviews_section
      lists = [
        review_list(PLAN_REVIEW_LABEL, PLAN_REVIEW_DIR_GLOB),
        review_list(CODE_REVIEW_LABEL, REVIEW_DIR_GLOB)
      ]
      details_block("Reviews", lists.join("\n\n"))
    end

    def review_list(label, dir_glob)
      bullets = read_review_bullets(latest_decision_path(dir_glob))
      content = bullets.empty? ? NO_ISSUES : bullets.join("\n")
      "**#{label}**\n#{content}"
    end

    def read_review_bullets(path)
      issues = read_json_output(path).fetch("issues", [])
      issues.map { |issue| "- #{issue['severity']} | #{issue['location']} - #{issue['problem']}" }
    end

    def qa_section
      dir = latest_step_dir(QA_DIR_GLOB)
      return unless dir

      checks = read_json_output(File.join(dir, DECISION_FILE)).fetch("checks", [])
      parts = [ checks.map { |check| format_qa_check(check) }.join("\n") ]
      screenshots = screenshot_paths(dir)
      parts << format_screenshots(screenshots) if screenshots.any?
      parts << format_playwright_dir(dir) if playwright_output?(dir)
      details_block("Automated QA", parts.reject(&:empty?).join("\n\n"))
    end

    def format_qa_check(check)
      "- #{check['id']} | #{check['name']} | #{check['passed']} | #{check['expected']} | #{check['actual']}"
    end

    def screenshot_paths(qa_dir)
      Dir.glob(File.join(qa_dir, SCREENSHOTS_DIR, "*")).select { |path| File.file?(path) }.sort
    end

    def format_screenshots(paths)
      ([ "**Screenshots**" ] + paths.map { |path| "- #{relative_to_root(path)}" }).join("\n")
    end

    def playwright_output?(qa_dir)
      playwright_dir = File.join(qa_dir, PLAYWRIGHT_DIR)
      File.directory?(playwright_dir) && !Dir.empty?(playwright_dir)
    end

    def format_playwright_dir(qa_dir)
      "**Playwright output**\n- #{relative_to_root(File.join(qa_dir, PLAYWRIGHT_DIR))}/"
    end

    def relative_to_root(path)
      Pathname(path).expand_path.relative_path_from(@root).to_s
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

    # Step folders are numbered by round (05-review-1, 05-review-2, ...); the highest round wins.
    def latest_step_dir(dir_glob)
      Dir.glob(run_path(dir_glob)).select { |path| File.directory?(path) }.max_by { |path| round_number(path) }
    end

    def latest_decision_path(dir_glob)
      File.join(latest_step_dir(dir_glob), DECISION_FILE)
    end

    def round_number(path)
      File.basename(path)[ROUND_NUMBER_PATTERN, 1].to_i
    end

    def run_path(relative_path)
      File.join(@run_dir, relative_path)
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
