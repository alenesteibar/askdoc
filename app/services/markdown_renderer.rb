# frozen_string_literal: true

# Renders Markdown to sanitized, html_safe HTML.
class MarkdownRenderer
  MARKDOWN = Redcarpet::Markdown.new(
    Redcarpet::Render::HTML.new(hard_wrap: true, safe_links_only: true),
    autolink: true,
    tables: true,
    fenced_code_blocks: true,
    strikethrough: true,
    no_intra_emphasis: true
  )
  ALLOWED_TAGS = %w[p br strong em ul ol li h1 h2 h3 h4 h5 h6 code pre blockquote a table thead tbody tr th td del].freeze
  ALLOWED_ATTRIBUTES = %w[href rel].freeze

  def initialize(sanitizer: ActionController::Base.helpers)
    @sanitizer = sanitizer
  end

  def call(text)
    html = MARKDOWN.render(text.to_s)
    @sanitizer.sanitize(html, tags: ALLOWED_TAGS, attributes: ALLOWED_ATTRIBUTES)
  end
end
