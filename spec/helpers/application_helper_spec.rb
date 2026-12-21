# frozen_string_literal: true

require "rails_helper"

RSpec.describe ApplicationHelper, type: :helper do
  describe "#render_markdown" do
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
        expect(helper.render_markdown(markdown)).to include("<h2>Pricing Summary</h2>")
      end

      it "renders lists" do
        expect(helper.render_markdown(markdown)).to include("<ul>", "<li>First item</li>", "<li>Second item</li>")
      end

      it "renders multi-column tables" do
        html = helper.render_markdown(markdown)
        expect(html).to include("<table>", "<thead>", "<th>Plan</th>", "<th>Price</th>", "<td>Starter</td>", "<td>$49</td>")
      end
    end
  end

  describe "#render_inline_markdown" do
    subject(:rendered) { helper.render_inline_markdown(text) }

    context "when the text contains bold and italic markdown" do
      let(:text) { "**Current occupants:** Alice and *Bob*." }
      let(:expected_html) { "<strong>Current occupants:</strong> Alice and <em>Bob</em>." }

      it "renders inline tags without wrapping paragraphs" do
        expect(rendered).to eq(expected_html)
      end
    end

    context "when the text contains block elements or unsafe HTML" do
      let(:text) { "<script>alert(1)</script>## Heading **bold**" }
      let(:expected_html) { "Heading <strong>bold</strong>" }

      it "strips unsafe and block-level tags" do
        expect(rendered).not_to include("<script>", "<h2>", "<p>")
        expect(rendered).to include("<strong>bold</strong>")
      end
    end

    context "when the text is plain text" do
      let(:text) { "Plain key point." }

      it "returns the plain text unchanged" do
        expect(rendered).to eq(text)
      end
    end
  end
end
