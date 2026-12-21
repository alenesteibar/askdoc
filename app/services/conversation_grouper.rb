# frozen_string_literal: true

# Groups conversations into relative date buckets, e.g. [["Today", [...]], ["Older", [...]]].
class ConversationGrouper
  GROUP_LABELS = [
    "Today",
    "Yesterday",
    "Previous 7 days",
    "Previous 30 days",
    "Older"
  ].freeze

  def initialize(conversations, now: Time.current)
    @conversations = conversations
    @now = now
  end

  def call
    grouped = @conversations.group_by { |conversation| group_label(conversation) }
    GROUP_LABELS.filter_map do |label|
      items = grouped[label]
      [ label, items ] if items.present?
    end
  end

  private

  def group_label(conversation)
    timestamp = conversation.updated_at || conversation.created_at
    return "Older" if timestamp.nil?
    return "Today" if timestamp >= @now.beginning_of_day
    return "Yesterday" if timestamp >= (@now - 1.day).beginning_of_day
    return "Previous 7 days" if timestamp >= (@now - 7.days).beginning_of_day
    return "Previous 30 days" if timestamp >= (@now - 30.days).beginning_of_day

    "Older"
  end
end
