# frozen_string_literal: true

require "rails_helper"

RSpec.describe TextChunker do
  subject(:chunks) { described_class.new(text, size: size).call }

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
        expect(chunks.first).to eq("Short text.")
      end
    end

    context "when size is respected" do
      let(:size) { 40 }
      let(:text) { "First sentence here. Second sentence here. Third sentence here." }

      it "produces no chunk larger than size" do
        expect(chunks).to all(satisfy { |c| c.length <= size })
      end
    end

    context "when checking for mid-word cuts" do
      let(:size) { 20 }
      let(:text) { "alpha beta gamma delta epsilon zeta eta theta" }
      let(:original_tokens) { text.split }

      it "never cuts in the middle of a word" do
        chunks.each do |chunk|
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
        expect(chunks).to all(satisfy { |c| c.length <= size })
      end
    end

    context "when a paragraph has no punctuation (wrap fallback)" do
      let(:size) { 20 }
      let(:text) { "alpha beta gamma delta epsilon zeta eta theta iota kappa" }
      let(:original_tokens) { text.split }

      it "respects size" do
        expect(chunks).to all(satisfy { |c| c.length <= size })
      end

      it "never cuts in the middle of a word" do
        chunks.each do |chunk|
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
        expect(chunks).to all(satisfy { |c| !c.strip.empty? })
      end

      it "respects size" do
        expect(chunks).to all(satisfy { |c| c.length <= size })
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
        expect(chunks.first).to eq(expected_merged)
      end

      it "starts a new chunk for the paragraph that does not fit" do
        expect(chunks.last).to eq(p3)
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
        expect(chunks.join(" ").split).to eq(text.split)
      end
    end
  end
end
