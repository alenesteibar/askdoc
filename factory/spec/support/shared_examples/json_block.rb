# frozen_string_literal: true

# Shared by every validator. Expects `result` and a valid `output` hash to be defined.
RSpec.shared_examples "an output read from its last JSON block" do
  context "when the analysis is followed by the JSON block" do
    let(:text) { agent_output(output) }

    it "is valid" do
      expect(result).to be_valid
    end
  end

  context "when the output has uniform leading indentation" do
    let(:text) { agent_output(output).gsub(/^/, "  ") }

    it "is valid" do
      expect(result).to be_valid
    end
  end

  context "when an earlier JSON block is followed by the final one" do
    let(:text) { agent_output(output, analysis: "Example:\n#{json_block({ merge: true })}") }

    it "reads only the last block" do
      expect(result).to be_valid
    end
  end

  context "given YAML frontmatter without a JSON block" do
    let(:text) { "---\nstatus: PROCEED\nverdict: APPROVED\nresult: PASS\n---\n## Analysis" }
    let(:expected_error) { "output must end with a ```json block" }

    it_behaves_like "an invalid output"
  end

  context "when there is text after the JSON block" do
    let(:text) { "#{agent_output(output)}\nLet me know if you need anything else." }
    let(:expected_error) { "the ```json block must be the last thing in the output" }

    it_behaves_like "an invalid output"
  end

  context "when the JSON block is not valid JSON" do
    let(:text) { "## Analysis\n\n```json\n{\"status\": \n```" }
    let(:expected_error) { "unparseable JSON block" }

    it_behaves_like "an invalid output"
  end

  context "when the JSON block is an array" do
    let(:text) { agent_output([]) }
    let(:expected_error) { "output must be an object" }

    it_behaves_like "an invalid output"
  end

  context "when the JSON block has an unknown key" do
    let(:text) { agent_output(output.merge(merge: true)) }
    let(:expected_error) { "output has unknown keys: merge" }

    it_behaves_like "an invalid output"
  end
end
