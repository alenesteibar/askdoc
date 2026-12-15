# frozen_string_literal: true

require "rails_helper"

RSpec.describe FragmentBroadcaster do
  subject(:broadcaster) { described_class.new(stream_name, interval: interval, clock: clock) }

  let(:stream_name) { "conversation_42" }
  let(:interval) { 0.1 }
  let(:clock) { double(:clock) }
  let(:times) { [ 0.0 ] }
  let(:first_fragment) { "Hello" }
  let(:second_fragment) { " world" }

  before { allow(clock).to receive(:call).and_return(*times) }

  describe "#push" do
    context "when it is the first fragment" do
      let(:expected_snapshot) { { type: "fragment", seq: 1, content: "Hello" } }

      it "broadcasts it immediately" do
        expect { broadcaster.push(first_fragment) }.to have_broadcasted_to(stream_name).with(expected_snapshot)
      end
    end

    context "when the fragment is whitespace only" do
      let(:first_fragment) { " " }
      let(:expected_snapshot) { { type: "fragment", seq: 1, content: " " } }

      it "broadcasts it" do
        expect { broadcaster.push(first_fragment) }.to have_broadcasted_to(stream_name).with(expected_snapshot)
      end
    end

    context "when the fragment is nil" do
      it "does not broadcast" do
        expect { broadcaster.push(nil) }.not_to have_broadcasted_to(stream_name)
      end
    end

    context "when the fragment is empty" do
      it "does not broadcast" do
        expect { broadcaster.push("") }.not_to have_broadcasted_to(stream_name)
      end
    end

    context "when the next fragment arrives within the interval" do
      let(:times) { [ 0.0, 0.05 ] }

      before { broadcaster.push(first_fragment) }

      it "does not broadcast it" do
        expect { broadcaster.push(second_fragment) }.not_to have_broadcasted_to(stream_name)
      end
    end

    context "when the next fragment arrives once the interval has elapsed" do
      let(:times) { [ 0.0, 0.1 ] }
      let(:expected_snapshot) { { type: "fragment", seq: 2, content: "Hello world" } }

      before { broadcaster.push(first_fragment) }

      it "broadcasts the accumulated content with the next seq" do
        expect { broadcaster.push(second_fragment) }.to have_broadcasted_to(stream_name).with(expected_snapshot)
      end
    end
  end

  describe "#flush" do
    context "when a fragment was held back by the interval" do
      let(:times) { [ 0.0, 0.05, 0.06 ] }
      let(:expected_snapshot) { { type: "fragment", seq: 2, content: "Hello world" } }

      before do
        broadcaster.push(first_fragment)
        broadcaster.push(second_fragment)
      end

      it "broadcasts the accumulated content with the next seq" do
        expect { broadcaster.flush }.to have_broadcasted_to(stream_name).with(expected_snapshot)
      end

      it "does not broadcast again on a second flush" do
        broadcaster.flush
        expect { broadcaster.flush }.not_to have_broadcasted_to(stream_name)
      end
    end

    context "when every fragment was already broadcast" do
      before { broadcaster.push(first_fragment) }

      it "does not broadcast" do
        expect { broadcaster.flush }.not_to have_broadcasted_to(stream_name)
      end
    end

    context "when no fragment was pushed" do
      it "does not broadcast" do
        expect { broadcaster.flush }.not_to have_broadcasted_to(stream_name)
      end
    end
  end
end
