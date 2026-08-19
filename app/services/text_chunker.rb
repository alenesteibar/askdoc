# frozen_string_literal: true

class TextChunker
  MAX_CHUNK_SIZE = 3000
  OVERLAP_SIZE = 300

  def initialize(text, max_chunk_size: MAX_CHUNK_SIZE, overlap_size: OVERLAP_SIZE)
    @text = text
    @max_chunk_size = max_chunk_size
    @overlap_size = overlap_size
  end

  def call
    return [] if @text.to_s.strip.empty?

    pieces = extract_paragraphs.flat_map { |p| split_paragraph(p) }
    return [] if pieces.empty?

    add_overlaps(accumulate(pieces))
  end

  private

  def extract_paragraphs
    @text.split(/\n{2,}/).map(&:strip).reject(&:empty?)
  end

  def split_paragraph(paragraph)
    return [ paragraph ] if paragraph.length <= @max_chunk_size

    paragraph.scan(word_wrap_pattern)
  end

  def word_wrap_pattern
    /\S.{0,#{@max_chunk_size - 1}}(?=\s|\z)|\S.{#{@max_chunk_size - 1}}/m
  end

  def accumulate(pieces)
    pieces.each_with_object([]) do |piece, chunks|
      merged = "#{chunks.last}\n\n#{piece}"
      if chunks.empty? || merged.length > @max_chunk_size
        chunks << piece
      else
        chunks[-1] = merged
      end
    end
  end

  def add_overlaps(chunks)
    overlapped = chunks.each_cons(2).map { |prev, chunk| tail_of(prev) + "\n\n" + chunk }
    [ chunks.first, *overlapped ]
  end

  def tail_of(chunk)
    tail = chunk[(-@overlap_size)..]
    chunk.length > @overlap_size ? tail : chunk
  end
end
