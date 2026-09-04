# frozen_string_literal: true

class QuestionAnswerer
  ANSWER_TEMPERATURE = 0.1
  ANSWER_UNAVAILABLE = "I could not find an answer in your documents."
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

  def initialize(chunks, question)
    @chunks = chunks
    @question = question
  end

  def call
    return empty_result if @chunks.empty?

    { content: generate, chunks: @chunks }
  end

  def stream(&block)
    return empty_result if @chunks.empty?

    { content: generate_streaming(&block), chunks: @chunks }
  end

  private

  def build_context
    @chunks.each_with_index.map { |chunk, i| "[#{i + 1}] #{chunk.content}" }.join("\n\n")
  end

  def build_prompt
    "Context:\n#{build_context}\n\nQuestion: #{@question}"
  end

  def generate
    RubyLLM.chat
      .with_instructions(SYSTEM_PROMPT)
      .with_temperature(ANSWER_TEMPERATURE)
      .ask(build_prompt)
      .content
  end

  def generate_streaming(&block)
    content = +""
    RubyLLM.chat
      .with_instructions(SYSTEM_PROMPT)
      .with_temperature(ANSWER_TEMPERATURE)
      .ask(build_prompt) { |chunk| content << chunk.content; block.call(chunk.content) }
    content
  end

  def empty_result
    { content: ANSWER_UNAVAILABLE, chunks: [] }
  end
end
