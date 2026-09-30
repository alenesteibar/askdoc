# frozen_string_literal: true

class ConversationTitleGenerator
  TITLE_MODEL = "claude-haiku-4-5"
  TITLE_TEMPERATURE = 0.3
  MAX_INPUT_LENGTH = 500
  MAX_TITLE_LENGTH = 60

  SYSTEM_PROMPT = <<~PROMPT.freeze
    Generate a short, clear title (maximum 60 characters) that summarises
    the following question or message. Reply with only the title — no
    punctuation at the end, no quotes, no explanation.
  PROMPT

  def self.fallback(content)
    content.truncate(MAX_TITLE_LENGTH)
  end

  def initialize(content)
    @content = content
  end

  def call
    generate_title.presence || self.class.fallback(@content)
  end

  private

    def generate_title
      RubyLLM.chat(model: TITLE_MODEL)
        .with_instructions(SYSTEM_PROMPT)
        .with_temperature(TITLE_TEMPERATURE)
        .ask(@content[0, MAX_INPUT_LENGTH])
        .content
        .strip
        .truncate(MAX_TITLE_LENGTH)
    end
end
