# frozen_string_literal: true

require "rails_helper"

RSpec.describe SidebarHelper, type: :helper do
  describe "#grouped_conversations" do
    subject(:grouped) { helper.grouped_conversations(conversations, now: reference_time) }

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

  describe "#user_initials" do
    subject(:initials) { helper.user_initials(user) }

    let(:user) { build(:user, name: name, email: "alen@askdoc.app") }

    context "when the user has first and last name" do
      let(:name) { "Alen Esteibar" }

      it "returns the first and last initials" do
        expect(initials).to eq("AE")
      end
    end

    context "when the user has a single-word name" do
      let(:name) { "Alen" }

      it "returns the first two characters" do
        expect(initials).to eq("AL")
      end
    end

    context "when the user name is blank" do
      let(:name) { "   " }

      it "falls back to the first character of the email" do
        expect(initials).to eq("A")
      end
    end
  end

  describe "#documents_nav_active?" do
    subject(:active?) { helper.documents_nav_active? }

    before do
      allow(helper).to receive(:controller_name).and_return(current_controller)
    end

    context "when on the documents controller" do
      let(:current_controller) { "documents" }

      it "returns true" do
        expect(active?).to be(true)
      end
    end

    context "when on another controller" do
      let(:current_controller) { "conversations" }

      it "returns false" do
        expect(active?).to be(false)
      end
    end
  end
end
