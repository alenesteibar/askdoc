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
end
