# frozen_string_literal: true

class DocumentSummarizer
  SUMMARY_TEMPERATURE = 0.2
  SUMMARY_UNAVAILABLE = "Could not generate summary"
  MAX_TITLE_LENGTH = 100
  UNAVAILABLE_RESULT = {
    summary: SUMMARY_UNAVAILABLE, key_points: [].freeze, document_type: nil, entities: [].freeze, title: nil
  }.freeze

  SCHEMA = {
    type: "object",
    properties: {
      summary: { type: "string" },
      key_points: { type: "array", items: { type: "string" } },
      document_type: { type: "string" },
      entities: { type: "array", items: { type: "string" } },
      title: { type: "string" }
    },
    required: %w[summary key_points document_type entities title],
    additionalProperties: false
  }.freeze

  SYSTEM_PROMPT = <<~PROMPT.freeze
    You are an assistant that summarizes documents. Write everything in the
    language of the document, objective and without opinions. Use only
    information present in the document — never add outside context or
    inferences. Preserve the original's degree of certainty: keep proposals
    as proposals, estimates as estimates, and do not present tentative
    statements as decided facts.
    Return these fields:
    - summary: an overview of 1-2 sentences.
    - key_points: 3 to 5 concise points covering the main topics or sections.
    - document_type: a short label for the kind of document (for example
      contract, technical manual, quarterly report).
    - entities: the exact names of key organizations, products, projects,
      people, versions or periods mentioned in the document.
    - title: a concise title of at most 80 characters, without quotes or
      trailing punctuation. Write it in the same language as the document
      text itself (an English document gets an English title, a Spanish
      document a Spanish title) and never translate it.
    If the document is empty or unreadable, set summary to exactly
    "#{SUMMARY_UNAVAILABLE}", document_type and title to an empty string
    and leave key_points and entities empty.
  PROMPT

  def initialize(content)
    @content = content
  end

  def call
    parse_result(build_chat.ask(@content))
  end

  private

  def build_chat
    RubyLLM.chat(model: LlmModels::SUMMARY, protocol: LlmModels::OPENAI_CHAT_PROTOCOL)
      .with_instructions(SYSTEM_PROMPT)
      .with_temperature(SUMMARY_TEMPERATURE)
      .with_schema(SCHEMA)
  end

  # A model that ignores the schema may return text that is not a JSON object.
  def parse_result(response)
    parsed = response.parsed
    return unavailable_result unless parsed.is_a?(Hash) && parsed["summary"].is_a?(String) && parsed["summary"].present?

    normalize(parsed)
  rescue JSON::ParserError
    unavailable_result
  end

  def unavailable_result
    UNAVAILABLE_RESULT.deep_dup
  end

  def normalize(parsed)
    {
      summary: parsed["summary"].strip,
      key_points: string_list(parsed["key_points"]),
      document_type: parsed["document_type"].presence,
      entities: string_list(parsed["entities"]),
      title: parsed["title"].to_s.strip.truncate(MAX_TITLE_LENGTH, omission: "").presence
    }
  end

  def string_list(value)
    return [] unless value.is_a?(Array) && value.all?(String)

    value.map(&:strip).compact_blank
  end
end
