# frozen_string_literal: true

module SidebarHelper
  # Reads request state (controller_name), so it stays a view helper.
  def documents_nav_active?
    controller_name == "documents"
  end
end
