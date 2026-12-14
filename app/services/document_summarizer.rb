# frozen_string_literal: true

class DocumentSummarizer
  CONTENT_TRUNCATION_LIMIT = 8000
  SUMMARY_TEMPERATURE = 0.2
  SUMMARY_UNAVAILABLE = "Could not generate summary"

  SYSTEM_PROMPT = <<~PROMPT.freeze
    You are an assistant that summarizes documents. Write a summary of no
    more than 80 words in English, objective and without opinions. Use only
    information present in the document — never add outside context or
    inferences. Preserve the original's degree of certainty: keep proposals
    as proposals, estimates as estimates, and do not present tentative
    statements as decided facts. If the document is empty or unreadable,
    respond with exactly this text: Could not generate summary
  PROMPT

  def initialize(content)
    @content = content
  end

  def call
    RubyLLM.chat(model: LlmModels::SUMMARY, protocol: LlmModels::OPENAI_CHAT_PROTOCOL)
      .with_instructions(SYSTEM_PROMPT)
      .with_temperature(SUMMARY_TEMPERATURE)
      .ask(@content[0, CONTENT_TRUNCATION_LIMIT])
      .content
  end
end
