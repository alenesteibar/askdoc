# frozen_string_literal: true

# Pushes document changes to the owner's documents stream so open pages update live.
class DocumentBroadcaster
  STREAM_NAME_FORMAT = "user_%<user_id>s_documents"
  FAILURE_LOG = "[DocumentBroadcaster] %<error>s (%<message>s): broadcast failed for document %<id>s"

  class << self
    def stream_name(user)
      format(STREAM_NAME_FORMAT, user_id: user.id)
    end

    def status(document)
      replace_card(document)
      update(document, :detail_status, "documents/detail_status")
      update(document, :detail_summary, "documents/detail_summary")
    end

    def summary(document)
      replace_card(document)
      update(document, :detail_summary, "documents/detail_summary")
      update(document, :detail_entities, "documents/detail_entities")
    end

    private

    def replace_card(document)
      safely_broadcast(document) do
        Turbo::StreamsChannel.broadcast_replace_to(
          stream_name(document.user),
          target: ActionView::RecordIdentifier.dom_id(document, :card),
          partial: "documents/card",
          locals: { document: document, user: document.user }
        )
      end
    end

    def update(document, target, partial)
      safely_broadcast(document) do
        Turbo::StreamsChannel.broadcast_update_to(
          stream_name(document.user),
          target: ActionView::RecordIdentifier.dom_id(document, target),
          partial: partial,
          locals: { document: document }
        )
      end
    end

    # A broadcast problem must never fail or retry the processing pipeline.
    def safely_broadcast(document)
      yield
    rescue StandardError => error
      Rails.logger.warn(format(FAILURE_LOG, error: error.class, message: error.message, id: document.id))
    end
  end
end
