# frozen_string_literal: true

# Deterministic answer grader and retrieval metric.
class Grader
  # :not_found is checked before :correct because ANSWER_UNAVAILABLE may have
  # a trailing explanation appended by the LLM.
  def grade(answer, expected:, forbidden:)
    return :not_found if answer.strip.start_with?(QuestionAnswerer::ANSWER_UNAVAILABLE)
    return :correct if expected.all? { |s| answer.include?(s) } &&
                       forbidden.none? { |s| answer.include?(s) }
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
    all_text = chunks.map(&:content).join(" ")
    score = expected.all? { |s| all_text.include?(s) }
    [ score, chunks.map(&:id) ]
  end
end
