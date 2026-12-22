# frozen_string_literal: true

# Groups conversations into relative date buckets, e.g. [["Today", [...]], ["Older", [...]]].
class ConversationGrouper
  OLDER_LABEL = "Older"
  BUCKETS = [
    [ "Today", 0 ],
    [ "Yesterday", 1 ],
    [ "Previous 7 days", 7 ],
    [ "Previous 30 days", 30 ]
  ].freeze
  GROUP_LABELS = (BUCKETS.map(&:first) + [ OLDER_LABEL ]).freeze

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
    return OLDER_LABEL if timestamp.nil?

    label, = BUCKETS.find { |_, days_ago| timestamp >= (@now - days_ago.days).beginning_of_day }
    label || OLDER_LABEL
  end
end
