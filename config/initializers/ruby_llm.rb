# frozen_string_literal: true

RubyLLM.configure do |config|
  config.anthropic_api_key = ENV["ANTHROPIC_API_KEY"]
  config.openai_api_key = ENV["OPENAI_API_KEY"]

  config.default_model = "claude-haiku-4-5"
  config.default_embedding_model = "text-embedding-3-small"
end

ActiveSupport::Notifications.subscribe("chat.ruby_llm") do |event|
  payload = event.payload
  tokens = payload[:tokens]
  Rails.logger.info(
    "[RubyLLM] chat model=#{payload[:model]} input_tokens=#{tokens&.input} output_tokens=#{tokens&.output}"
  )
end

ActiveSupport::Notifications.subscribe("embedding.ruby_llm") do |event|
  payload = event.payload
  Rails.logger.info(
    "[RubyLLM] embed model=#{payload[:model]} input_tokens=#{payload[:tokens]&.input}"
  )
end
