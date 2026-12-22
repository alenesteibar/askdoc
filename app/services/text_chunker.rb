# frozen_string_literal: true

# Splits a Markdown document into chunks (the pieces that get embedded and searched):
#
#   1. Parse Markdown into typed blocks (headings, tables, lists, fenced code, paragraphs),
#      tracking optional `<!-- page:N -->` markers without including them in chunk text.
#   2. Split any block longer than `size` according to its structure (e.g. repeating table headers).
#   3. Merge consecutive blocks up to `size` without leaving headings orphaned at the end of a chunk.
class TextChunker
  # Maximum chunk length in characters (override with the CHUNK_SIZE env var).
  SIZE = (ENV["CHUNK_SIZE"] || 1000).to_i

  BLOCK_SEPARATOR = "\n\n"
  LINE_SEPARATOR = "\n"
  SENTENCE_SEPARATOR = " "
  PAGE_MARKER_FORMAT = "<!-- page:%<page>d -->"

  PAGE_MARKER_LINE = /\A<!--\s*page:\s*(\d+)\s*-->\z/i
  FENCE_START = /\A(`{3,}|~{3,})/
  HEADING_LINE = /\A\#{1,6}\s+\S/
  TABLE_SEPARATOR = /\A\|?\s*:?-{3,}:?\s*(\|\s*:?-{3,}:?\s*)*\|?\z/
  LIST_ITEM_LINE = /\A\s*(?:[-*+]|\d+[.)])\s+/
  SENTENCE_BOUNDARY = /(?<=[.!?])\s+|\n/

  Chunk = Data.define(:content, :page_number)

  Block = Data.define(:type, :content, :page_number) do
    def heading?
      type == :heading
    end
  end

  def self.page_marker(number)
    format(PAGE_MARKER_FORMAT, page: number)
  end

  def initialize(text, size: SIZE)
    @text = text.to_s
    @size = size
  end

  def call
    blocks = parse_blocks.flat_map { |block| split_block(block) }
    merge_blocks(blocks)
  end

  private

  def parse_blocks
    lines = @text.lines(chomp: true)
    blocks = []
    index = 0
    current_page = nil

    while index < lines.length
      if lines[index].strip.empty?
        index += 1
      elsif page_marker_line?(lines[index])
        current_page = extract_page_number(lines[index])
        index += 1
      else
        block, index = read_next_block(lines, index, current_page)
        blocks << block
      end
    end

    blocks
  end

  def read_next_block(lines, index, page_number)
    if fence_start?(lines[index])
      read_code_block(lines, index, page_number)
    elsif heading_line?(lines[index])
      [ Block.new(type: :heading, content: lines[index].strip, page_number: page_number), index + 1 ]
    elsif table_start?(lines, index)
      read_table_block(lines, index, page_number)
    elsif list_item_line?(lines[index])
      read_list_block(lines, index, page_number)
    else
      read_paragraph_block(lines, index, page_number)
    end
  end

  def read_code_block(lines, index, page_number)
    fence = lines[index][FENCE_START, 1]
    closing = /\A#{Regexp.escape(fence[0])}{#{fence.length},}\s*\z/
    collected = [ lines[index] ]
    index += 1

    while index < lines.length
      collected << lines[index]
      index += 1
      break if lines[index - 1].match?(closing)
    end

    [ Block.new(type: :code, content: collected.join(LINE_SEPARATOR), page_number: page_number), index ]
  end

  def read_table_block(lines, index, page_number)
    collected = []
    while index < lines.length && !lines[index].strip.empty? && lines[index].include?("|")
      collected << lines[index].strip
      index += 1
    end

    [ Block.new(type: :table, content: collected.join(LINE_SEPARATOR), page_number: page_number), index ]
  end

  def read_list_block(lines, index, page_number)
    collected = []
    while index < lines.length && !lines[index].strip.empty?
      break if !collected.empty? && list_boundary?(lines, index)

      collected << lines[index]
      index += 1
    end

    [ Block.new(type: :list, content: collected.join(LINE_SEPARATOR).strip, page_number: page_number), index ]
  end

  def read_paragraph_block(lines, index, page_number)
    collected = []
    while index < lines.length && !lines[index].strip.empty?
      break if !collected.empty? && block_boundary?(lines, index)

      collected << lines[index]
      index += 1
    end

    [ Block.new(type: :paragraph, content: collected.join(LINE_SEPARATOR).strip, page_number: page_number), index ]
  end

  def list_boundary?(lines, index)
    page_marker_line?(lines[index]) || fence_start?(lines[index]) ||
      heading_line?(lines[index]) || table_start?(lines, index)
  end

  def block_boundary?(lines, index)
    list_boundary?(lines, index) || list_item_line?(lines[index])
  end

  def page_marker_line?(line)
    line.strip.match?(PAGE_MARKER_LINE)
  end

  def extract_page_number(line)
    number = line.strip[PAGE_MARKER_LINE, 1].to_i
    number.positive? ? number : nil
  end

  def fence_start?(line)
    line.match?(FENCE_START)
  end

  def heading_line?(line)
    line.match?(HEADING_LINE)
  end

  def table_start?(lines, index)
    next_line = lines[index + 1]
    return false if next_line.nil?

    lines[index].include?("|") && next_line.strip.match?(TABLE_SEPARATOR)
  end

  def list_item_line?(line)
    line.match?(LIST_ITEM_LINE)
  end

  def split_block(block)
    return [ block ] if block.content.length <= @size

    case block.type
    when :table then split_table(block)
    when :list then split_list(block)
    when :code then split_code(block)
    when :heading then wrap(block.content).map { |piece| Block.new(type: :heading, content: piece, page_number: block.page_number) }
    else split_paragraph(block)
    end
  end

  # Splits a large table by rows while repeating the header and separator in each chunk.
  def split_table(block)
    lines = block.content.lines(chomp: true)
    header = lines.first(2).join(LINE_SEPARATOR)
    rows = lines.drop(2)
    return [ block ] if rows.empty?

    chunks = []
    current = nil

    rows.each do |row|
      candidate = current ? "#{current}#{LINE_SEPARATOR}#{row}" : "#{header}#{LINE_SEPARATOR}#{row}"
      if current && candidate.length <= @size
        current = candidate
      else
        chunks << Block.new(type: :table, content: current, page_number: block.page_number) if current
        current = "#{header}#{LINE_SEPARATOR}#{row}"
      end
    end

    chunks << Block.new(type: :table, content: current, page_number: block.page_number) if current
    chunks
  end

  def split_list(block)
    items = group_list_items(block.content).flat_map { |item| item.length <= @size ? [ item ] : wrap(item) }
    merge_strings(items, separator: LINE_SEPARATOR).map do |piece|
      Block.new(type: :list, content: piece, page_number: block.page_number)
    end
  end

  def group_list_items(content)
    content.lines(chomp: true).each_with_object([]) do |line, items|
      if list_item_line?(line) || items.empty?
        items << line
      else
        items[-1] = "#{items[-1]}#{LINE_SEPARATOR}#{line}"
      end
    end
  end

  def split_code(block)
    lines = block.content.lines(chomp: true)
    open_fence = lines.first
    fence_marker = open_fence[FENCE_START, 1]
    has_closing = lines.length > 1 && lines.last.match?(/\A#{Regexp.escape(fence_marker[0])}{#{fence_marker.length},}\s*\z/)
    close_fence = has_closing ? lines.last : fence_marker
    body = has_closing ? lines[1..-2] : lines[1..]
    return [ block ] if body.empty?

    pack_code_lines(body, open_fence, close_fence, block.page_number)
  end

  def pack_code_lines(body, open_fence, close_fence, page_number)
    chunks = []
    current_lines = []

    body.each do |line|
      candidate_lines = current_lines + [ line ]
      if !current_lines.empty? && wrap_fence(candidate_lines, open_fence, close_fence).length > @size
        chunks << Block.new(type: :code, content: wrap_fence(current_lines, open_fence, close_fence), page_number: page_number)
        current_lines = [ line ]
      else
        current_lines = candidate_lines
      end
    end

    chunks << Block.new(type: :code, content: wrap_fence(current_lines, open_fence, close_fence), page_number: page_number) unless current_lines.empty?
    chunks
  end

  def wrap_fence(lines, open_fence, close_fence)
    [ open_fence, *lines, close_fence ].join(LINE_SEPARATOR)
  end

  def split_paragraph(block)
    sentences = block.content.split(SENTENCE_BOUNDARY).flat_map { |sentence| wrap(sentence) }
    merge_strings(sentences, separator: SENTENCE_SEPARATOR).map do |piece|
      Block.new(type: :paragraph, content: piece, page_number: block.page_number)
    end
  end

  # Last resort for a sentence longer than `size`: break it at spaces, never inside a word.
  def wrap(text)
    text.gsub(/(.{1,#{@size}})(\s+|\z)/, "\\1\n").split(LINE_SEPARATOR)
  end

  def merge_blocks(blocks)
    chunks = []

    blocks.each_with_index do |block, index|
      last = chunks.last
      next_block = blocks[index + 1]

      if last && fits?(last.content, block.content, BLOCK_SEPARATOR) && !would_orphan_heading?(last, block, next_block)
        chunks[-1] = Chunk.new(
          content: "#{last.content}#{BLOCK_SEPARATOR}#{block.content}",
          page_number: last.page_number || block.page_number
        )
      else
        chunks << Chunk.new(content: block.content, page_number: block.page_number)
      end
    end

    chunks
  end

  def would_orphan_heading?(current_chunk, block, next_block)
    return false unless block.heading? && next_block

    combined_with_heading = "#{current_chunk.content}#{BLOCK_SEPARATOR}#{block.content}"
    !fits?(combined_with_heading, next_block.content, BLOCK_SEPARATOR)
  end

  def fits?(first, second, separator)
    first.length + separator.length + second.length <= @size
  end

  def merge_strings(pieces, separator:)
    pieces.each_with_object([]) do |piece, chunks|
      last = chunks.last
      if last && fits?(last, piece, separator)
        chunks[-1] = "#{last}#{separator}#{piece}"
      else
        chunks << piece
      end
    end
  end
end
