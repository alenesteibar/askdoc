# frozen_string_literal: true

class DocumentSearcher
  CHUNK_FETCH_LIMIT = 30
  DOCUMENT_RESULT_LIMIT = 10

  def initialize(user, query)
    @user = user
    @query = query
  end

  def call
    query_vector = embed
    best_chunks = nearest_best_chunks(query_vector)
    document_ids = best_chunks.keys.first(DOCUMENT_RESULT_LIMIT)

    return [] if document_ids.empty?

    documents = @user.documents.with_attached_file.where(id: document_ids).in_order_of(:id, document_ids)

    attach_best_chunks(documents, best_chunks)

    documents
  end

  private

  def embed
    RubyLLM.embed(@query, model: LlmModels::EMBEDDING, dimensions: LlmModels::EMBEDDING_DIMENSIONS).vectors
  end

  def nearest_best_chunks(query_vector)
    DocumentChunk
      .nearest_neighbors(:embedding, query_vector, distance: :cosine)
      .where(document: @user.documents)
      .where.not(embedding: nil)
      .limit(CHUNK_FETCH_LIMIT)
      .each_with_object({}) { |chunk, map| map[chunk.document_id] ||= chunk }
  end

  def attach_best_chunks(documents, best_chunks)
    documents.each { |doc| doc.best_chunk = best_chunks[doc.id] }
  end
end
