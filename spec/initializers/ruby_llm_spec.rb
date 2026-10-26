# frozen_string_literal: true

require "rails_helper"

RSpec.describe "ruby_llm initializer" do
  let(:tokens) { RubyLLM::Tokens.new(input: 12, output: 5) }

  describe "chat.ruby_llm subscriber" do
    it "logs input and output token counts from payload[:tokens]" do
      expect(Rails.logger).to receive(:info).with(
        "[RubyLLM] chat model=test-model input_tokens=12 output_tokens=5"
      )
      ActiveSupport::Notifications.instrument("chat.ruby_llm", model: "test-model", tokens: tokens)
    end
  end

  describe "embedding.ruby_llm subscriber" do
    it "logs input token count from payload[:tokens]" do
      expect(Rails.logger).to receive(:info).with(
        "[RubyLLM] embed model=test-embed input_tokens=12"
      )
      ActiveSupport::Notifications.instrument("embedding.ruby_llm", model: "test-embed", tokens: tokens)
    end
  end
end
