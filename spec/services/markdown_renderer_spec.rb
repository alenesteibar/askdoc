# frozen_string_literal: true

require "rails_helper"

RSpec.describe MarkdownRenderer do
  describe "#call" do
    subject(:rendered) { described_class.new.call(markdown) }

    context "when rendering headings, lists, and multi-column tables" do
      let(:markdown) do
        <<~MD
          ## Pricing Summary

          - First item
          - Second item

          | Plan | Users | Price |
          | --- | --- | --- |
          | Starter | 5 | $10 |
          | Pro | 25 | $49 |
        MD
      end

      it "renders headings" do
        expect(rendered).to include("<h2>Pricing Summary</h2>")
      end

      it "renders lists" do
        expect(rendered).to include("<ul>", "<li>First item</li>", "<li>Second item</li>")
      end

      it "renders multi-column tables" do
        expect(rendered).to include("<table>", "<thead>", "<th>Plan</th>", "<th>Price</th>", "<td>Starter</td>", "<td>$49</td>")
      end

      it "returns an html_safe string" do
        expect(rendered).to be_html_safe
      end
    end

    context "when the text contains a script tag" do
      let(:markdown) { "Hello <script>alert(1)</script>" }

      it "strips the script tag" do
        expect(rendered).not_to include("<script")
      end
    end

    context "when the text contains a javascript link" do
      let(:markdown) { "[click](javascript:alert(1))" }

      it "does not create a link" do
        expect(rendered).not_to include("href")
      end
    end

    context "when the text is nil" do
      let(:markdown) { nil }

      it { is_expected.to eq("") }
    end
  end
end
