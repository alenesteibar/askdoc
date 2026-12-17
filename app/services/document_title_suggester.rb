# frozen_string_literal: true

# Suggests a title for an uploaded PDF from the text of its first pages.
class DocumentTitleSuggester
  PAGES_TO_READ = 3
  MAX_INPUT_LENGTH = 4000
  MAX_TITLE_LENGTH = 80
  TITLE_TEMPERATURE = 0.2
  PAGE_SEPARATOR = "\n"
  # Collapses layout spacing but keeps line breaks, so the cover heading stays visible.
  HORIZONTAL_SPACE = /[ \t]+/
  READ_ERRORS = PdfPageCounter::READ_ERRORS

  SYSTEM_PROMPT = <<~PROMPT.freeze
    You suggest a title for a document from the text of its first pages.
    If the document states its own title (on the cover or as the first main
    heading), return that title as written.
    Otherwise, name what the document is about in a few words. Do not start
    with the kind of document (such as "Summary of" or "Report on") and do
    not include dates unless the date is the subject of the document.
    Use at most #{MAX_TITLE_LENGTH} characters. Reply with only the title:
    no quotes, no trailing punctuation, no explanation.
    Write the title in the language of the document and never translate it;
    keep acronyms and proper nouns as written.
  PROMPT

  def initialize(io, chat: RubyLLM.chat(model: LlmModels::TITLE))
    @io = io
    @chat = chat
  end

  # Returns nil when the PDF has no readable text.
  def call
    text = first_pages_text
    return if text.blank?

    generate_title(text).presence
  end

  private

  def first_pages_text
    compact_spacing(first_pages.map(&:text).join(PAGE_SEPARATOR))
  rescue *READ_ERRORS
    nil
  end

  def first_pages
    PDF::Reader.new(@io).pages.first(PAGES_TO_READ)
  end

  def compact_spacing(text)
    text.gsub(HORIZONTAL_SPACE, " ").strip
  end

  def generate_title(text)
    @chat.with_instructions(SYSTEM_PROMPT)
      .with_temperature(TITLE_TEMPERATURE)
      .ask(text.truncate(MAX_INPUT_LENGTH, omission: ""))
      .content
      .to_s
      .strip
      .truncate(MAX_TITLE_LENGTH, omission: "")
  end
end
