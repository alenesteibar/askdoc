# frozen_string_literal: true

# Single place for every LLM model the app calls.
# EMBEDDING is tied to the vector(1536) column: changing it needs a migration and a re-embed.
module LlmModels
  ANSWER = "claude-haiku-4-5"
  CONTEXT = "claude-haiku-4-5"
  REWRITE = "claude-haiku-4-5"
  EXTRACTION = "gemini-3.1-flash-lite"
  SUMMARY = "gpt-4.1-mini"
  TITLE = "gpt-5.4-nano"
  EMBEDDING = "gemini-embedding-001"
  EMBEDDING_DIMENSIONS = 1536

  # ruby_llm's default Responses protocol sends reasoning.encrypted_content,
  # which non-reasoning OpenAI models like gpt-4.1-mini reject with a 400.
  OPENAI_CHAT_PROTOCOL = :chat_completions
end
