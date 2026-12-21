# frozen_string_literal: true

require "rails_helper"

RSpec.describe DocumentsHelper, type: :helper do
  describe "#format_key_point" do
    subject(:formatted) { helper.format_key_point(point) }

    context "when the point starts with a short label followed by a colon" do
      let(:point) { "Current occupants: Alice and Bob." }
      let(:expected_html) { "<strong>Current occupants:</strong> Alice and Bob." }

      it "wraps the label in a strong tag" do
        expect(formatted).to eq(expected_html)
      end
    end

    context "when the point has no label prefix" do
      let(:point) { "Plain key point without a colon." }

      it "returns the plain text unchanged" do
        expect(formatted).to eq(point)
      end
    end

    context "when the colon appears inside a time without a trailing space" do
      let(:point) { "Flight departs at 12:30 from terminal 1." }

      it "does not wrap text before the colon" do
        expect(formatted).to eq(point)
      end
    end

    context "when the colon appears in a second sentence" do
      let(:point) { "First sentence. Note: second sentence." }

      it "does not wrap across sentence boundaries" do
        expect(formatted).to eq(point)
      end
    end

    context "when the point contains HTML characters" do
      let(:point) { "<b>Label</b>: <script>alert(1)</script>" }
      let(:expected_html) { "<strong>&lt;b&gt;Label&lt;/b&gt;:</strong> &lt;script&gt;alert(1)&lt;/script&gt;" }

      it "escapes HTML in both label and body" do
        expect(formatted).to eq(expected_html)
      end
    end
  end
end
