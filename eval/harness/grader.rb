# frozen_string_literal: true

# Deterministic answer grader and retrieval metric.
# Answers and chunks are normalized before matching, so "Eleven" matches "eleven"
# and "€3,750" matches "3,750 euros".
class Grader
  CURRENCY_PATTERN = /€|\beuros?\b/i

  # A not-found answer is one with no citations, in any language.
  def grade(answer, expected:, forbidden:, citations:)
    return :correct if correct?(answer, expected, forbidden)
    return :not_found if citations.empty?

    :wrong
  end

  # Calls ChunkRetriever directly (same Rails process — no extra HTTP round-trip).
  # Deterministic: the same stored embeddings always produce the same top-k for a user.
  # Score = true only when ALL expected strings appear across the retrieved chunks.
  # WARNING: if a branch adds a re-ranker inside AnswerConversationJob but outside
  # ChunkRetriever, the recall metric here will not reflect that re-ranking.
  # Expected interface: ChunkRetriever.new(user, question).call → Array<DocumentChunk>
  def recall_at_k(user, question, expected:)
    chunks = ChunkRetriever.new(user, question).call
    text = normalize(chunks.map(&:content).join(" "))
    [ all_present?(text, expected), chunks.map(&:id) ]
  end

  private

  def correct?(answer, expected, forbidden)
    text = normalize(answer)
    all_present?(text, expected) && none_present?(text, forbidden)
  end

  def all_present?(text, strings)
    strings.all? { |s| text.include?(normalize(s)) }
  end

  def none_present?(text, strings)
    strings.none? { |s| text.include?(normalize(s)) }
  end

  # Case-fold, drop currency words/symbols and collapse whitespace.
  def normalize(text)
    text.unicode_normalize(:nfkc).downcase.gsub(CURRENCY_PATTERN, " ").squish
  end
end
