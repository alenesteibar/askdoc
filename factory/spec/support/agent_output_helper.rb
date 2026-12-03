# frozen_string_literal: true

# Builds a subagent response: markdown analysis first, the ```json block last.
module AgentOutputHelper
  def agent_output(output, analysis: "## Analysis\nChecked the code.")
    "#{analysis}\n\n#{json_block(output)}\n"
  end

  def json_block(output)
    "```json\n#{JSON.pretty_generate(output)}\n```"
  end
end

RSpec.configure { |config| config.include AgentOutputHelper }
