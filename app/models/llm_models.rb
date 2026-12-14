# frozen_string_literal: true

# Single place for every LLM model the app calls.
# EMBEDDING is tied to the vector(1536) column: changing it needs a migration and a re-embed.
module LlmModels
  ANSWER = "claude-haiku-4-5"
  CONTEXT = "claude-haiku-4-5"
  SUMMARY = "gpt-4.1-mini"
  TITLE = "claude-haiku-4-5"
  EMBEDDING = "text-embedding-3-small"

  # ruby_llm's default Responses protocol sends reasoning.encrypted_content,
  # which non-reasoning OpenAI models like gpt-4.1-mini reject with a 400.
  OPENAI_CHAT_PROTOCOL = :chat_completions
end
