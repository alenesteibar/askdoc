# frozen_string_literal: true

require "json"
require "fileutils"

# Formats and persists eval results. Also compares two result files.
class Reporter
  OUTPUT_DIR = Rails.root.join("tmp/eval")
  GRADES     = %i[correct not_found wrong].freeze

  def initialize(results, label:, settings:)
    @results   = results
    @label     = label
    @settings  = settings
    @timestamp = Time.current.iso8601
  end

  def print_table
    puts
    puts "Results"
    puts "-" * 72
    puts format("%-20s %-14s %8s %9s %6s %8s", "Question", "Document", "Correct", "NotFound", "Wrong", "Recall")
    puts "-" * 72

    @results.each do |r|
      counts     = grade_counts(r[:runs])
      total      = r[:runs].size
      recall_str = recall_fraction(r[:runs])
      puts format("%-20s %-14s %8s %9s %6s %8s",
        clip(r[:id].to_s, 20),
        clip(r[:document].to_s, 14),
        "#{counts[:correct]}/#{total}",
        "#{counts[:not_found]}/#{total}",
        "#{counts[:wrong]}/#{total}",
        recall_str)
    end

    puts "-" * 72
    s = aggregate_summary
    puts format("%-20s %-14s %8s %9s %6s %8s",
      "TOTAL", "", s[:correct], s[:not_found], s[:wrong],
      format("%.0f%%", s[:recall_at_k] * 100))
    puts
  end

  def write_json
    FileUtils.mkdir_p(OUTPUT_DIR)
    safe_label = @label.gsub(%r{[^a-zA-Z0-9_\-]}, "_")
    safe_ts    = @timestamp.gsub(":", "-")
    path       = OUTPUT_DIR.join("#{safe_label}_#{safe_ts}.json")

    data = {
      label: @label,
      timestamp: @timestamp,
      settings: @settings,
      summary: aggregate_summary,
      results: @results.map { |r| serialize_result(r) }
    }
    File.write(path, JSON.pretty_generate(data))
    puts "Results written to #{path}"
    path
  end

  def self.compare(file1, file2)
    run1 = JSON.parse(File.read(file1))
    run2 = JSON.parse(File.read(file2))

    puts "Comparing:"
    puts "  A: #{run1["label"]}  (#{file1})"
    puts "  B: #{run2["label"]}  (#{file2})"
    puts

    by_id1 = run1["results"].to_h { |r| [ r["id"], r ] }
    by_id2 = run2["results"].to_h { |r| [ r["id"], r ] }
    ids    = (by_id1.keys + by_id2.keys).uniq.sort

    changed   = []
    unchanged = []

    ids.each do |id|
      r1       = by_id1[id]
      r2       = by_id2[id]
      grade1   = r1&.fetch("grade", nil) || "(missing)"
      grade2   = r2&.fetch("grade", nil) || "(missing)"
      recall1  = r1&.fetch("recall_at_k", "?")
      recall2  = r2&.fetch("recall_at_k", "?")
      line     = format("  %-20s  %-10s → %-10s  recall: %s → %s", id, grade1, grade2, recall1, recall2)
      (grade1 == grade2 ? unchanged : changed) << line
    end

    if changed.any?
      puts "Changed grades (#{changed.size}):"
      changed.each { |l| puts l }
    else
      puts "No grade changes."
    end

    puts "\nUnchanged grades (#{unchanged.size}):"
    unchanged.each { |l| puts l }

    s1 = run1["summary"]
    s2 = run2["summary"]
    puts "\nSummary delta:"
    %w[correct not_found wrong].each do |g|
      delta = s2[g].to_i - s1[g].to_i
      puts format("  %-12s %3d → %3d  (%+d)", g, s1[g], s2[g], delta)
    end
    r_delta = s2["recall_at_k"].to_f - s1["recall_at_k"].to_f
    puts format("  %-12s %.3f → %.3f  (%+.3f)", "recall@k", s1["recall_at_k"].to_f, s2["recall_at_k"].to_f, r_delta)

    ctx1 = context_times_by_doc(run1["results"])
    ctx2 = context_times_by_doc(run2["results"])
    if ctx1.any? || ctx2.any?
      puts "\nContext wait time (seconds, mean per document):"
      (ctx1.keys | ctx2.keys).sort.each do |doc|
        t1 = ctx1[doc] ? format("%.1fs", ctx1[doc]) : "(none)"
        t2 = ctx2[doc] ? format("%.1fs", ctx2[doc]) : "(none)"
        label = doc.length > 42 ? "#{doc[0, 41]}…" : doc
        puts format("  %-43s  %s → %s", label, t1, t2)
      end
    end
  end

  def self.context_times_by_doc(results)
    by_doc = Hash.new { |h, k| h[k] = [] }
    results.each do |r|
      times = r["runs"].filter_map { |run| run["context_wait_seconds"] }
      by_doc[r["document"]].concat(times) if times.any?
    end
    by_doc.transform_values { |times| times.sum.to_f / times.size }
  end

  private

  def grade_counts(runs)
    GRADES.each_with_object({}) { |g, h| h[g] = runs.count { |r| r[:grade] == g } }
  end

  def recall_fraction(runs)
    hits = runs.count { |r| r[:recall_at_k] }
    "#{hits}/#{runs.size}"
  end

  # Majority grade; ties resolved by GRADES order (correct beats not_found beats wrong).
  def aggregate_grade(counts)
    max_count = GRADES.map { |g| counts[g] }.max
    GRADES.find { |g| counts[g] == max_count }
  end

  def aggregate_summary
    total_runs  = @results.sum { |r| r[:runs].size }
    recall_hits = @results.sum { |r| r[:runs].count { |run| run[:recall_at_k] } }
    counts = GRADES.each_with_object({}) do |g, h|
      h[g] = @results.sum { |r| r[:runs].count { |run| run[:grade] == g } }
    end
    counts.merge(recall_at_k: total_runs > 0 ? (recall_hits.to_f / total_runs).round(3) : 0.0)
  end

  def serialize_result(r)
    counts = grade_counts(r[:runs])
    {
      id: r[:id],
      document: r[:document],
      question: r[:question],
      expected: r[:expected],
      forbidden: r[:forbidden],
      grade: aggregate_grade(counts),
      correct: counts[:correct],
      not_found: counts[:not_found],
      wrong: counts[:wrong],
      recall_at_k: recall_fraction(r[:runs]),
      runs: r[:runs].map { |run| serialize_run(run) }
    }
  end

  def serialize_run(run)
    {
      run: run[:run],
      answer: run[:answer],
      citations: run[:citations],
      retrieved_chunk_ids: run[:retrieved_chunk_ids],
      recall_at_k: run[:recall_at_k],
      grade: run[:grade],
      chunk_stats: run[:chunk_stats],
      context_wait_seconds: run[:context_wait_seconds]
    }
  end

  def clip(str, len)
    str.length > len ? "#{str[0, len - 1]}…" : str
  end
end
