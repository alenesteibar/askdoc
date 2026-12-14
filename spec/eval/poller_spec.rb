# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("eval/harness/poller").to_s

RSpec.describe Poller do
  subject(:poller) { described_class.new(interval: 0, max_retries: 2) }

  describe "#poll" do
    context "when the block returns a value" do
      let(:value) { "done" }

      it "returns that value" do
        expect(poller.poll { value }).to eq(value)
      end
    end

    context "when the block never returns a value" do
      let(:expected_message) { "Timed out waiting for answer" }

      it "raises Poller::TimeoutError" do
        expect { poller.poll(description: "answer") { nil } }
          .to raise_error(described_class::TimeoutError, /#{expected_message}/)
      end
    end
  end
end
