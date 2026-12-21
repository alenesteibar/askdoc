# frozen_string_literal: true

require "rails_helper"

RSpec.describe ConversationGrouper do
  describe "#call" do
    subject(:grouped) { described_class.new(conversations, now: reference_time).call }

    let(:reference_time) { Time.zone.local(2026, 6, 15, 14, 0, 0) }
    let(:today_conv) { build(:conversation, updated_at: reference_time - 2.hours) }
    let(:yesterday_conv) { build(:conversation, updated_at: reference_time - 1.day) }
    let(:week_conv) { build(:conversation, updated_at: reference_time - 4.days) }
    let(:month_conv) { build(:conversation, updated_at: reference_time - 18.days) }
    let(:older_conv) { build(:conversation, updated_at: reference_time - 45.days) }
    let(:conversations) { [ today_conv, yesterday_conv, week_conv, month_conv, older_conv ] }

    it "groups conversations by relative date buckets in chronological order" do
      expect(grouped).to eq([
        [ "Today", [ today_conv ] ],
        [ "Yesterday", [ yesterday_conv ] ],
        [ "Previous 7 days", [ week_conv ] ],
        [ "Previous 30 days", [ month_conv ] ],
        [ "Older", [ older_conv ] ]
      ])
    end

    context "when some date buckets are empty" do
      let(:conversations) { [ today_conv, older_conv ] }

      it "omits empty buckets" do
        expect(grouped).to eq([
          [ "Today", [ today_conv ] ],
          [ "Older", [ older_conv ] ]
        ])
      end
    end

    context "when updated_at is nil" do
      let(:fallback_conv) { build(:conversation, updated_at: nil, created_at: reference_time - 1.hour) }
      let(:undated_conv) { build(:conversation, updated_at: nil, created_at: nil) }
      let(:conversations) { [ fallback_conv, undated_conv ] }

      it "falls back to created_at and places undated conversations in Older" do
        expect(grouped).to eq([
          [ "Today", [ fallback_conv ] ],
          [ "Older", [ undated_conv ] ]
        ])
      end
    end
  end
end
