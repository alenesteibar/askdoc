require "rails_helper"

RSpec.describe User, type: :model do
  subject(:user) { build(:user) }

  it "is valid with valid attributes" do
    expect(user).to be_valid
  end

  describe "name" do
    it "is required" do
      user.name = nil
      expect(user).not_to be_valid
      expect(user.errors[:name]).to include("can't be blank")
    end

    it "cannot exceed 100 characters" do
      user.name = "a" * 101
      expect(user).not_to be_valid
      expect(user.errors[:name]).to include("is too long (maximum is 100 characters)")
    end
  end

  describe "email" do
    it "is required" do
      user.email = nil
      expect(user).not_to be_valid
      expect(user.errors[:email]).to include("can't be blank")
    end

    it "must be a valid format" do
      user.email = "not-an-email"
      expect(user).not_to be_valid
      expect(user.errors[:email]).to include("is invalid")
    end

    it "must be unique" do
      create(:user, email: "taken@example.com")
      user.email = "taken@example.com"
      expect(user).not_to be_valid
      expect(user.errors[:email]).to include("has already been taken")
    end

    it "is case-insensitively unique" do
      create(:user, email: "taken@example.com")
      user.email = "TAKEN@EXAMPLE.COM"
      expect(user).not_to be_valid
    end

    it "cannot exceed 255 characters" do
      user.email = "#{"a" * 244}@example.com"
      expect(user).not_to be_valid
      expect(user.errors[:email]).to include("is too long (maximum is 255 characters)")
    end

    it "is saved downcased" do
      user.email = "User@Example.COM"
      user.save!
      expect(user.reload.email).to eq("user@example.com")
    end
  end

  describe "password" do
    it "is required on create" do
      user.password = nil
      expect(user).not_to be_valid
      expect(user.errors[:password]).to include("can't be blank")
    end

    it "must be at least 12 characters" do
      user.password = "short1234"
      expect(user).not_to be_valid
      expect(user.errors[:password]).to include("is too short (minimum is 12 characters)")
    end

    it "is stored as a digest" do
      user.save!
      expect(user.password_digest).not_to eq(user.password)
    end

    it "authenticates with the correct password" do
      user.save!
      expect(user.authenticate(user.password)).to eq(user)
    end

    it "does not authenticate with a wrong password" do
      user.save!
      expect(user.authenticate("wrongpassword")).to be_falsey
    end
  end
end
