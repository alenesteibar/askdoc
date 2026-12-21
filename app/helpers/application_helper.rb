# frozen_string_literal: true

module ApplicationHelper
  MARKDOWN_TAGS = %w[p br strong em ul ol li h1 h2 h3 h4 h5 h6 code pre blockquote a table thead tbody tr th td del].freeze
  MARKDOWN_ATTRIBUTES = %w[href rel].freeze
  INLINE_MARKDOWN_TAGS = %w[strong em code del].freeze

  MARKDOWN = Redcarpet::Markdown.new(
    Redcarpet::Render::HTML.new(hard_wrap: true, safe_links_only: true),
    autolink: true,
    tables: true,
    fenced_code_blocks: true,
    strikethrough: true,
    no_intra_emphasis: true
  )

  def render_markdown(text)
    content = MARKDOWN.render(text.to_s)
    sanitize(content, tags: MARKDOWN_TAGS, attributes: MARKDOWN_ATTRIBUTES)
  end

  def render_inline_markdown(text)
    content = MARKDOWN.render(text.to_s).strip
    sanitize(content, tags: INLINE_MARKDOWN_TAGS, attributes: [])
  end
end
