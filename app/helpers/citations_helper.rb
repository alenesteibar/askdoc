# frozen_string_literal: true

module CitationsHelper
  CITATION_MARKER_PATTERN = /\[(\d+)\]/
  CITATION_FRAME_ID = "citation-popover-frame"
  SKIPPED_ANCESTOR_TAGS = %w[code pre a button].freeze

  def render_message_content(content, citations)
    html = render_markdown(content)
    return html if citations.blank?

    link_citation_markers(html, citations.index_by(&:position))
  end

  private

  def link_citation_markers(html, citations_by_position)
    fragment = Nokogiri::HTML::DocumentFragment.parse(html)

    fragment.xpath(".//text()").each do |text_node|
      next if inside_skipped_tag?(text_node)
      next unless text_node.content.match?(CITATION_MARKER_PATTERN)

      replace_markers_in_node(text_node, citations_by_position)
    end

    fragment.to_html.html_safe
  end

  def inside_skipped_tag?(node)
    node.ancestors.any? { |ancestor| SKIPPED_ANCESTOR_TAGS.include?(ancestor.name) }
  end

  def replace_markers_in_node(text_node, citations_by_position)
    return unless matching_marker?(text_node.content, citations_by_position)

    replaced = replace_markers_in_text(text_node.content, citations_by_position)
    text_node.replace(Nokogiri::HTML::DocumentFragment.parse(replaced))
  end

  def matching_marker?(text, citations_by_position)
    text.scan(CITATION_MARKER_PATTERN).any? { |match| citations_by_position.key?(match.first.to_i) }
  end

  def replace_markers_in_text(text, citations_by_position)
    escaped = ERB::Util.html_escape(text)
    escaped.gsub(CITATION_MARKER_PATTERN) do |match|
      citation = citations_by_position[Regexp.last_match(1).to_i]
      citation ? citation_pill_link(citation) : match
    end
  end

  def citation_pill_link(citation)
    link_to(
      citation.position,
      message_citation_path(citation),
      class: "citation-pill",
      title: citation.document_chunk.document.title,
      data: {
        turbo_frame: CITATION_FRAME_ID,
        citation_id: citation.id,
        citation_position: citation.position,
        action: "click->citation-popover#open"
      }
    )
  end
end
