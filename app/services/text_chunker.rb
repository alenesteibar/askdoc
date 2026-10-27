# frozen_string_literal: true

# Splits a document into chunks (the pieces that get embedded and searched):
#
#   1. Split at blank lines into paragraphs.
#   2. Cut any paragraph longer than `size` into sentences.
#   3. Merge consecutive short pieces up to `size`.
class TextChunker
  # Maximum chunk length in characters (override with the CHUNK_SIZE env var).
  SIZE = (ENV["CHUNK_SIZE"] || 1000).to_i

  def initialize(text, size: SIZE)
    @text = text.to_s
    @size = size
  end

  def call
    merge(paragraphs.flat_map { |paragraph| split_long(paragraph) })
  end

  private

  # Blocks of text separated by blank lines.
  def paragraphs
    @text.split(/\n{2,}/).map(&:strip).reject(&:empty?)
  end

  # A block that is too long is cut into sentences (and at line breaks, which PDFs
  # put in the middle of sentences), then repacked up to `size`.
  def split_long(block)
    return [ block ] if block.length <= @size

    sentences = block.split(/(?<=[.!?])\s+|\n/).flat_map { |sentence| wrap(sentence) }
    merge(sentences, separator: " ")
  end

  # Last resort for a sentence longer than `size`: break it at spaces, never inside a word.
  def wrap(text)
    text.gsub(/(.{1,#{@size}})(\s+|\z)/, "\\1\n").split("\n")
  end

  # Joins consecutive pieces up to `size`.
  def merge(pieces, separator: "\n\n")
    pieces.each_with_object([]) do |piece, chunks|
      last = chunks.last
      if last && last.length + separator.length + piece.length <= @size
        chunks[-1] = "#{last}#{separator}#{piece}"
      else
        chunks << piece
      end
    end
  end
end
