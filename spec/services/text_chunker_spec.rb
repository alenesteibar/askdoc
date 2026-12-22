# frozen_string_literal: true

require "rails_helper"

RSpec.describe TextChunker do
  subject(:chunks) { described_class.new(text, size: size).call }

  let(:chunk_texts) { chunks.map(&:content) }
  let(:size) { 80 }
  let(:text) { "Sample text." }

  describe "#call" do
    context "when input is blank" do
      context "when empty string" do
        let(:text) { "" }

        it { is_expected.to eq([]) }
      end

      context "when whitespace only" do
        let(:text) { "  \n\n  \t  " }

        it { is_expected.to eq([]) }
      end
    end

    context "when text fits in a single chunk" do
      let(:text) { "Short text." }

      it "returns one chunk" do
        expect(chunks.size).to eq(1)
      end

      it "preserves the text" do
        expect(chunks.first.content).to eq("Short text.")
      end

      it "leaves page_number nil when no page markers are present" do
        expect(chunks.first.page_number).to be_nil
      end
    end

    context "when size is respected" do
      let(:size) { 40 }
      let(:text) { "First sentence here. Second sentence here. Third sentence here." }

      it "produces no chunk larger than size" do
        expect(chunk_texts).to all(satisfy { |c| c.length <= size })
      end
    end

    context "when checking for mid-word cuts" do
      let(:size) { 20 }
      let(:text) { "alpha beta gamma delta epsilon zeta eta theta" }
      let(:original_tokens) { text.split }

      it "never cuts in the middle of a word" do
        chunk_texts.each do |chunk|
          chunk.split.each { |token| expect(original_tokens).to include(token) }
        end
      end
    end

    context "when a long paragraph requires sentence splitting" do
      let(:size) { 40 }
      let(:text) { "First sentence here. Second sentence here. Third sentence here." }

      it "produces multiple chunks" do
        expect(chunks.size).to be > 1
      end

      it "respects size for all chunks" do
        expect(chunk_texts).to all(satisfy { |c| c.length <= size })
      end
    end

    context "when a paragraph has no punctuation (wrap fallback)" do
      let(:size) { 20 }
      let(:text) { "alpha beta gamma delta epsilon zeta eta theta iota kappa" }
      let(:original_tokens) { text.split }

      it "respects size" do
        expect(chunk_texts).to all(satisfy { |c| c.length <= size })
      end

      it "never cuts in the middle of a word" do
        chunk_texts.each do |chunk|
          chunk.split.each { |token| expect(original_tokens).to include(token) }
        end
      end
    end

    context "when text uses single newlines between lines (PDF simulation)" do
      let(:size) { 50 }
      let(:text) do
        "Line one of the paragraph.\nLine two of the paragraph.\nLine three of the paragraph."
      end

      it "produces non-empty chunks" do
        expect(chunks).not_to be_empty
        expect(chunk_texts).to all(satisfy { |c| !c.strip.empty? })
      end

      it "respects size" do
        expect(chunk_texts).to all(satisfy { |c| c.length <= size })
      end
    end

    context "when merging stops at the size limit" do
      let(:size) { 25 }
      let(:p1) { "Para one." }
      let(:p2) { "Para two." }
      let(:p3) { "Para three." }
      # p1 (9) + "\n\n" (2) + p2 (9) = 20 ≤ 25 → merged
      # merged (20) + "\n\n" (2) + p3 (11) = 33 > 25 → new chunk
      let(:text) { "#{p1}\n\n#{p2}\n\n#{p3}" }
      let(:expected_merged) { "#{p1}\n\n#{p2}" }

      it "merges the two paragraphs that fit within size" do
        expect(chunks.first.content).to eq(expected_merged)
      end

      it "starts a new chunk for the paragraph that does not fit" do
        expect(chunks.last.content).to eq(p3)
      end
    end

    context "when called twice with the same input (determinism)" do
      let(:size) { 50 }
      let(:text) { "First sentence. Second sentence. Third sentence. Fourth sentence." }

      it "returns identical results on both calls" do
        chunker = described_class.new(text, size: size)
        expect(chunker.call).to eq(chunker.call)
      end
    end

    context "when checking that no content is lost" do
      let(:size) { 40 }
      let(:text) do
        "Short paragraph.\n\n" \
          "This is a longer paragraph that will require splitting at some point.\n\n" \
          "Final note."
      end

      it "contains every word from the original text in the same order" do
        expect(chunk_texts.join(" ").split).to eq(text.split)
      end
    end

    context "when handling Markdown headings" do
      let(:size) { 80 }
      let(:text) do
        "This first paragraph fills most of the chunk length comfortably.\n\n" \
          "## Section Two\n\n" \
          "Details about section two belong right under the heading."
      end

      it "does not leave a heading orphaned at the end of the previous chunk" do
        expect(chunks.first.content).not_to include("## Section Two")
        expect(chunks.last.content).to start_with("## Section Two\n\n")
      end
    end

    context "when handling a Markdown table that fits within size" do
      let(:size) { 120 }
      let(:table) do
        "| Name | Role | Team |\n" \
          "| --- | --- | --- |\n" \
          "| Alice | Engineer | Core |\n" \
          "| Bob | Designer | UX |"
      end
      let(:text) { "Intro text that takes up plenty of space before the table.\n\n#{table}" }

      it "keeps the table intact in its own chunk" do
        expect(chunks.last.content).to eq(table)
      end
    end

    context "when handling a Markdown table larger than size" do
      let(:size) { 95 }
      let(:header) { "| Item | Qty | Price |\n| --- | --- | --- |" }
      let(:text) do
        <<~MD
          #{header}
          | Apple | 10 | $5 |
          | Banana | 20 | $8 |
          | Cherry | 30 | $12 |
          | Date | 40 | $16 |
        MD
      end

      it "splits the table into multiple chunks" do
        expect(chunks.size).to be > 1
      end

      it "repeats the header and separator in every chunk" do
        expect(chunk_texts).to all(start_with("#{header}\n"))
      end

      it "respects size for all table chunks" do
        expect(chunk_texts).to all(satisfy { |c| c.length <= size })
      end

      it "preserves every table row across chunks" do
        expect(chunk_texts.join("\n")).to include("| Apple |", "| Banana |", "| Cherry |", "| Date |")
      end
    end

    context "when handling a Markdown list larger than size" do
      let(:size) { 55 }
      let(:text) do
        <<~MD
          - First bullet point item
          - Second bullet point item
          - Third bullet point item
        MD
      end

      it "splits at item boundaries while preserving newline-separated list syntax" do
        expect(chunks.size).to be > 1
        expect(chunk_texts).to all(satisfy { |c| c.length <= size })
        expect(chunk_texts).to all(satisfy { |c| c.lines.all? { |line| line.start_with?("- ") } })
      end
    end

    context "when handling a fenced code block" do
      let(:size) { 60 }
      let(:text) do
        <<~MD
          ```ruby
          first_line = 1
          second_line = 2
          third_line = 3
          fourth_line = 4
          ```
        MD
      end

      it "splits long code blocks with balanced fences" do
        expect(chunks.size).to be > 1
        expect(chunk_texts).to all(start_with("```ruby\n"))
        expect(chunk_texts).to all(end_with("\n```"))
      end
    end

    context "when text contains page markers" do
      let(:size) { 40 }
      let(:text) do
        <<~MD
          <!-- page:1 -->
          Paragraph on the first page.

          <!-- page:2 -->
          Paragraph on the second page.
        MD
      end

      it "strips page markers from chunk content" do
        expect(chunk_texts).to eq([ "Paragraph on the first page.", "Paragraph on the second page." ])
      end

      it "assigns each chunk the page number where it starts" do
        expect(chunks.map(&:page_number)).to eq([ 1, 2 ])
      end

      context "when two pages merge into a single chunk" do
        let(:size) { 120 }

        it "keeps the starting page number of the merged chunk" do
          expect(chunks.size).to eq(1)
          expect(chunks.first.page_number).to eq(1)
        end
      end

      context "when a single page block is split into multiple chunks" do
        let(:size) { 40 }
        let(:text) { "<!-- page:7 -->\nFirst sentence on page seven. Second sentence on page seven." }

        it "propagates the page number to every split chunk" do
          expect(chunks.size).to be > 1
          expect(chunks.map(&:page_number)).to all(eq(7))
        end
      end
    end
  end
end
