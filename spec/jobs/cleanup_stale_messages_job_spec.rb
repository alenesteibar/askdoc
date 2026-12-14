# frozen_string_literal: true

require "rails_helper"

RSpec.describe CleanupStaleMessagesJob, type: :job do
  describe "#perform" do
    subject(:perform) { described_class.new.perform }

    let(:conversation) { create(:conversation) }
    let(:threshold) { described_class::STALE_THRESHOLD_MINUTES }
    let(:expected_failed_status) { "failed" }

    context "when a pending message has been stale longer than the threshold" do
      let(:expected_failure_reason) { "timeout" }
      let!(:stale_message) do
        create(:message, :pending, conversation: conversation).tap do |m|
          m.update_columns(updated_at: (threshold + 1).minutes.ago)
        end
      end

      it "marks the message as failed" do
        expect { perform }.to change { stale_message.reload.status }.to(expected_failed_status)
      end

      it "sets failure_reason to timeout" do
        perform
        expect(stale_message.reload.failure_reason).to eq(expected_failure_reason)
      end

      it "sets updated_at to approximately the current time" do
        perform
        expect(stale_message.reload.updated_at).to be_within(5.seconds).of(Time.current)
      end

      it "broadcasts a failed event on the conversation channel" do
        expect { perform }
          .to have_broadcasted_to("conversation_#{conversation.id}").with(type: expected_failed_status)
      end
    end

    context "when a streaming message has been stale longer than the threshold" do
      let(:expected_failure_reason) { "timeout" }
      let!(:stale_message) do
        create(:message, :streaming, conversation: conversation).tap do |m|
          m.update_columns(updated_at: (threshold + 1).minutes.ago)
        end
      end

      it "marks the message as failed" do
        expect { perform }.to change { stale_message.reload.status }.to(expected_failed_status)
      end

      it "sets failure_reason to timeout" do
        perform
        expect(stale_message.reload.failure_reason).to eq(expected_failure_reason)
      end

      it "broadcasts a failed event on the conversation channel" do
        expect { perform }
          .to have_broadcasted_to("conversation_#{conversation.id}").with(type: expected_failed_status)
      end
    end

    context "when a pending message was updated within the threshold" do
      let!(:fresh_message) do
        create(:message, :pending, conversation: conversation).tap do |m|
          m.update_columns(updated_at: (threshold - 1).minutes.ago)
        end
      end

      it "does not change the status" do
        expect { perform }.not_to change { fresh_message.reload.status }
      end

      it "does not broadcast on the conversation channel" do
        expect { perform }
          .not_to have_broadcasted_to("conversation_#{conversation.id}")
      end
    end

    context "when a complete message is older than the threshold" do
      let!(:old_message) do
        create(:message, :complete, conversation: conversation).tap do |m|
          m.update_columns(updated_at: (threshold + 60).minutes.ago)
        end
      end

      it "does not change the status" do
        expect { perform }.not_to change { old_message.reload.status }
      end
    end

    context "when a failed message is older than the threshold" do
      let!(:old_message) do
        create(:message, :failed, conversation: conversation).tap do |m|
          m.update_columns(updated_at: (threshold + 60).minutes.ago)
        end
      end

      it "does not change the status" do
        expect { perform }.not_to change { old_message.reload.status }
      end
    end

    context "when multiple stale messages exist across different conversations" do
      let(:other_conversation) { create(:conversation) }
      let!(:msg1) do
        create(:message, :pending, conversation: conversation).tap do |m|
          m.update_columns(updated_at: (threshold + 5).minutes.ago)
        end
      end
      let!(:msg2) do
        create(:message, :streaming, conversation: other_conversation).tap do |m|
          m.update_columns(updated_at: (threshold + 5).minutes.ago)
        end
      end

      it "marks all stale messages as failed" do
        perform
        expect(msg1.reload.status).to eq(expected_failed_status)
        expect(msg2.reload.status).to eq(expected_failed_status)
      end

      it "broadcasts on each conversation channel" do
        expect { perform }
          .to have_broadcasted_to("conversation_#{conversation.id}").with(type: expected_failed_status)
          .and have_broadcasted_to("conversation_#{other_conversation.id}").with(type: expected_failed_status)
      end
    end

    context "when there are no stale messages" do
      it "does not raise" do
        expect { perform }.not_to raise_error
      end
    end
  end

  describe "retries" do
    subject(:perform_now) { job.perform_now }

    let(:job) { described_class.new }
    let(:standard_error_key) { "[StandardError]" }
    let(:last_standard_error_attempt) { 2 }
    let(:expected_error_message) { "database down" }

    before { allow(Message).to receive(:where).and_raise(StandardError, expected_error_message) }

    it "enqueues a retry of the job" do
      expect { perform_now }.to have_enqueued_job(described_class)
    end

    context "when it is the last attempt" do
      before { job.exception_executions = { standard_error_key => last_standard_error_attempt } }

      it "re-raises the error" do
        expect { perform_now }.to raise_error(StandardError, expected_error_message)
      end
    end
  end
end
