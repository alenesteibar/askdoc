# frozen_string_literal: true

require "rails_helper"

RSpec.describe User, type: :model do
  subject(:user) { build(:user) }

  it { is_expected.to be_valid }

  describe "#name" do
    subject(:user) { build(:user, name: name) }

    context "when absent" do
      let(:name) { nil }
      let(:expected_error) { "can't be blank" }

      it "includes a blank error" do
        user.valid?
        expect(user.errors[:name]).to include(expected_error)
      end
    end

    context "when longer than 100 characters" do
      let(:name) { "a" * 101 }
      let(:expected_error) { "is too long (maximum is 100 characters)" }

      it "includes a length error" do
        user.valid?
        expect(user.errors[:name]).to include(expected_error)
      end
    end
  end

  describe "#email" do
    subject(:user) { build(:user, email: email) }

    context "when absent" do
      let(:email) { nil }
      let(:expected_error) { "can't be blank" }

      it "includes a blank error" do
        user.valid?
        expect(user.errors[:email]).to include(expected_error)
      end
    end

    context "when format is invalid" do
      let(:email) { "not-an-email" }
      let(:expected_error) { "is invalid" }

      it "includes a format error" do
        user.valid?
        expect(user.errors[:email]).to include(expected_error)
      end
    end

    context "when already taken" do
      let(:email) { "taken@example.com" }
      let(:expected_error) { "has already been taken" }
      before { create(:user, email: email) }

      it "includes a uniqueness error" do
        user.valid?
        expect(user.errors[:email]).to include(expected_error)
      end
    end

    context "when taken by another user with different casing" do
      let(:email) { "TAKEN@EXAMPLE.COM" }
      before { create(:user, email: email.downcase) }

      it { is_expected.not_to be_valid }
    end

    context "when longer than 255 characters" do
      let(:email) { "#{"a" * 244}@example.com" }
      let(:expected_error) { "is too long (maximum is 255 characters)" }

      it "includes a length error" do
        user.valid?
        expect(user.errors[:email]).to include(expected_error)
      end
    end

    context "when saved with mixed-case email" do
      let(:email) { "User@Example.COM" }
      let(:expected_email) { "user@example.com" }

      it "stores the email downcased" do
        user.save!
        expect(user.reload.email).to eq(expected_email)
      end
    end
  end

  describe "#password" do
    subject(:user) { build(:user, password: password) }

    let(:password) { "validpassword123" }

    context "when absent on create" do
      let(:password) { nil }
      let(:expected_error) { "can't be blank" }

      it "includes a blank error" do
        user.valid?
        expect(user.errors[:password]).to include(expected_error)
      end
    end

    context "when shorter than 12 characters" do
      let(:password) { "short1234" }
      let(:expected_error) { "is too short (minimum is 12 characters)" }

      it "includes a length error" do
        user.valid?
        expect(user.errors[:password]).to include(expected_error)
      end
    end

    describe "#password_digest" do
      it "differs from the plain-text password after save" do
        user.save!
        expect(user.password_digest).not_to eq(user.password)
      end
    end

    describe "#authenticate" do
      before { user.save! }

      context "given the correct password" do
        it { expect(user.authenticate(password)).to eq(user) }
      end

      context "given a wrong password" do
        let(:wrong_password) { "wrongpassword" }

        it { expect(user.authenticate(wrong_password)).to be_falsey }
      end
    end
  end
end
