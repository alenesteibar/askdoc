# frozen_string_literal: true

require "rails_helper"

RSpec.describe QuestionAnswerer do
  subject(:answerer) { described_class.new(chunks, question) }

  let(:question) { "What is the remote work policy?" }
  let(:answer) { "Employees may work remotely [1]." }
  let(:chunks) do
    [
      build_stubbed(:document_chunk, content: "First chunk content."),
      build_stubbed(:document_chunk, content: "Second chunk content."),
      build_stubbed(:document_chunk, content: "Third chunk content.")
    ]
  end
  let(:chat) { instance_double(RubyLLM::Chat) }
  let(:response) { instance_double(RubyLLM::Message, content: answer) }
  let(:model) { "claude-haiku-4-5" }

  before do
    allow(RubyLLM).to receive(:chat).and_return(chat)
    allow(chat).to receive(:with_instructions).and_return(chat)
    allow(chat).to receive(:with_temperature).and_return(chat)
    allow(chat).to receive(:add_message)
  end

  describe "constants" do
    it "uses 0.1 as the answer temperature" do
      expect(described_class::ANSWER_TEMPERATURE).to eq(0.1)
    end

    it "defines a non-blank ANSWER_UNAVAILABLE message" do
      expect(described_class::ANSWER_UNAVAILABLE).to be_present
    end

    describe "SYSTEM_PROMPT language rules" do
      subject(:prompt) { described_class::SYSTEM_PROMPT }

      let(:expected_precedence) do
        [ "explicitly asks for", "language of the question", "language of the previous conversation", "language of the excerpts" ]
      end
      let(:expected_not_found_rule) { [ "one short sentence", "in the user's language", "Write nothing else", "do not cite" ] }
      let(:english_sentence) { "I could not find an answer in your documents." }
      let(:spanish_example) { "No encontré una respuesta" }

      it "lists the language precedence" do
        expect(prompt).to include(*expected_precedence)
      end

      it "asks for a short not-found sentence in the user's language without citations" do
        expect(prompt).to include(*expected_not_found_rule)
      end

      it "does not contain a fixed English not-found sentence" do
        expect(prompt).not_to include(english_sentence)
      end

      it "has no language-specific example" do
        expect(prompt).not_to include(spanish_example)
      end
    end

    describe "SYSTEM_PROMPT citation rules" do
      subject(:prompt) { described_class::SYSTEM_PROMPT }

      let(:expected_grouping_rules) { [ "once per paragraph or list", "whenever the source changes" ] }

      it "instructs citing per paragraph or list instead of every sentence" do
        expect(prompt).to include(*expected_grouping_rules)
      end
    end

    it "defines a positive HISTORY_ASSISTANT_MAX_LENGTH" do
      expect(described_class::HISTORY_ASSISTANT_MAX_LENGTH).to be > 0
    end
  end

  describe "#stream" do
    let(:fragment_texts) { [ "Employees ", "may work ", "remotely [1]." ] }
    let(:fragments) { fragment_texts.map { |t| double(content: t) } }

    before do
      allow(chat).to receive(:ask) do |_prompt, &blk|
        fragments.each { |fragment| blk.call(fragment) }
        response
      end
    end

    context "when initialized with chunks" do
      subject(:result) { answerer.stream { |fragment| fragment } }

      let(:expected_language_instruction) { "Write your whole reply in the language of the question above, even when the excerpts are in another language. This includes a reply saying you could not find an answer. Only use another language if the question explicitly asks for one. If the question is too short or ambiguous to tell, use the language of the previous conversation, then of the excerpts." }

      let(:expected_excerpt_rule) { "even when the excerpts are in another language" }
      let(:expected_not_found_rule) { "This includes a reply saying you could not find an answer." }

      it "calls RubyLLM.chat with the answer model" do
        result
        expect(RubyLLM).to have_received(:chat).with(model: model)
      end

      it "sets the system prompt" do
        result
        expect(chat).to have_received(:with_instructions).with(described_class::SYSTEM_PROMPT)
      end

      it "sets the temperature" do
        result
        expect(chat).to have_received(:with_temperature).with(described_class::ANSWER_TEMPERATURE)
      end

      it "ends the prompt with the language instruction" do
        result
        expect(chat).to have_received(:ask).with(end_with(expected_language_instruction))
      end

      it "covers excerpts in another language and the not-found reply" do
        result
        expect(chat).to have_received(:ask).with(include(expected_excerpt_rule).and(include(expected_not_found_rule)))
      end

      it "includes the question in the prompt" do
        result
        expect(chat).to have_received(:ask).with(include(question))
      end

      it "numbers context entries in the prompt" do
        result
        expect(chat).to have_received(:ask).with(
          include("[1]").and(include("[2]")).and(include("[3]"))
        )
      end

      it "includes each chunk's content in the prompt" do
        result
        chunks.each do |chunk|
          expect(chat).to have_received(:ask).with(include(chunk.content))
        end
      end

      it "yields each fragment's content to the block in order" do
        received = []
        answerer.stream { |fragment| received << fragment }
        expect(received).to eq(fragment_texts)
      end

      it "returns the accumulated content as :content" do
        expect(result[:content]).to eq(fragment_texts.join)
      end

      it "returns the chunks as :chunks" do
        expect(result[:chunks]).to eq(chunks)
      end

      it "returns a Hash with :content and :chunks keys" do
        expect(result.keys).to contain_exactly(:content, :chunks)
      end

      context "when chunks have chunk_context" do
        let(:chunk_context_note) { "This excerpt covers Section 3 definitions." }
        let(:chunks) do
          [
            build_stubbed(:document_chunk, content: "Content with context.", chunk_context: chunk_context_note),
            build_stubbed(:document_chunk, content: "Content without context.", chunk_context: nil)
          ]
        end

        it "prepends the context note before the chunk content in the prompt" do
          result
          expect(chat).to have_received(:ask).with(include("#{chunk_context_note}\n"))
        end

        it "does not add a prefix for chunks with nil chunk_context" do
          result
          expect(chat).to have_received(:ask).with(include("[2] Content without context."))
        end
      end
    end

    context "when a chunk has nil content" do
      let(:mixed_fragments) do
        [ double(content: "Hello "), double(content: nil), double(content: "world.") ]
      end

      before do
        allow(chat).to receive(:ask) do |_prompt, &blk|
          mixed_fragments.each { |fragment| blk.call(fragment) }
          response
        end
      end

      it "skips nil chunks when yielding to the block" do
        received = []
        answerer.stream { |fragment| received << fragment }
        expect(received).to eq([ "Hello ", "world." ])
      end

      it "does not include nil in the accumulated content" do
        result = answerer.stream { |fragment| fragment }
        expect(result[:content]).to eq("Hello world.")
      end
    end

    context "when initialized with previous messages" do
      subject(:answerer) { described_class.new(chunks, question, previous_messages: previous_messages) }

      let(:short_answer) { "Reagan was president." }
      let(:long_answer) { "a" * (described_class::HISTORY_ASSISTANT_MAX_LENGTH + 1) }
      let(:user_message) { double(role: "user", content: "Who was president in 1984?") }
      let(:assistant_message) { double(role: "assistant", content: short_answer) }
      let(:previous_messages) { [ user_message, assistant_message ] }
      let(:expected_user_turn) { { role: :user, content: "Who was president in 1984?" } }
      let(:expected_assistant_turn) { { role: :assistant, content: short_answer } }
      let(:history_label) { "Previous conversation:" }

      before do
        allow(chat).to receive(:ask) do |_prompt, &blk|
          fragments.each { |fragment| blk.call(fragment) }
          response
        end
      end

      it "adds the prior user message as a native user turn" do
        answerer.stream { |f| f }
        expect(chat).to have_received(:add_message).with(expected_user_turn)
      end

      it "adds the prior assistant message as a native assistant turn" do
        answerer.stream { |f| f }
        expect(chat).to have_received(:add_message).with(expected_assistant_turn)
      end

      it "adds the history in order" do
        answerer.stream { |f| f }
        expect(chat).to have_received(:add_message).with(expected_user_turn).ordered
        expect(chat).to have_received(:add_message).with(expected_assistant_turn).ordered
      end

      it "adds the history before asking" do
        answerer.stream { |f| f }
        expect(chat).to have_received(:add_message).with(expected_assistant_turn).ordered
        expect(chat).to have_received(:ask).ordered
      end

      it "does not put 'Previous conversation:' in the prompt" do
        answerer.stream { |f| f }
        expect(chat).not_to have_received(:ask).with(include(history_label))
      end

      it "does not put the prior user message in the prompt" do
        answerer.stream { |f| f }
        expect(chat).not_to have_received(:ask).with(include(user_message.content))
      end

      it "does not put the prior assistant message in the prompt" do
        answerer.stream { |f| f }
        expect(chat).not_to have_received(:ask).with(include(short_answer))
      end

      it "includes the current question in the prompt" do
        answerer.stream { |f| f }
        expect(chat).to have_received(:ask).with(include("Question: #{question}"))
      end

      describe "language instruction" do
        let(:question) { "sla?" }
        let(:spanish_text) { "¿Cuál es el plazo de reembolso?" }
        let(:spanish_message) { double(role: "user", content: spanish_text) }
        let(:previous_messages) { [ spanish_message, assistant_message ] }
        let(:inherited_instruction) { "Answer in the same language as the user's previous message: \"#{spanish_text}\", unless the question is clearly in or explicitly asks for another language. This includes the reply when you cannot find an answer: write it in that language, not in English, unless that language is English." }
        let(:previous_message_text) { "previous message" }
        let(:standard_instruction) { "Write your whole reply in the language of the question above, even when the excerpts are in another language." }

        context "when the question is short and there is history" do
          it "ends the prompt with the inherited language instruction" do
            answerer.stream { |f| f }
            expect(chat).to have_received(:ask).with(end_with(inherited_instruction))
          end

          it "does not include the standard instruction" do
            answerer.stream { |f| f }
            expect(chat).not_to have_received(:ask).with(include(standard_instruction))
          end
        end

        context "when the previous user message is longer than LANGUAGE_REFERENCE_MAX_LENGTH" do
          let(:long_spanish_text) { "palabra " * 40 }
          let(:spanish_message) { double(role: "user", content: long_spanish_text) }
          let(:truncated_quote) { "#{long_spanish_text.squish[0, described_class::LANGUAGE_REFERENCE_MAX_LENGTH]}…" }
          let(:truncated_instruction) { "Answer in the same language as the user's previous message: \"#{truncated_quote}\", unless the question is clearly in or explicitly asks for another language. This includes the reply when you cannot find an answer: write it in that language, not in English, unless that language is English." }

          it "truncates the quoted message in the inherited instruction" do
            answerer.stream { |f| f }
            expect(chat).to have_received(:ask).with(end_with(truncated_instruction))
          end
        end

        context "when the question has exactly 3 words" do
          let(:question) { "y en 2025?" }

          it "inherits the language" do
            answerer.stream { |f| f }
            expect(chat).to have_received(:ask).with(end_with(inherited_instruction))
          end
        end

        context "when the question has 4 words" do
          let(:question) { "y en el 2025?" }

          it "uses the standard instruction" do
            answerer.stream { |f| f }
            expect(chat).to have_received(:ask).with(include(standard_instruction))
          end
        end

        context "when an earlier short follow-up is in the history" do
          let(:short_message) { double(role: "user", content: "2025?") }
          let(:previous_messages) { [ spanish_message, assistant_message, short_message, assistant_message ] }

          it "quotes the last longer user message" do
            answerer.stream { |f| f }
            expect(chat).to have_received(:ask).with(end_with(inherited_instruction))
          end
        end

        context "when the history has several longer user messages" do
          let(:older_message) { double(role: "user", content: "Quién fue el presidente en 1984?") }
          let(:previous_messages) { [ older_message, assistant_message, spanish_message, assistant_message ] }

          it "quotes the last one" do
            answerer.stream { |f| f }
            expect(chat).to have_received(:ask).with(end_with(inherited_instruction))
          end
        end

        context "when the history has only short user messages" do
          let(:short_message) { double(role: "user", content: "2025?") }
          let(:previous_messages) { [ short_message, assistant_message ] }

          it "uses the standard instruction" do
            answerer.stream { |f| f }
            expect(chat).to have_received(:ask).with(include(standard_instruction))
          end
        end

        context "when the history has no user message" do
          let(:previous_messages) { [ assistant_message ] }

          it "uses the standard instruction" do
            answerer.stream { |f| f }
            expect(chat).to have_received(:ask).with(include(standard_instruction))
          end
        end

        context "when the question is long" do
          let(:question) { "What is the refund deadline for annual plans?" }

          it "uses the standard instruction" do
            answerer.stream { |f| f }
            expect(chat).to have_received(:ask).with(include(standard_instruction))
          end

          it "does not mention the previous message" do
            answerer.stream { |f| f }
            expect(chat).not_to have_received(:ask).with(include(previous_message_text))
          end
        end

        context "when the question is short and there is no history" do
          let(:previous_messages) { [] }

          it "uses the standard instruction" do
            answerer.stream { |f| f }
            expect(chat).to have_received(:ask).with(include(standard_instruction))
          end
        end
      end

      context "when the assistant history content is longer than HISTORY_ASSISTANT_MAX_LENGTH" do
        let(:long_message) { double(role: "assistant", content: long_answer) }
        let(:previous_messages) { [ user_message, long_message ] }
        let(:expected_truncated) { { role: :assistant, content: "#{long_answer[0, described_class::HISTORY_ASSISTANT_MAX_LENGTH]}…" } }

        it "adds the assistant message truncated to HISTORY_ASSISTANT_MAX_LENGTH characters" do
          answerer.stream { |f| f }
          expect(chat).to have_received(:add_message).with(expected_truncated)
        end

        it "does not add the full long assistant message" do
          answerer.stream { |f| f }
          expect(chat).not_to have_received(:add_message).with(role: :assistant, content: long_answer)
        end
      end

      context "when the assistant history content contains citation markers" do
        let(:cited_content) { "Reagan [1] was president [2]." }
        let(:expected_turn) { { role: :assistant, content: "Reagan was president." } }
        let(:cited_message) { double(role: "assistant", content: cited_content) }
        let(:previous_messages) { [ user_message, cited_message ] }

        it "adds the assistant message without citation markers" do
          answerer.stream { |f| f }
          expect(chat).to have_received(:add_message).with(expected_turn)
        end

        it "does not add the original cited content" do
          answerer.stream { |f| f }
          expect(chat).not_to have_received(:add_message).with(role: :assistant, content: cited_content)
        end
      end

      context "when the history starts with an assistant message" do
        let(:leading_answer) { "Leading answer." }
        let(:leading_message) { double(role: "assistant", content: leading_answer) }
        let(:previous_messages) { [ leading_message, user_message, assistant_message ] }

        it "does not add the leading assistant message" do
          answerer.stream { |f| f }
          expect(chat).not_to have_received(:add_message).with(role: :assistant, content: leading_answer)
        end

        it "adds the user message that follows it" do
          answerer.stream { |f| f }
          expect(chat).to have_received(:add_message).with(expected_user_turn)
        end

        it "adds the assistant reply that follows it" do
          answerer.stream { |f| f }
          expect(chat).to have_received(:add_message).with(expected_assistant_turn)
        end
      end

      context "when an assistant message is blank after stripping citations" do
        let(:blank_message) { double(role: "assistant", content: "[1]") }
        let(:previous_messages) { [ user_message, blank_message ] }

        it "does not add the blank message" do
          answerer.stream { |f| f }
          expect(chat).to have_received(:add_message).once
        end
      end

      context "when the history has consecutive user messages" do
        let(:second_user_message) { double(role: "user", content: "And in 1988?") }
        let(:previous_messages) { [ user_message, second_user_message ] }
        let(:second_user_turn) { { role: :user, content: "And in 1988?" } }

        it "adds both user messages in order" do
          answerer.stream { |f| f }
          expect(chat).to have_received(:add_message).with(expected_user_turn).ordered
          expect(chat).to have_received(:add_message).with(second_user_turn).ordered
        end
      end

      context "when there is no history" do
        let(:previous_messages) { [] }

        it "does not add any message" do
          answerer.stream { |f| f }
          expect(chat).not_to have_received(:add_message)
        end
      end
    end

    context "when initialized with no chunks" do
      subject(:answerer) { described_class.new([], question) }

      it "does not call RubyLLM.chat" do
        answerer.stream { |fragment| fragment }
        expect(RubyLLM).not_to have_received(:chat)
      end

      it "does not call the block" do
        called = false
        answerer.stream { called = true }
        expect(called).to be(false)
      end

      it "returns ANSWER_UNAVAILABLE as :content" do
        result = answerer.stream { |fragment| fragment }
        expect(result[:content]).to eq(described_class::ANSWER_UNAVAILABLE)
      end

      it "returns an empty array as :chunks" do
        result = answerer.stream { |fragment| fragment }
        expect(result[:chunks]).to eq([])
      end

      it "returns a Hash with :content and :chunks keys" do
        result = answerer.stream { |fragment| fragment }
        expect(result.keys).to contain_exactly(:content, :chunks)
      end
    end
  end
end
