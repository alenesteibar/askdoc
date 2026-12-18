# frozen_string_literal: true

# Hybrid retrieval: pgvector cosine search and Postgres full-text search, fused with RRF.
class ChunkRetriever
  CHUNK_LIMIT = 5
  DISTANCE = :cosine
  CANDIDATE_LIMIT = 20
  RRF_K = 60
  LEXICAL_NORMALIZATION = 32
  TS_CONFIG = "simple"

  def initialize(user, question)
    @user = user
    @question = question
  end

  def call
    fuse(vector_candidates, lexical_candidates)
  end

  private

  def embed
    RubyLLM.embed(@question, model: LlmModels::EMBEDDING, dimensions: LlmModels::EMBEDDING_DIMENSIONS).vectors
  end

  def base_scope
    DocumentChunk.where(document: @user.documents.processed).where.not(embedding: nil)
  end

  def vector_candidates
    base_scope.nearest_neighbors(:embedding, embed, distance: DISTANCE).limit(CANDIDATE_LIMIT).to_a
  end

  def lexical_candidates
    tsquery = LexicalQueryBuilder.new(@question).call
    return [] if tsquery.nil?

    base_scope
      .where("search_vector @@ to_tsquery(?, ?)", TS_CONFIG, tsquery)
      .reorder(Arel.sql(rank_order(tsquery)))
      .limit(CANDIDATE_LIMIT)
      .to_a
  end

  def rank_order(tsquery)
    DocumentChunk.sanitize_sql_array([
      "ts_rank(search_vector, to_tsquery(?, ?), ?) DESC, id ASC", TS_CONFIG, tsquery, LEXICAL_NORMALIZATION
    ])
  end

  # Reciprocal Rank Fusion; ties go to the better vector rank.
  def fuse(vector_chunks, lexical_chunks)
    scores = Hash.new(0.0)
    [ vector_chunks, lexical_chunks ].each { |list| add_rrf_scores(scores, list) }
    chunks = (vector_chunks + lexical_chunks).uniq(&:id)
    vector_ranks = vector_chunks.each_with_index.to_h { |chunk, index| [ chunk.id, index ] }

    chunks
      .sort_by { |chunk| [ -scores[chunk.id], vector_ranks.fetch(chunk.id, Float::INFINITY) ] }
      .first(CHUNK_LIMIT)
  end

  def add_rrf_scores(scores, chunks)
    chunks.each_with_index { |chunk, index| scores[chunk.id] += 1.0 / (RRF_K + index + 1) }
  end
end
