# frozen_string_literal: true

class MessageSerializer
  def initialize(message)
    @message = message
  end

  def as_json(*)
    {
      id: @message.id,
      role: @message.role,
      content: @message.content,
      status: @message.status,
      failure_reason: @message.failure_reason,
      citations: serialize_citations,
      created_at: @message.created_at
    }
  end

  private

  def serialize_citations
    @message.message_citations.sort_by(&:position).map do |citation|
      chunk = citation.document_chunk
      {
        id: citation.id,
        document_id: chunk.document_id,
        document_title: chunk.document.title,
        content: chunk.content
      }
    end
  end
end
