# frozen_string_literal: true

class QuestionAnswerer
  ANSWER_TEMPERATURE = 0.1
  ANSWER_UNAVAILABLE = "I could not find an answer in your documents."
  HISTORY_ASSISTANT_MAX_LENGTH = 300
  SYSTEM_PROMPT = <<~PROMPT.freeze
    You are a precise assistant that answers questions exclusively from the
    provided document excerpts. Follow these rules without exception:

    1. Base every statement solely on the excerpts below. Never use outside
      knowledge, make inferences beyond what is written, or fill gaps with
      assumptions.
    2. Cite the source of each claim using its bracket number, e.g. [1] or [2][3].
      Place citations immediately after the sentence they support.
    3. If the excerpts do not contain enough information to answer the question,
      respond with exactly this sentence and nothing else:
      I could not find an answer in your documents.
    4. Match the tone and certainty of the source exactly — don't add hedging,
      apologies, or filler that isn't there, and don't remove hedging that is.
      Be direct and concise.
  PROMPT

  def initialize(chunks, question, previous_messages: [])
    @chunks = chunks
    @question = question
    @previous_messages = previous_messages
  end

  def stream(&block)
    return empty_result if @chunks.empty?

    { content: generate_streaming(&block), chunks: @chunks }
  end

  private

  def build_context
    @chunks.each_with_index.map do |chunk, i|
      prefix = chunk.chunk_context.present? ? "#{chunk.chunk_context}\n" : ""
      "[#{i + 1}] #{prefix}#{chunk.content}"
    end.join("\n\n")
  end

  def build_prompt
    parts = [ "Context:\n#{build_context}" ]

    unless @previous_messages.empty?
      history = @previous_messages.map { |m| "#{m.role.capitalize}: #{history_content(m)}" }.join("\n\n")
      parts << "Previous conversation:\n#{history}"
    end

    parts << "Question: #{@question}"
    parts.join("\n\n")
  end

  def history_content(message)
    content = message.content.to_s
      .gsub(/\[\d+\]/, "")
      .gsub(/ ([.,;:!?])/, '\1')
      .squish

    truncate_history(content, message.role)
  end

  def truncate_history(content, role)
    return content unless role == "assistant" && content.length > HISTORY_ASSISTANT_MAX_LENGTH

    "#{content[0, HISTORY_ASSISTANT_MAX_LENGTH]}…"
  end

  def generate_streaming(&block)
    content = +""

    build_chat.ask(build_prompt) do |chunk|
      next unless chunk.content

      content << chunk.content
      block.call(chunk.content)
    end

    content
  end

  def build_chat
    RubyLLM.chat(model: LlmModels::ANSWER)
      .with_instructions(SYSTEM_PROMPT)
      .with_temperature(ANSWER_TEMPERATURE)
  end

  def empty_result
    { content: ANSWER_UNAVAILABLE, chunks: [] }
  end
end
