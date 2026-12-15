# frozen_string_literal: true

class DocumentContextualizer
  CONTEXT_SEPARATOR = "\n\n"
  WINDOW_SIZE = 15
  OVERLAP_CHUNKS = 2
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

    windows.each_with_index.flat_map do |window, index|
      contexts = contextualize_window(window, preceding_text(windows, index))
      next [] unless contexts

      window.zip(contexts) { |chunk, context| chunk.chunk_context = context }
      window
    end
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
