# frozen_string_literal: true

# Rewrites a follow-up question into a standalone search query using the recent turns.
class FollowUpQueryRewriter
  MAX_CONTEXT_MESSAGES = 6
  ASSISTANT_MAX_LENGTH = 300
  REWRITE_TEMPERATURE = 0.0
  CITATION_MARKER = /\s*\[\d+\]/

  INSTRUCTIONS = <<~PROMPT.freeze
    Rewrite the last question of the conversation as a self-contained search
    query, written in the same language as the last question (for example a
    Spanish question gives a Spanish query). Never translate it to English or to
    the language of the earlier turns. Resolve relative
    references (for example "6 years before") into explicit values, computed
    from the entities or years in the conversation turns, not from today's date.
    Give priority to the most recent turns: do not follow an older dominant
    topic when the latest turns point elsewhere. Reply with only the query,
    with no explanation and no quotes.
  PROMPT

  def call(question, history)
    RubyLLM.chat(model: LlmModels::REWRITE)
      .with_instructions(INSTRUCTIONS)
      .with_temperature(REWRITE_TEMPERATURE)
      .ask(build_prompt(question, history))
      .content
      .to_s
      .squish
  end

  private

  def build_prompt(question, history)
    turns = history.last(MAX_CONTEXT_MESSAGES).map { |message| format_turn(message) }
    (turns + [ "Question: #{question}" ]).join("\n")
  end

  def format_turn(message)
    content = clean_content(message.content)
    return "User: #{content}" if message.role == "user"

    "Assistant: #{content.truncate(ASSISTANT_MAX_LENGTH)}"
  end

  def clean_content(content)
    content.to_s.gsub(CITATION_MARKER, "").squish
  end
end
