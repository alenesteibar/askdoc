# frozen_string_literal: true

require "yaml"
require "securerandom"

# Orchestrates a full eval run. Each repetition is a complete isolated cycle:
# create user → upload docs → wait → sanity check → ask questions → destroy user.
# Using a fresh user per repetition keeps every user well under DAILY_QUESTION_LIMIT.
class Runner
  MAX_QUESTIONS = 45          # hard guard: MAX_QUESTIONS < Message::DAILY_QUESTION_LIMIT
  INGESTION_INTERVAL = 5      # seconds between document status polls
  INGESTION_MAX_RETRIES = 60  # 5 minutes total
  ANSWER_INTERVAL = 3         # seconds between message status polls
  ANSWER_MAX_RETRIES = 20     # 60 seconds total
  CONTEXT_INTERVAL = 10       # seconds between chunk_context polls
  CONTEXT_MAX_RETRIES = 120   # 20 minutes total (one LLM call per chunk, sequential)
  PRODUCTION_GUARD_ERROR = "Refusing to run in production"
  ABORTED_ERROR = "Aborted"

  def initialize(questions:, document_dir:, reps:, base_url:, skip_confirm:)
    @questions = questions
    @document_dir = Pathname.new(document_dir)
    @reps = reps
    @base_url = base_url
    @skip_confirm = skip_confirm
    @grader = Grader.new
    @ingestion_poller = Poller.new(interval: INGESTION_INTERVAL, max_retries: INGESTION_MAX_RETRIES)
    @answer_poller = Poller.new(interval: ANSWER_INTERVAL, max_retries: ANSWER_MAX_RETRIES)
  end

  def run
    raise PRODUCTION_GUARD_ERROR if Rails.env.production?
    raise "Too many questions: #{@questions.size} (max #{MAX_QUESTIONS})" if @questions.size > MAX_QUESTIONS

    print_preamble
    confirm_unless_skipped

    results = init_results
    @reps.times { |i| run_repetition(i + 1, results) }
    results
  end

  def self.eval_label
    ENV.fetch("EVAL_LABEL") do
      branch = `git rev-parse --abbrev-ref HEAD 2>/dev/null`.strip
      sha    = `git rev-parse --short HEAD 2>/dev/null`.strip
      "#{branch}/#{sha}"
    end
  end

  def self.current_settings
    {
      chunk_size:  chunk_size_value,
      chunk_limit: ChunkRetriever::CHUNK_LIMIT,
      repetitions: nil  # filled in by the rake task
    }
  end

  def self.chunk_size_value
    if TextChunker.const_defined?(:SIZE)
      TextChunker::SIZE
    elsif TextChunker.const_defined?(:MAX_CHUNK_SIZE)
      TextChunker::MAX_CHUNK_SIZE
    end
  end

  private

  def run_repetition(rep_num, results)
    puts "\nRepetition #{rep_num}/#{@reps}..."
    email    = "eval-#{SecureRandom.hex(4)}@test.invalid"
    password = SecureRandom.hex(16)
    user     = User.create!(name: "Eval Harness", email: email, password: password)

    begin
      api = ApiClient.new(@base_url)
      api.authenticate(email, password)

      doc_map = upload_documents(api)
      ingestion_times = wait_for_ingestion(api, doc_map)
      check_embeddings(user)
      context_timing = wait_for_contexts(user, doc_map, ingestion_times)
      chunk_stats = collect_chunk_stats(user)

      @questions.each_with_index do |q, idx|
        run_entry = ask_question(api, user, q, rep_num, chunk_stats, context_timing)
        results[idx][:runs] << run_entry
        puts "  [#{idx + 1}/#{@questions.size}] #{q["id"]}: #{run_entry[:grade].upcase}"
      end
    ensure
      user.destroy!
    end
  end

  def upload_documents(api)
    unique_files = @questions.map { |q| q["document"] }.uniq
    unique_files.each_with_object({}) do |filename, map|
      path = @document_dir.join(filename)
      raise "Document not found: #{path}" unless path.exist?
      doc = api.upload_document(title: filename, file_path: path.to_s)
      map[filename] = doc["id"]
    end
  end

  def wait_for_ingestion(api, doc_map)
    times = {}
    doc_map.each do |filename, id|
      @ingestion_poller.poll(description: "ingestion of #{filename}") do
        doc = api.get_document(id)
        case doc["status"]
        when "processed"
          times[filename] = Time.current
          true
        when "failed" then raise "Document '#{filename}' failed: #{doc["failure_reason"]}"
        end
      end
    end
    times
  end

  # Waits for GenerateChunkContextsJob to populate chunk_context on every chunk.
  # Returns a hash of { filename => seconds_elapsed } when complete, or nil if the
  # chunk_context column or the job class does not exist on this branch.
  def wait_for_contexts(user, doc_map, ingestion_times)
    return nil unless DocumentChunk.column_names.include?("chunk_context")
    # GenerateChunkContextsJob only exists on branches with contextual retrieval;
    # skip waiting when the job file is absent so the harness works on any branch.
    return nil unless Rails.root.join("app/jobs/generate_chunk_contexts_job.rb").exist?

    remaining = doc_map.dup
    timing = {}

    CONTEXT_MAX_RETRIES.times do
      done = remaining.select { |_fn, doc_id| chunks_missing_context(user, doc_id).zero? }
      done.each_key do |filename|
        timing[filename] = (Time.current - ingestion_times[filename]).round(1)
        remaining.delete(filename)
      end
      return timing if remaining.empty?
      sleep CONTEXT_INTERVAL
    end

    total_missing = remaining.sum { |_fn, doc_id| chunks_missing_context(user, doc_id) }
    raise "Timed out waiting for chunk contexts: #{total_missing} chunk(s) across " \
          "#{remaining.size} document(s) still have no context " \
          "(#{CONTEXT_MAX_RETRIES * CONTEXT_INTERVAL}s)"
  end

  def chunks_missing_context(user, doc_id)
    DocumentChunk.joins(:document)
                 .where(documents: { user: user }, document_id: doc_id)
                 .where("chunk_context IS NULL OR chunk_context = ''")
                 .count
  end

  # The worker process sets status="processed" after embeddings are written, but we
  # verify explicitly because CHUNK_SIZE env may differ between rake and worker processes.
  def check_embeddings(user)
    missing = DocumentChunk.joins(:document)
                            .where(documents: { user: user })
                            .where(embedding: nil)
                            .count
    return if missing.zero?
    raise "#{missing} chunk(s) have null embeddings — ChunkDocumentJob may not have finished fully"
  end

  # Records what the worker actually produced; may differ from the rake process's
  # CHUNK_SIZE env if the worker was started with different environment variables.
  def collect_chunk_stats(user)
    lengths = DocumentChunk.joins(:document)
                            .where(documents: { user: user })
                            .pluck(Arel.sql("length(content)"))
                            .sort
    return {} if lengths.empty?
    {
      count: lengths.size,
      min_length: lengths.first,
      median_length: lengths[lengths.size / 2],
      max_length: lengths.last
    }
  end

  def ask_question(api, user, question, rep_num, chunk_stats, context_timing = nil)
    conv = api.create_conversation
    api.send_message(conversation_id: conv["id"], content: question["question"])

    message = @answer_poller.poll(description: "answer for #{question["id"]}") do
      messages = api.get_messages(conv["id"])
      last = messages.last
      next if last.nil?
      case last["status"]
      when "complete" then last
      when "failed"   then raise "Answer failed for #{question["id"]}: #{last["failure_reason"]}"
      end
    end

    answer    = message["content"]
    citations = message["citations"] || []
    forbidden = question["forbidden"] || []
    grade     = @grader.grade(answer, expected: question["expected"], forbidden: forbidden)
    recall, chunk_ids = @grader.recall_at_k(user, question["question"], expected: question["expected"])

    {
      run: rep_num,
      answer: answer,
      citations: citations,
      retrieved_chunk_ids: chunk_ids,
      recall_at_k: recall,
      grade: grade,
      chunk_stats: chunk_stats,
      context_wait_seconds: context_timing&.fetch(question["document"], nil)
    }
  end

  def init_results
    @questions.map do |q|
      {
        id: q["id"],
        document: q["document"],
        question: q["question"],
        expected: q["expected"],
        forbidden: q["forbidden"] || [],
        runs: []
      }
    end
  end

  def print_preamble
    unique_docs    = @questions.map { |q| q["document"] }.uniq
    answering_calls = @questions.size * @reps
    ingestion_calls = unique_docs.size * @reps * 2  # summarize + chunk jobs per doc per rep
    chunk_size_desc = chunk_size_description

    puts "=" * 60
    puts "AskDoc RAG Evaluation Harness"
    puts "=" * 60
    puts "Label:        #{self.class.eval_label}"
    puts "CHUNK_SIZE:   #{chunk_size_desc}"
    puts "CHUNK_LIMIT:  #{ChunkRetriever::CHUNK_LIMIT}"
    puts "Questions:    #{@questions.size}  |  Reps: #{@reps}  |  Documents: #{unique_docs.size}"
    puts "LLM calls:    ~#{answering_calls} answering + ~#{ingestion_calls} ingestion"
    puts
  end

  def chunk_size_description
    if TextChunker.const_defined?(:SIZE)
      env_val = ENV["CHUNK_SIZE"]
      note = env_val ? ", ENV CHUNK_SIZE=#{env_val}" : ""
      "#{TextChunker::SIZE} (TextChunker::SIZE#{note})"
    elsif TextChunker.const_defined?(:MAX_CHUNK_SIZE)
      "#{TextChunker::MAX_CHUNK_SIZE} (TextChunker::MAX_CHUNK_SIZE)"
    else
      "unknown"
    end
  end

  def confirm_unless_skipped
    return if @skip_confirm
    print "Continue? [y/N] "
    $stdout.flush
    raise ABORTED_ERROR unless $stdin.gets&.strip&.downcase == "y"
  end
end
