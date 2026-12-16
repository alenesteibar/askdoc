# frozen_string_literal: true

def load_eval_harness
  dir = Rails.root.join("eval/harness")
  %w[api_client poller grader history_seeder runner reporter].each do |f|
    require dir.join(f).to_s
  end
end

namespace :eval do
  desc "Run the RAG evaluation harness. Options: REPS=3 YES=1 BASE_URL=http://localhost:3000"
  task run: :environment do
    load_eval_harness

    reps         = (ENV["REPS"] || "3").to_i
    skip_confirm = ENV["YES"] == "1"
    base_url     = ENV.fetch("BASE_URL", "http://localhost:3000")

    questions_path = Rails.root.join("eval/questions.yml")
    raise "eval/questions.yml not found — see eval/README.md" unless questions_path.exist?

    questions = YAML.safe_load_file(questions_path)
    raise "eval/questions.yml is empty" if questions.blank?

    runner = Runner.new(
      questions:    questions,
      document_dir: Rails.root.join("eval/documents"),
      reps:         reps,
      base_url:     base_url,
      skip_confirm: skip_confirm
    )
    results = runner.run

    settings = Runner.current_settings.merge(repetitions: reps)
    reporter = Reporter.new(results, label: Runner.eval_label, settings: settings)
    reporter.print_table
    reporter.write_json
  end

  desc "Compare two eval result files. Usage: rake 'eval:compare[file1.json,file2.json]'"
  task :compare, [ :file1, :file2 ] => :environment do |_t, args|
    load_eval_harness
    raise "Usage: rake 'eval:compare[file1.json,file2.json]'" if args[:file1].blank? || args[:file2].blank?
    Reporter.compare(args[:file1], args[:file2])
  end
end
