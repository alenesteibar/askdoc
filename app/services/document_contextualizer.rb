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
    contexts = try_batch_twice(slice, note)
    embed_and_store(slice, contexts)
    contexts.reverse.find(&:present?) || note
  rescue ChunkContextGenerator::InvalidResponseError, JSON::ParserError
    # Both batch attempts returned the wrong number of notes — fall back to one chunk at a time.
    Rails.logger.info("[DocumentContextualizer] slice starting at chunk #{slice.first.id} fell back to single chunks")
    generate_single_chunks(slice, note)
  rescue RubyLLM::RateLimitError
    raise
  rescue StandardError => e
    Rails.logger.error("[DocumentContextualizer] slice starting at chunk #{slice.first.id} failed: #{e.message}")
    note
  end

  # Tries the batch generator call twice before re-raising parse errors.
  def try_batch_twice(slice, note)
    attempts = 0
    begin
      attempts += 1
      ChunkContextGenerator.new(summary, note, slice.map(&:content)).call
    rescue ChunkContextGenerator::InvalidResponseError, JSON::ParserError
      retry if attempts == 1
      raise
    end
  end

  def embed_and_store(slice, contexts)
    combined = slice.zip(contexts).map { |chunk, ctx| "#{ctx}\n\n#{chunk.content}" }
    vectors = RubyLLM.embed(combined).vectors
    slice.each_with_index { |chunk, i| chunk.update!(chunk_context: contexts[i], embedding: vectors[i]) }
  end

  # Processes each chunk individually, carrying the note forward; logs per-chunk failures.
  def generate_single_chunks(slice, note)
    slice.each do |chunk|
      contexts = ChunkContextGenerator.new(summary, note, [ chunk.content ]).call
      embed_and_store([ chunk ], contexts)
      note = contexts.first.presence || note
    rescue RubyLLM::RateLimitError
      raise
    rescue StandardError => e
      Rails.logger.error("[DocumentContextualizer] chunk #{chunk.id} failed: #{e.message}")
    end
    note
  end

  def summary
    return "" if @document.summary == DocumentSummarizer::SUMMARY_UNAVAILABLE

    @document.summary.to_s
  end
end
