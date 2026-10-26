# frozen_string_literal: true

class DocumentContextualizer
  BATCH_SIZE = 10

  def initialize(document)
    @document = document
  end

  def call
    chunks = @document.document_chunks.to_a
    note = nil

    chunks.each_slice(BATCH_SIZE) do |slice|
      note = process_slice(slice, note)
    end
  end

  private

  def process_slice(slice, note)
    # Skip fully-processed slices and carry the last context forward.
    return slice.last.chunk_context.presence || note if slice.all? { |c| c.chunk_context.present? }

    generate_slice(slice, note)
  end

  def generate_slice(slice, note)
    contexts = ChunkContextGenerator.new(summary, note, slice.map(&:content)).call

    combined = slice.zip(contexts).map { |chunk, ctx| "#{ctx}\n\n#{chunk.content}" }
    vectors  = RubyLLM.embed(combined).vectors

    slice.each_with_index do |chunk, i|
      chunk.update!(chunk_context: contexts[i], embedding: vectors[i])
    end

    contexts.reverse.find(&:present?) || note
  rescue RubyLLM::RateLimitError
    raise
  rescue StandardError => e
    Rails.logger.error("[DocumentContextualizer] slice starting at chunk #{slice.first.id} failed: #{e.message}")
    note
  end

  def summary
    return "" if @document.summary == DocumentSummarizer::SUMMARY_UNAVAILABLE

    @document.summary.to_s
  end
end
