# frozen_string_literal: true

class CitationBuilder
  Result = Struct.new(:citations, :content)

  def initialize(raw_content, chunks)
    @raw_content = raw_content
    @chunks = chunks
  end

  def call
    @counter = 0
    @seen = {}
    @citations = []

    Result.new(@citations, deduplicate(rewrite_markers))
  end

  private

  def rewrite_markers
    @raw_content.gsub(/\[(\d+)\]/) { renumber_marker($1.to_i) }
  end

  def renumber_marker(pos)
    register_new_citation(pos)
    "[#{@seen.fetch(pos, pos)}]"
  end

  def register_new_citation(pos)
    return if @seen.key?(pos)

    chunk = @chunks[pos - 1]
    return unless chunk

    @counter += 1
    @seen[pos] = @counter
    @citations << [ @counter, chunk ]
  end

  def deduplicate(content)
    content.gsub(/(\[\d+\])(?:\s*\1)+/, "\\1")
  end
end
