# frozen_string_literal: true

RubyLLM.configure do |config|
  config.use_new_acts_as = true

  config.anthropic_api_key = ENV["ANTHROPIC_API_KEY"]
  config.openai_api_key = ENV["OPENAI_API_KEY"]

  config.default_model = "claude-sonnet-4-6"
  config.default_embedding_model = "text-embedding-3-small"
end
