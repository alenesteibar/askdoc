# frozen_string_literal: true

class DocumentContextualizer
  CONTEXT_SEPARATOR = "\n\n"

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
    chunks = @document.document_chunks.order(:position).to_a
    note = nil # latest non-blank chunk_context seen in the sequence

    chunks.each_with_index.filter_map do |chunk, i|
      generated = chunk.chunk_context.blank? && assign_context(chunk, note, i.positive? ? chunks[i - 1] : nil, chunks[i + 1])
      note = chunk.chunk_context.presence || note
      chunk if generated
    end
  end

  def assign_context(chunk, note, previous, following)
    chunk.chunk_context = ChunkContextGenerator.new(
      summary,
      note,
      previous&.content,
      following&.content,
      chunk.content
    ).call
    true
  rescue RubyLLM::RateLimitError
    raise
  rescue StandardError => e
    Rails.logger.error("[DocumentContextualizer] chunk #{chunk.id} failed: #{e.message}")
    false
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
