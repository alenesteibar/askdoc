# frozen_string_literal: true

class QuestionAnswerer
  ANSWER_TEMPERATURE = 0.1
  ANSWER_UNAVAILABLE = "I could not find an answer in your documents."
  HISTORY_ASSISTANT_MAX_LENGTH = 300
  LANGUAGE_INSTRUCTION = "Write your whole reply in the language of the question above, even when the excerpts are in another language. " \
    "This includes a reply saying you could not find an answer. " \
    "Only use another language if the question explicitly asks for one. " \
    "If the question is too short or ambiguous to tell, use the language of the previous conversation, then of the excerpts."
  INHERITED_LANGUAGE_INSTRUCTION = "Answer in the same language as the user's previous message: \"%{message}\", " \
    "unless the question is clearly in or explicitly asks for another language. " \
    "This includes the reply when you cannot find an answer: write it in that language, not in English, unless that language is English."
  LANGUAGE_REFERENCE_MAX_LENGTH = 200
  SHORT_TEXT_MAX_WORDS = 3
  SYSTEM_PROMPT = <<~PROMPT.freeze
    You are a precise assistant that answers questions exclusively from the
    provided document excerpts. Follow these rules without exception:

    1. Base every statement solely on the excerpts below. Never use outside
      knowledge, make inferences beyond what is written, or fill gaps with
      assumptions.
    2. Cite sources using their bracket number, e.g. [1] or [2][3].
      Cite once per paragraph or list when consecutive sentences or items come
      from the same excerpt, rather than repeating the same number after every
      sentence. Add a new citation whenever the source changes.
    3. Write the answer in the user's language, chosen in this order:
      (a) the language the user explicitly asks for in the question,
      (b) the language of the question,
      (c) the language of the previous conversation, when the question is too
      short or ambiguous to tell,
      (d) the language of the excerpts, when all of the above are unclear.
    4. If the excerpts do not contain enough information to answer the question,
      reply with one short sentence in the user's language saying you could not
      find an answer in the user's documents. Write nothing else and do not cite
      any excerpt.
    5. Match the tone and certainty of the source exactly — don't add hedging,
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
    [ "Context:\n#{build_context}", "Question: #{@question}", language_instruction ].join("\n\n")
  end

  def language_instruction
    return LANGUAGE_INSTRUCTION unless short_text?(@question)

    reference = language_reference_message
    return LANGUAGE_INSTRUCTION unless reference

    format(INHERITED_LANGUAGE_INSTRUCTION, message: quoted_reference(reference))
  end

  # Last user message long enough to carry a language cue.
  def language_reference_message
    @previous_messages.reverse.find { |m| m.role == "user" && !short_text?(history_content(m)) }
  end

  def quoted_reference(message)
    content = history_content(message)
    return content unless content.length > LANGUAGE_REFERENCE_MAX_LENGTH

    "#{content[0, LANGUAGE_REFERENCE_MAX_LENGTH]}…"
  end

  def short_text?(text)
    text.to_s.split.size <= SHORT_TEXT_MAX_WORDS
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
      .tap { |chat| add_history(chat) }
  end

  def add_history(chat)
    history_messages.each do |message|
      chat.add_message(role: message.role.to_sym, content: history_content(message))
    end
  end

  # Anthropic needs the first turn to be a user turn and rejects empty content.
  def history_messages
    @previous_messages
      .drop_while { |message| message.role != "user" }
      .reject { |message| history_content(message).blank? }
  end

  def empty_result
    { content: ANSWER_UNAVAILABLE, chunks: [] }
  end
end
