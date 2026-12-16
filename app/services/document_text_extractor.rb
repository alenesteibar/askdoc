# frozen_string_literal: true

# Extracts structured Markdown from an attached PDF using a multimodal LLM.
class DocumentTextExtractor
  BATCH_SEPARATOR = "\n\n"
  PDF_MIME_TYPE = "application/pdf"
  DEFAULT_FILENAME = "document.pdf"
  CODE_FENCE_PATTERN = /\A```(?:markdown|md)?\s*\n(.*?)\n```\s*\z/m

  EXTRACTION_PROMPT = <<~PROMPT.strip
    Convert the attached PDF pages into clean, faithful Markdown.
    Follow these rules strictly:
    - Preserve all meaningful text faithfully. Do not summarize, omit content, or add commentary.
    - Use Markdown headings (#, ##, ###) matching the document structure.
    - Join broken mid-sentence line wraps into clean paragraphs separated by blank lines.
    - Preserve bulleted and numbered lists as Markdown lists.
    - Format tables as valid GitHub Flavored Markdown tables with header and separator rows.
    - Omit repetitive running page headers, footers, and page numbers.
    - Return only the Markdown content without wrapping it in a code fence.
    - If the pages contain no readable text, return an empty string.
  PROMPT

  def initialize(document, client: RubyLLM, splitter: PdfPageSplitter.new)
    @document = document
    @client = client
    @splitter = splitter
  end

  def call
    return "" unless @document.file.attached?

    pdf_bytes = @document.file.download
    return "" unless readable_pdf?(pdf_bytes)

    extract_batches(pdf_bytes)
  end

  private

  def readable_pdf?(pdf_bytes)
    page_count = PdfPageCounter.new(StringIO.new(pdf_bytes)).call
    page_count.present? && page_count.positive?
  end

  def extract_batches(pdf_bytes)
    @splitter.call(pdf_bytes)
      .map { |batch_bytes| extract_batch(batch_bytes) }
      .reject(&:empty?)
      .join(BATCH_SEPARATOR)
  end

  def extract_batch(batch_bytes)
    attachment = build_attachment(batch_bytes)
    response = @client.chat(model: LlmModels::EXTRACTION).ask(EXTRACTION_PROMPT, with: attachment)
    clean_markdown(response.content)
  end

  def build_attachment(batch_bytes)
    RubyLLM::Attachment.new(StringIO.new(batch_bytes), filename: filename, mime_type: PDF_MIME_TYPE)
  end

  def filename
    @document.file.filename&.to_s.presence || DEFAULT_FILENAME
  end

  def clean_markdown(text)
    stripped = text.to_s.strip
    match = stripped.match(CODE_FENCE_PATTERN)
    match ? match[1].strip : stripped
  end
end
