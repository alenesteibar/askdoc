# frozen_string_literal: true

module DocumentsHelper
  KEY_POINT_LABEL_PATTERN = /\A([^:.!?]{1,60}:)\s+(.+)\z/m

  def format_key_point(point)
    match = point.to_s.match(KEY_POINT_LABEL_PATTERN)
    return point unless match

    safe_join([ tag.strong(match[1]), " ", match[2] ])
  end
end
