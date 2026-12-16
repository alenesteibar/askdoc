# frozen_string_literal: true

# Splits a Markdown document into chunks (the pieces that get embedded and searched):
#
#   1. Parse Markdown into typed blocks (headings, tables, lists, fenced code, paragraphs).
#   2. Split any block longer than `size` according to its structure (e.g. repeating table headers).
#   3. Merge consecutive blocks up to `size` without leaving headings orphaned at the end of a chunk.
class TextChunker
  # Maximum chunk length in characters (override with the CHUNK_SIZE env var).
  SIZE = (ENV["CHUNK_SIZE"] || 1000).to_i

  BLOCK_SEPARATOR = "\n\n"
  LINE_SEPARATOR = "\n"
  SENTENCE_SEPARATOR = " "

  FENCE_START = /\A(`{3,}|~{3,})/
  HEADING_LINE = /\A\#{1,6}\s+\S/
  TABLE_SEPARATOR = /\A\|?\s*:?-{3,}:?\s*(\|\s*:?-{3,}:?\s*)*\|?\z/
  LIST_ITEM_LINE = /\A\s*(?:[-*+]|\d+[.)])\s+/
  SENTENCE_BOUNDARY = /(?<=[.!?])\s+|\n/

  Block = Data.define(:type, :content) do
    def heading?
      type == :heading
    end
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

    while index < lines.length
      if lines[index].strip.empty?
        index += 1
      else
        block, index = read_next_block(lines, index)
        blocks << block
      end
    end

    blocks
  end

  def read_next_block(lines, index)
    if fence_start?(lines[index])
      read_code_block(lines, index)
    elsif heading_line?(lines[index])
      [ Block.new(type: :heading, content: lines[index].strip), index + 1 ]
    elsif table_start?(lines, index)
      read_table_block(lines, index)
    elsif list_item_line?(lines[index])
      read_list_block(lines, index)
    else
      read_paragraph_block(lines, index)
    end
  end

  def read_code_block(lines, index)
    fence = lines[index][FENCE_START, 1]
    closing = /\A#{Regexp.escape(fence[0])}{#{fence.length},}\s*\z/
    collected = [ lines[index] ]
    index += 1

    while index < lines.length
      collected << lines[index]
      index += 1
      break if lines[index - 1].match?(closing)
    end

    [ Block.new(type: :code, content: collected.join(LINE_SEPARATOR)), index ]
  end

  def read_table_block(lines, index)
    collected = []
    while index < lines.length && !lines[index].strip.empty? && lines[index].include?("|")
      collected << lines[index].strip
      index += 1
    end

    [ Block.new(type: :table, content: collected.join(LINE_SEPARATOR)), index ]
  end

  def read_list_block(lines, index)
    collected = []
    while index < lines.length && !lines[index].strip.empty?
      break if !collected.empty? && (fence_start?(lines[index]) || heading_line?(lines[index]) || table_start?(lines, index))

      collected << lines[index]
      index += 1
    end

    [ Block.new(type: :list, content: collected.join(LINE_SEPARATOR).strip), index ]
  end

  def read_paragraph_block(lines, index)
    collected = []
    while index < lines.length && !lines[index].strip.empty?
      break if !collected.empty? && block_boundary?(lines, index)

      collected << lines[index]
      index += 1
    end

    [ Block.new(type: :paragraph, content: collected.join(LINE_SEPARATOR).strip), index ]
  end

  def block_boundary?(lines, index)
    fence_start?(lines[index]) || heading_line?(lines[index]) ||
      table_start?(lines, index) || list_item_line?(lines[index])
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
    when :table then split_table(block.content)
    when :list then split_list(block.content)
    when :code then split_code(block.content)
    when :heading then wrap(block.content).map { |piece| Block.new(type: :heading, content: piece) }
    else split_paragraph(block.content)
    end
  end

  # Splits a large table by rows while repeating the header and separator in each chunk.
  def split_table(content)
    lines = content.lines(chomp: true)
    header = lines.first(2).join(LINE_SEPARATOR)
    rows = lines.drop(2)
    return [ Block.new(type: :table, content: content) ] if rows.empty?

    chunks = []
    current = nil

    rows.each do |row|
      candidate = current ? "#{current}#{LINE_SEPARATOR}#{row}" : "#{header}#{LINE_SEPARATOR}#{row}"
      if current && candidate.length <= @size
        current = candidate
      else
        chunks << Block.new(type: :table, content: current) if current
        current = "#{header}#{LINE_SEPARATOR}#{row}"
      end
    end

    chunks << Block.new(type: :table, content: current) if current
    chunks
  end

  def split_list(content)
    items = group_list_items(content).flat_map { |item| item.length <= @size ? [ item ] : wrap(item) }
    merge_strings(items, separator: LINE_SEPARATOR).map { |piece| Block.new(type: :list, content: piece) }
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

  def split_code(content)
    lines = content.lines(chomp: true)
    open_fence = lines.first
    fence_marker = open_fence[FENCE_START, 1]
    has_closing = lines.length > 1 && lines.last.match?(/\A#{Regexp.escape(fence_marker[0])}{#{fence_marker.length},}\s*\z/)
    close_fence = has_closing ? lines.last : fence_marker
    body = has_closing ? lines[1..-2] : lines[1..]
    return [ Block.new(type: :code, content: content) ] if body.empty?

    pack_code_lines(body, open_fence, close_fence)
  end

  def pack_code_lines(body, open_fence, close_fence)
    chunks = []
    current_lines = []

    body.each do |line|
      candidate_lines = current_lines + [ line ]
      if !current_lines.empty? && wrap_fence(candidate_lines, open_fence, close_fence).length > @size
        chunks << Block.new(type: :code, content: wrap_fence(current_lines, open_fence, close_fence))
        current_lines = [ line ]
      else
        current_lines = candidate_lines
      end
    end

    chunks << Block.new(type: :code, content: wrap_fence(current_lines, open_fence, close_fence)) unless current_lines.empty?
    chunks
  end

  def wrap_fence(lines, open_fence, close_fence)
    [ open_fence, *lines, close_fence ].join(LINE_SEPARATOR)
  end

  def split_paragraph(content)
    sentences = content.split(SENTENCE_BOUNDARY).flat_map { |sentence| wrap(sentence) }
    merge_strings(sentences, separator: SENTENCE_SEPARATOR).map { |piece| Block.new(type: :paragraph, content: piece) }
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

      if last && fits?(last, block.content, BLOCK_SEPARATOR) && !would_orphan_heading?(last, block, next_block)
        chunks[-1] = "#{last}#{BLOCK_SEPARATOR}#{block.content}"
      else
        chunks << block.content
      end
    end

    chunks
  end

  def would_orphan_heading?(current_chunk, block, next_block)
    return false unless block.heading? && next_block

    combined_with_heading = "#{current_chunk}#{BLOCK_SEPARATOR}#{block.content}"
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
