# frozen_string_literal: true

# Turns a natural-language question into an OR-joined to_tsquery string.
class LexicalQueryBuilder
  TOKEN_PATTERN = /[[:alnum:]]+/
  OPERATOR = " | "
  STOPWORDS = %w[
    a an and are as at be by do does for from how in is it of on or that the this to was what when where which who why with
    al como cómo con cual cuál cuales cuáles cuando cuándo de del donde dónde el ella ellos en es esta este esto la las lo los me mi para por que qué quien quién se si su sus un una y
  ].to_set.freeze

  def initialize(question)
    @question = question
  end

  def call
    return if tokens.empty?

    tokens.join(OPERATOR)
  end

  private

  def tokens
    @tokens ||= @question.to_s.downcase.scan(TOKEN_PATTERN).reject { |token| STOPWORDS.include?(token) }.uniq
  end
end
