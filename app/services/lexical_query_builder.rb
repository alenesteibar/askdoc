# frozen_string_literal: true

# Turns a natural-language question into an OR-joined to_tsquery string.
class LexicalQueryBuilder
  TOKEN_PATTERN = /[[:alnum:]]+(?:-[[:alnum:]]+)*/
  OR_OPERATOR = " | "
  PHRASE_OPERATOR = " <-> "
  STOPWORDS = %w[
    a an and are as at be by d do does for from how i in is it ll m of on or re s t that the this to ve was what when where which who why with
    al como cómo con cual cuál cuales cuáles cuando cuándo de del donde dónde e el ella ellos en es esta este esto la las lo los me mi o para por que qué quien quién se si su sus u un una y
  ].to_set.freeze

  def initialize(question)
    @question = question
  end

  def call
    return if terms.empty?

    terms.join(OR_OPERATOR)
  end

  private

  def terms
    @terms ||= raw_tokens.reject { |token| stopword_only?(token) }.map { |token| format_term(token) }.uniq
  end

  def raw_tokens
    @question.to_s.downcase.scan(TOKEN_PATTERN)
  end

  def stopword_only?(token)
    token.split("-").all? { |part| STOPWORDS.include?(part) }
  end

  def format_term(token)
    token.include?("-") ? token.split("-").join(PHRASE_OPERATOR) : token
  end
end
