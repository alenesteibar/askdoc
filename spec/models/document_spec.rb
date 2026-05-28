# frozen_string_literal: true

require "rails_helper"

RSpec.describe Document, type: :model do
  subject(:document) { build(:document) }

  it { is_expected.to be_valid }

  describe "#title" do
    subject(:document) { build(:document, title: title) }

    let(:title) { "My Document" }

    context "when absent" do
      let(:title) { nil }
      let(:expected_error) { "can't be blank" }

      it "includes a blank error" do
        document.valid?
        expect(document.errors[:title]).to include(expected_error)
      end
    end
  end

  describe "#status" do
    subject(:document) { build(:document, status: status) }

    let(:status) { "pending" }

    context "when absent" do
      let(:status) { nil }
      let(:expected_error) { "can't be blank" }

      it "includes a blank error" do
        document.valid?
        expect(document.errors[:status]).to include(expected_error)
      end
    end

    context "when set to an invalid value" do
      it "raises an ArgumentError" do
        expect { document.status = "unknown" }.to raise_error(ArgumentError)
      end
    end

    %w[pending processing processed failed].each do |value|
      context "when set to #{value}" do
        let(:status) { value }

        it { is_expected.to be_valid }
      end
    end
  end

  describe "#user" do
    context "when absent" do
      subject(:document) { build(:document, user: nil) }

      let(:expected_error) { "must exist" }

      it "includes a blank error" do
        document.valid?
        expect(document.errors[:user]).to include(expected_error)
      end
    end
  end
end
