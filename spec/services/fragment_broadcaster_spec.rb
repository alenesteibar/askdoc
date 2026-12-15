# frozen_string_literal: true

require "rails_helper"

RSpec.describe FragmentBroadcaster do
  subject(:broadcaster) { described_class.new(stream_name, interval: interval, clock: clock) }

  let(:stream_name) { "conversation_42" }
  let(:interval) { 0.1 }
  let(:current_time) { [ 0.0 ] }
  let(:clock) { -> { current_time.first } }

  describe "#push" do
    context "when receiving the first fragment" do
      let(:first_fragment) { "Hello" }

      it "broadcasts immediately with seq 1 and the accumulated content" do
        expect { broadcaster.push(first_fragment) }
          .to have_broadcasted_to(stream_name).with(type: "fragment", seq: 1, content: first_fragment)
      end
    end

    context "when receiving whitespace-only fragments" do
      let(:whitespace_fragment) { " " }

      it "preserves and broadcasts whitespace tokens" do
        expect { broadcaster.push(whitespace_fragment) }
          .to have_broadcasted_to(stream_name).with(type: "fragment", seq: 1, content: whitespace_fragment)
      end
    end

    context "when receiving nil or empty fragments" do
      it "does not broadcast" do
        expect {
          broadcaster.push(nil)
          broadcaster.push("")
        }.not_to have_broadcasted_to(stream_name)
      end
    end

    context "when fragments arrive within the throttle interval" do
      it "throttles subsequent broadcasts until the interval elapses" do
        expect {
          broadcaster.push("Hello")
          current_time[0] = 0.04
          broadcaster.push(" world")
          current_time[0] = 0.09
          broadcaster.push("!")
        }.to have_broadcasted_to(stream_name).exactly(:once)
          .with(type: "fragment", seq: 1, content: "Hello")
      end
    end

    context "when fragments arrive across multiple throttle intervals" do
      it "broadcasts accumulated snapshots with monotonically increasing seq values" do
        expect {
          broadcaster.push("Hello")
          current_time[0] = 0.05
          broadcaster.push(" world")
          current_time[0] = 0.10
          broadcaster.push("!")
          current_time[0] = 0.25
          broadcaster.push(" Done.")
        }.to have_broadcasted_to(stream_name).with(type: "fragment", seq: 1, content: "Hello")
          .and have_broadcasted_to(stream_name).with(type: "fragment", seq: 2, content: "Hello world!")
          .and have_broadcasted_to(stream_name).with(type: "fragment", seq: 3, content: "Hello world! Done.")
      end
    end
  end

  describe "#flush" do
    context "when unbroadcast fragments remain" do
      before do
        broadcaster.push("Hello")
        current_time[0] = 0.02
        broadcaster.push(" world")
      end

      it "broadcasts the remaining accumulated content with the next seq" do
        expect { broadcaster.flush }
          .to have_broadcasted_to(stream_name).exactly(:once)
          .with(type: "fragment", seq: 2, content: "Hello world")
      end

      it "does not broadcast again on a subsequent flush" do
        broadcaster.flush
        expect { broadcaster.flush }.not_to have_broadcasted_to(stream_name)
      end
    end

    context "when the last fragment was already broadcast" do
      before { broadcaster.push("Hello") }

      it "does not emit a duplicate broadcast" do
        expect { broadcaster.flush }.not_to have_broadcasted_to(stream_name)
      end
    end

    context "when no fragments were pushed" do
      it "does not broadcast" do
        expect { broadcaster.flush }.not_to have_broadcasted_to(stream_name)
      end
    end
  end
end
