# frozen_string_literal: true

require "open3"
require "yaml"

module Factory
  # Checks whether files changed since base-sha touch protected or never-allowed paths.
  class ProtectedPathsChecker
    DEFAULT_CONFIG_PATH = File.expand_path("../../config.yml", __dir__)
    BASE_SHA_FILE = "base-sha"
    CONFIG_KEYS = %w[protected_paths never_allowed].freeze
    EXIT_CODES = { ok: 0, allowed: 1, blocked: 2 }.freeze
    GIT_DIFF_ARGS = %w[diff --name-only --no-renames -z].freeze
    PATH_SEPARATOR = "\0"

    Result = Data.define(:status, :matched_paths, :errors) do
      def exit_code = EXIT_CODES.fetch(status)
    end

    def initialize(run_dir, allow_protected: false, config_path: DEFAULT_CONFIG_PATH, root: Dir.pwd, diff_output: nil)
      @run_dir = run_dir
      @allow_protected = allow_protected
      @config_path = config_path
      @root = root
      @diff_output = diff_output
    end

    def check
      config = load_config
      return blocked_result(config[:error]) if config[:error]

      diff = fetch_diff
      return blocked_result(diff[:error]) if diff[:error]

      evaluate(extract_paths(diff[:output]), config)
    end

    private

    def load_config
      return { error: "missing config: #{@config_path}" } unless File.file?(@config_path)

      data = YAML.safe_load_file(@config_path)
      return { error: "invalid config: expected a YAML mapping" } unless data.is_a?(Hash)

      validate_config_keys(data)
    rescue Psych::SyntaxError, SystemCallError => e
      { error: "invalid config: #{e.message}" }
    end

    def validate_config_keys(data)
      CONFIG_KEYS.each do |key|
        list = data[key]
        valid = list.is_a?(Array) && list.all? { |item| item.is_a?(String) && !item.strip.empty? }
        return { error: "invalid config: #{key} must be a list of patterns" } unless valid
      end
      return { error: "invalid config: protected_paths must not be empty" } if data["protected_paths"].empty?

      { protected_paths: data["protected_paths"], never_allowed: data["never_allowed"] }
    end

    def fetch_diff
      return { output: @diff_output } unless @diff_output.nil?

      sha_path = File.join(@run_dir, BASE_SHA_FILE)
      return { error: "missing #{BASE_SHA_FILE} in #{@run_dir}" } unless File.file?(sha_path)

      base_sha = File.read(sha_path).strip
      return { error: "empty #{BASE_SHA_FILE} in #{@run_dir}" } if base_sha.empty?

      stdout, stderr, status = Open3.capture3("git", *GIT_DIFF_ARGS, "#{base_sha}...HEAD", chdir: @root)
      return { output: stdout } if status.success?

      { error: "git diff failed: #{stderr.strip}" }
    end

    # -z output is NUL-separated and never quoted, so non-ASCII paths match patterns as-is.
    def extract_paths(diff_output)
      diff_output.split(PATH_SEPARATOR).reject(&:empty?).uniq
    end

    def evaluate(paths, config)
      never_matched = matching_paths(paths, config[:never_allowed])
      protected_matched = matching_paths(paths, config[:protected_paths])
      matched = (never_matched + protected_matched).uniq.sort

      status = decide_status(never_matched, protected_matched)
      Result.new(status: status, matched_paths: matched, errors: [])
    end

    def matching_paths(paths, patterns)
      paths.select do |path|
        patterns.any? { |pattern| File.fnmatch(pattern, path, File::FNM_DOTMATCH) }
      end
    end

    def decide_status(never_matched, protected_matched)
      return :blocked if never_matched.any?
      return @allow_protected ? :allowed : :blocked if protected_matched.any?

      :ok
    end

    def blocked_result(error)
      Result.new(status: :blocked, matched_paths: [], errors: [ error ])
    end
  end
end
