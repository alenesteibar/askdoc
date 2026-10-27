# frozen_string_literal: true

class DocumentContextualizer
  def initialize(document)
    @document = document
  end

  def call
    chunks = @document.document_chunks.order(:position).to_a
    note = nil # latest non-blank chunk_context seen in the sequence

    chunks.each_with_index do |chunk, i|
      previous = i.positive? ? chunks[i - 1] : nil
      following = chunks[i + 1]
      add_note(chunk, note, previous, following) if chunk.chunk_context.blank?
      note = chunk.chunk_context.presence || note
    end
  end

  private

  def add_note(chunk, note, previous, following)
    context = ChunkContextGenerator.new(
      summary,
      note,
      previous&.content,
      following&.content,
      chunk.content
    ).call
    chunk.update!(
      chunk_context: context,
      embedding: RubyLLM.embed("#{context}\n\n#{chunk.content}").vectors
    )
  rescue RubyLLM::RateLimitError
    raise
  rescue StandardError => e
    Rails.logger.error("[DocumentContextualizer] chunk #{chunk.id} failed: #{e.message}")
  end

  # Returns blank when the stored summary is only the fallback sentinel, not a real summary.
  def summary
    return "" if @document.summary == DocumentSummarizer::SUMMARY_UNAVAILABLE

    @document.summary.to_s
  end
end
