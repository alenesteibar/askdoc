# frozen_string_literal: true

# Pushes document changes to the owner's documents stream so open pages update live.
class DocumentBroadcaster
  STREAM_NAME_FORMAT = "user_%<user_id>s_documents"
  FAILURE_LOG = "[DocumentBroadcaster] %<error>s: broadcast failed for document %<id>s"

  class << self
    def stream_name(user)
      format(STREAM_NAME_FORMAT, user_id: user.id)
    end

    def status(document)
      broadcast(document, :status, "documents/status")
      broadcast(document, :row_status, "documents/row_status")
    end

    def summary(document)
      broadcast(document, :summary, "documents/summary")
      broadcast(document, :title, "documents/title")
    end

    private

    # A broadcast problem must never fail or retry the processing pipeline.
    def broadcast(document, target, partial)
      Turbo::StreamsChannel.broadcast_update_to(
        stream_name(document.user),
        target: ActionView::RecordIdentifier.dom_id(document, target),
        partial: partial,
        locals: { document: document }
      )
    rescue StandardError => error
      Rails.logger.warn(format(FAILURE_LOG, error: error.class, id: document.id))
    end
  end
end
