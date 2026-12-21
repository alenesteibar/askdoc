# frozen_string_literal: true

module SidebarHelper
  CONVERSATION_GROUPS = [
    "Today",
    "Yesterday",
    "Previous 7 days",
    "Previous 30 days",
    "Older"
  ].freeze

  def grouped_conversations(conversations, now: Time.current)
    grouped = conversations.group_by { |conversation| conversation_time_group(conversation, now) }
    CONVERSATION_GROUPS.filter_map do |label|
      items = grouped[label]
      [ label, items ] if items.present?
    end
  end

  def user_initials(user)
    parts = user.name.to_s.strip.split(/\s+/)
    return "#{parts.first[0]}#{parts.last[0]}".upcase if parts.length >= 2
    return parts.first[0, 2].upcase if parts.length == 1

    user.email.to_s[0]&.upcase || "?"
  end

  def documents_nav_active?
    controller_name == "documents"
  end

  private

  def conversation_time_group(conversation, now)
    timestamp = conversation.updated_at || conversation.created_at
    return "Older" if timestamp.nil?
    return "Today" if timestamp >= now.beginning_of_day
    return "Yesterday" if timestamp >= (now - 1.day).beginning_of_day
    return "Previous 7 days" if timestamp >= (now - 7.days).beginning_of_day
    return "Previous 30 days" if timestamp >= (now - 30.days).beginning_of_day

    "Older"
  end
end
