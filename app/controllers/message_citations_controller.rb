# frozen_string_literal: true

class MessageCitationsController < ApplicationController
  before_action :authenticate_user!
  skip_before_action :load_conversations

  def show
    @citation = find_citation
    @citations = @citation.message.message_citations.with_document
    render layout: false
  end

  private

  def find_citation
    MessageCitation
      .joins(message: :conversation)
      .includes(document_chunk: :document)
      .where(conversations: { user_id: current_user.id })
      .find(params[:id])
  end
end
