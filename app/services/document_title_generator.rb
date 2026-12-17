# frozen_string_literal: true

# Suggests a title for a processed document from its summary or first chunks.
class DocumentTitleGenerator
  TITLE_TEMPERATURE = 0.3
  MAX_INPUT_LENGTH = 2000
  MAX_TITLE_LENGTH = 60
  CHUNK_SEPARATOR = "\n\n"
  SOURCE_CHUNK_COUNT = 5

  SYSTEM_PROMPT = <<~PROMPT.freeze
    Generate a short, clear title (maximum 60 characters) for the document
    described below. Reply with only the title — no punctuation at the end,
    no quotes, no explanation. Write the title in the same language as the
    document and never translate it into English; keep acronyms and proper
    nouns as written.
  PROMPT

  def initialize(document)
    @document = document
  end

  # Returns the title, or nil when there is nothing to base it on.
  def call
    input = source_text
    return if input.blank?

    generate_title(input).presence
  end

  private

  def source_text
    (summary_text.presence || chunk_text).to_s.truncate(MAX_INPUT_LENGTH, omission: "")
  end

  def summary_text
    return unless summary_available?

    [ @document.summary, @document.document_type, @document.key_points.join("; ") ].compact_blank.join(CHUNK_SEPARATOR)
  end

  def summary_available?
    @document.summary.present? && @document.summary != DocumentSummarizer::SUMMARY_UNAVAILABLE
  end

  def chunk_text
    @document.document_chunks.order(:position).limit(SOURCE_CHUNK_COUNT).pluck(:content).join(CHUNK_SEPARATOR)
  end

  def generate_title(input)
    RubyLLM.chat(model: LlmModels::TITLE)
      .with_instructions(SYSTEM_PROMPT)
      .with_temperature(TITLE_TEMPERATURE)
      .ask(input)
      .content
      .strip
      .truncate(MAX_TITLE_LENGTH, omission: "")
  end
end
