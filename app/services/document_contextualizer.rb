# frozen_string_literal: true

class DocumentContextualizer
  CONTEXT_SEPARATOR = "\n\n"
  WINDOW_SIZE = 8
  OVERLAP_CHUNKS = 2
  MAX_CONCURRENCY = 4
  MAX_ATTEMPTS = 2 # one retry
  TYPE_LABEL = "Document type:"
  ENTITIES_LABEL = "Key entities:"
  SUMMARY_LABEL = "Summary:"
  KEY_POINTS_LABEL = "Key points:"
  WINDOW_FAILED_MESSAGE = "[DocumentContextualizer] window starting at chunk %s (%s chunks) did not return one context per chunk"

  def initialize(document)
    @document = document
  end

  def call
    chunks = ordered_chunks
    windows = pending_windows(chunks)
    return if windows.empty?

    contextualize_windows(windows, chunks)
  end

  private

  # Runs windows on a bounded pool; a rate limit cancels the windows still queued.
  def contextualize_windows(windows, all_chunks)
    pool = Concurrent::FixedThreadPool.new(MAX_CONCURRENCY)
    cancelled = Concurrent::AtomicBoolean.new(false)
    futures = windows.map do |window|
      run_on(pool) { contextualize_unless_cancelled(cancelled, window, preceding_text(all_chunks, window)) }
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

    contexts = contextualize_window(window, preceding_text)
    embed_and_save(window, contexts) if contexts
  rescue RubyLLM::RateLimitError
    cancelled.make_true
    raise
  end

  def ordered_chunks
    @document.document_chunks.order(:position).to_a
  end

  def pending_windows(chunks)
    chunks.select { |chunk| chunk.chunk_context.blank? }.each_slice(WINDOW_SIZE).to_a
  end

  # Raw chunks immediately before the window, so overlap survives partial retries and gaps.
  def preceding_text(all_chunks, window)
    start_index = all_chunks.index(window.first)
    return if start_index.nil? || start_index.zero?

    overlap_start = [ start_index - OVERLAP_CHUNKS, 0 ].max
    all_chunks[overlap_start...start_index].map(&:content).join(CONTEXT_SEPARATOR)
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
    ChunkContextGenerator.new(document_context, preceding_text, window.map(&:content)).call
  rescue RubyLLM::RateLimitError
    raise
  rescue StandardError => e
    Rails.logger.error("[DocumentContextualizer] window starting at chunk #{window.first.id} failed: #{e.message}")
    nil
  end

  def embed(chunks)
    RubyLLM.embed(
      chunks.map { |chunk| contextualized_text(chunk) },
      model: LlmModels::EMBEDDING,
      dimensions: LlmModels::EMBEDDING_DIMENSIONS
    ).vectors
  end

  def contextualized_text(chunk)
    "#{chunk.chunk_context}#{CONTEXT_SEPARATOR}#{chunk.content}"
  end

  # Embeds and saves one window, so finished windows survive a later failure.
  def embed_and_save(window, contexts)
    window.zip(contexts) { |chunk, context| chunk.chunk_context = context }
    save_window(window, embed(window))
  end

  # One transaction per window: chunk_context and embedding are saved together or not at all.
  def save_window(window, vectors)
    DocumentChunk.transaction do
      window.each_with_index { |chunk, i| chunk.update!(embedding: vectors[i]) }
    end
  end

  # Compact text built once per run from the document's type, entities, summary and key points.
  def document_context
    @document_context ||= context_sections.compact.join(CONTEXT_SEPARATOR)
  end

  def context_sections
    [
      labelled(TYPE_LABEL, @document.document_type),
      labelled(ENTITIES_LABEL, @document.entities.join(", ")),
      labelled(SUMMARY_LABEL, real_summary),
      key_points_section
    ]
  end

  def labelled(label, text)
    "#{label} #{text}" if text.present?
  end

  # Blank when the stored summary is only the fallback sentinel, not a real summary.
  def real_summary
    return if @document.summary == DocumentSummarizer::SUMMARY_UNAVAILABLE

    @document.summary
  end

  def key_points_section
    return if @document.key_points.empty?

    bullets = @document.key_points.map { |point| "- #{point}" }.join("\n")
    "#{KEY_POINTS_LABEL}\n#{bullets}"
  end
end
