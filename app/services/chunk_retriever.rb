# frozen_string_literal: true

class ChunkRetriever
  CHUNK_LIMIT = 5
  DISTANCE = :cosine

  def initialize(user, question)
    @user = user
    @question = question
  end

  def call
    retrieve(embed)
  end

  private

  def embed
    RubyLLM.embed(@question, model: LlmModels::EMBEDDING, dimensions: LlmModels::EMBEDDING_DIMENSIONS).vectors
  end

  def retrieve(query_vector)
    DocumentChunk
      .nearest_neighbors(:embedding, query_vector, distance: DISTANCE)
      .where(document: @user.documents.processed)
      .where.not(embedding: nil)
      .limit(CHUNK_LIMIT)
      .to_a
  end
end
