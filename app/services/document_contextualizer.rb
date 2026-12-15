# frozen_string_literal: true

class DocumentContextualizer
  CONTEXT_SEPARATOR = "\n\n"
  WINDOW_SIZE = 15
  OVERLAP_CHUNKS = 2
  MAX_CONCURRENCY = 4
  MAX_ATTEMPTS = 2 # one retry
  WINDOW_FAILED_MESSAGE = "[DocumentContextualizer] window starting at chunk %s (%s chunks) did not return one context per chunk"

  def initialize(document)
    @document = document
  end

  def call
    contextualized = generate_contexts
    return if contextualized.empty?

    save_with_embeddings(contextualized, embed(contextualized))
  end

  private

  # Assigns contexts in memory only; nothing is saved until the batch embed succeeds.
  def generate_contexts
    windows = pending_chunks.each_slice(WINDOW_SIZE).to_a

    windows.zip(contextualize_windows(windows)).flat_map do |window, contexts|
      next [] unless contexts

      window.zip(contexts) { |chunk, context| chunk.chunk_context = context }
      window
    end
  end

  # Runs windows on a bounded pool; a rate limit cancels the windows still queued.
  def contextualize_windows(windows)
    pool = Concurrent::FixedThreadPool.new(MAX_CONCURRENCY)
    cancelled = Concurrent::AtomicBoolean.new(false)
    futures = windows.each_with_index.map do |window, index|
      run_on(pool) { contextualize_unless_cancelled(cancelled, window, preceding_text(windows, index)) }
    end
    wait_for_all(futures)
  ensure
    shut_down(pool)
  end

  # Wraps the work in the Rails executor so each thread checks out its own DB connection.
  def run_on(pool, &work)
    Concurrent::Promises.future_on(pool) { Rails.application.executor.wrap(&work) }
  end

  # Lets worker threads autoload constants while this thread blocks on their results.
  def wait_for_all(futures)
    ActiveSupport::Dependencies.interlock.permit_concurrent_loads { futures.map(&:value!) }
  end

  def shut_down(pool)
    pool.shutdown
    pool.wait_for_termination
  end

  def contextualize_unless_cancelled(cancelled, window, preceding_text)
    return if cancelled.true?

    contextualize_window(window, preceding_text)
  rescue RubyLLM::RateLimitError
    cancelled.make_true
    raise
  end

  def pending_chunks
    @document.document_chunks.order(:position).select { |chunk| chunk.chunk_context.blank? }
  end

  # Raw trailing chunks of the previous window, so windows do not depend on each other's output.
  def preceding_text(windows, index)
    return if index.zero?

    windows[index - 1].last(OVERLAP_CHUNKS).map(&:content).join(CONTEXT_SEPARATOR)
  end

  # Returns the window's contexts, or nil after MAX_ATTEMPTS failed attempts.
  def contextualize_window(window, preceding_text)
    MAX_ATTEMPTS.times do
      contexts = request_contexts(window, preceding_text)
      return contexts if contexts&.size == window.size

      Rails.logger.warn(format(WINDOW_FAILED_MESSAGE, window.first.id, window.size))
    end
    nil
  end

  def request_contexts(window, preceding_text)
    ChunkContextGenerator.new(summary, preceding_text, window.map(&:content)).call
  rescue RubyLLM::RateLimitError
    raise
  rescue StandardError => e
    Rails.logger.error("[DocumentContextualizer] window starting at chunk #{window.first.id} failed: #{e.message}")
    nil
  end

  def embed(chunks)
    RubyLLM.embed(chunks.map { |chunk| contextualized_text(chunk) }, model: LlmModels::EMBEDDING).vectors
  end

  def contextualized_text(chunk)
    "#{chunk.chunk_context}#{CONTEXT_SEPARATOR}#{chunk.content}"
  end

  def save_with_embeddings(chunks, vectors)
    DocumentChunk.transaction do
      chunks.each_with_index do |chunk, i|
        chunk.update!(embedding: vectors[i])
      end
    end
  end

  # Returns blank when the stored summary is only the fallback sentinel, not a real summary.
  def summary
    return "" if @document.summary == DocumentSummarizer::SUMMARY_UNAVAILABLE

    @document.summary.to_s
  end
end
