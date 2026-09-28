# frozen_string_literal: true

class CitationBuilder
  Result = Struct.new(:citations, :content)

  def initialize(raw_content, chunks)
    @raw_content = raw_content
    @chunks = chunks
  end

  def call
    citations, content = renumber_markers
    Result.new(citations, deduplicate(content))
  end

  private

  def renumber_markers
    counter = 0
    seen = {}
    citations = []

    content = @raw_content.gsub(/\[(\d+)\]/) do
      pos = $1.to_i
      unless seen.key?(pos)
        chunk = @chunks[pos - 1]
        if chunk
          counter += 1
          seen[pos] = counter
          citations << [ counter, chunk ]
        end
      end
      seen.key?(pos) ? "[#{seen[pos]}]" : "[#{pos}]"
    end

    [ citations, content ]
  end

  def deduplicate(content)
    content.gsub(/(\[\d+\])(?:\s*\1)+/, "\\1")
  end
end
