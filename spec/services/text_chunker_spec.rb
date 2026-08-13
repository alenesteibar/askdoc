# frozen_string_literal: true

require "rails_helper"

RSpec.describe TextChunker do
  subject(:chunker) { described_class.new(text, max_chunk_size: max_chunk_size, overlap_size: overlap_size) }

  let(:max_chunk_size) { described_class::MAX_CHUNK_SIZE }
  let(:overlap_size) { described_class::OVERLAP_SIZE }
  let(:text) { "Some sample text." }

  describe "constants" do
    it "has a default MAX_CHUNK_SIZE of 3000" do
      expect(described_class::MAX_CHUNK_SIZE).to eq(3000)
    end

    it "has a default OVERLAP_SIZE of 300" do
      expect(described_class::OVERLAP_SIZE).to eq(300)
    end
  end

  describe "#call" do
    subject(:chunks) { chunker.call }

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
      let(:max_chunk_size) { 50 }
      let(:overlap_size) { 5 }
      let(:text) { "Short text." }

      it "returns exactly one chunk" do
        expect(chunks.length).to eq(1)
      end

      it "returns the text unchanged" do
        expect(chunks.first).to eq("Short text.")
      end
    end

    context "when text length equals max chunk size" do
      let(:max_chunk_size) { 20 }
      let(:overlap_size) { 5 }
      let(:text) { "a" * 20 }

      it "returns a single chunk" do
        expect(chunks.length).to eq(1)
      end
    end

    context "when multiple paragraphs fit in one chunk" do
      let(:max_chunk_size) { 30 }
      let(:overlap_size) { 5 }
      let(:text) { "Hello.\n\nWorld." }

      it "returns a single chunk" do
        expect(chunks.length).to eq(1)
      end

      it "joins paragraphs with a double newline" do
        expect(chunks.first).to eq("Hello.\n\nWorld.")
      end
    end

    context "when paragraphs span multiple chunks" do
      # "Hello world." = 12 chars, "Foo bar." = 8 chars
      # Combined "Hello world.\n\nFoo bar." = 22 > 20 → two raw chunks
      # Overlap: "Hello world."[-5..] = "orld."
      let(:max_chunk_size) { 20 }
      let(:overlap_size) { 5 }
      let(:text) { "Hello world.\n\nFoo bar." }
      let(:expected_chunks) { [ "Hello world.", "orld.\n\nFoo bar." ] }

      it "produces the correct number of chunks" do
        expect(chunks.length).to eq(2)
      end

      it "produces chunks with the correct content and overlap" do
        expect(chunks).to eq(expected_chunks)
      end
    end

    context "when a paragraph exceeds max chunk size" do
      context "with whitespace available for splitting" do
        # "Hello world foo" = 15 chars, max = 10
        # slice[0,10] = "Hello worl", last whitespace at index 5
        # → split into "Hello" and "world foo"
        # overlap: "Hello"[-3..] = "llo"
        let(:max_chunk_size) { 10 }
        let(:overlap_size) { 3 }
        let(:text) { "Hello world foo" }
        let(:expected_chunks) { [ "Hello", "llo\n\nworld foo" ] }

        it "splits at the last whitespace within the chunk boundary" do
          expect(chunks).to eq(expected_chunks)
        end
      end

      context "without whitespace for splitting" do
        # "abcdefghij" = 10 chars, max = 5 → hard break at 5
        # overlap: "abcde"[-1..] = "e"
        let(:max_chunk_size) { 5 }
        let(:overlap_size) { 1 }
        let(:text) { "abcdefghij" }
        let(:expected_chunks) { [ "abcde", "e\n\nfghij" ] }

        it "breaks at the max chunk size boundary" do
          expect(chunks).to eq(expected_chunks)
        end
      end

      context "with multiple oversized paragraphs" do
        # Each paragraph > max, so each splits into pieces that are then accumulated
        let(:max_chunk_size) { 8 }
        let(:overlap_size) { 2 }
        let(:text) { "one two\n\nthree four" }
        # "one two" = 7 ≤ 8, "three four" = 10 > 8
        # split "three four": slice[0,8]="three fo", last ws at 5 → "three", "four"
        # pieces: ["one two", "three", "four"]
        # accumulate max=8:
        #   "one two" → "one two\n\nthree" = 14 > 8 → flush, current="three"
        #   "three\n\nfour" = 12 > 8 → flush, current="four"
        #   raw_chunks = ["one two", "three", "four"]
        # overlaps (2):
        #   chunk1: "one two"[-2..] = "wo" → "wo\n\nthree"
        #   chunk2: "three"[-2..] = "ee" → "ee\n\nfour"
        let(:expected_chunks) { [ "one two", "wo\n\nthree", "ee\n\nfour" ] }

        it "accumulates sub-chunks and applies overlap" do
          expect(chunks).to eq(expected_chunks)
        end
      end
    end

    context "with overlap" do
      context "when the previous chunk is longer than overlap size" do
        let(:max_chunk_size) { 20 }
        let(:overlap_size) { 5 }
        let(:text) { "Hello world.\n\nFoo bar." }
        let(:expected_overlap) { "orld." }

        it "begins the next chunk with the trailing overlap from the previous" do
          expect(chunks[1]).to start_with(expected_overlap)
        end
      end

      context "when the previous chunk is shorter than overlap size" do
        # "Hi." = 3 chars < overlap_size 15 → entire prev chunk used as overlap
        let(:max_chunk_size) { 20 }
        let(:overlap_size) { 15 }
        let(:text) { "Hi.\n\nA longer text here." }

        it "uses the entire previous chunk as the overlap" do
          expect(chunks[1]).to start_with("Hi.\n\n")
        end
      end

      context "when there are three or more chunks" do
        # Overlap for each chunk is taken from the raw (pre-overlap) previous chunk,
        # so overlap does not accumulate across chunks.
        let(:max_chunk_size) { 20 }
        let(:overlap_size) { 5 }
        let(:text) { "Hello world.\n\nFoo bar.\n\nBaz qux corge." }
        # raw_chunks: ["Hello world.", "Foo bar.", "Baz qux corge."]
        # chunk1: "Hello world."[-5..] = "orld." prepended
        # chunk2: "Foo bar."[-5..] = " bar." prepended (from raw chunk 1, not overlapped chunk 1)
        let(:expected_chunks) { [ "Hello world.", "orld.\n\nFoo bar.", " bar.\n\nBaz qux corge." ] }

        it "takes each overlap from the raw previous chunk" do
          expect(chunks).to eq(expected_chunks)
        end
      end
    end

    context "when input has multiple consecutive blank lines" do
      let(:max_chunk_size) { 50 }
      let(:overlap_size) { 5 }
      let(:text) { "Para one.\n\n\n\nPara two." }

      it "treats them as a single paragraph separator" do
        expect(chunks.length).to eq(1)
      end

      it "does not produce empty or whitespace-only chunks" do
        expect(chunks).to all(satisfy { |c| !c.strip.empty? })
      end
    end

    context "when chunks are produced" do
      let(:max_chunk_size) { 20 }
      let(:overlap_size) { 5 }
      let(:text) { "Hello world.\n\nFoo bar.\n\nBaz qux." }

      it "never produces empty or whitespace-only chunks" do
        expect(chunks).to all(satisfy { |c| !c.strip.empty? })
      end
    end
  end
end
