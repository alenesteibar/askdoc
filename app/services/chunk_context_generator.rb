# frozen_string_literal: true

class ChunkContextGenerator
  CONTEXT_MODEL = "claude-haiku-4-5"
  CONTEXT_TEMPERATURE = 0.1
  DOCUMENT_TRUNCATION_LIMIT = 400_000

  INSTRUCTIONS = <<~PROMPT.freeze
    You are a precise assistant that situates document excerpts within their source document.

    Given the excerpt below, write 1–2 sentences that describe what this excerpt covers
    and where it fits within the document above (which section, clause, topic, or argument).
    Use only information present in the document. Do not summarize the excerpt verbatim.
    Do not add outside context or opinions.
    Output only the context sentences — no labels, no preamble, no bullet points.
  PROMPT

  def initialize(document_content, chunk_text)
    @document_content = document_content
    @chunk_text = chunk_text
  end

  def call
    build_chat.ask(@chunk_text).content
  end

  private

  def build_chat
    RubyLLM.chat(model: CONTEXT_MODEL)
      .with_caching
      .with_instructions(build_system_prompt, cache_until_here: true)
      .with_temperature(CONTEXT_TEMPERATURE)
  end

  def build_system_prompt
    truncated = @document_content[0, DOCUMENT_TRUNCATION_LIMIT]
    <<~PROMPT
      #{INSTRUCTIONS}
      <document>
      #{truncated}
      </document>
    PROMPT
  end
end
