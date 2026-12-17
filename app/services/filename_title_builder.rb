# frozen_string_literal: true

# Builds a readable provisional title from an uploaded filename.
class FilenameTitleBuilder
  FALLBACK_TITLE = "Untitled document"

  def initialize(filename)
    @filename = filename
  end

  def call
    humanized_name.presence || FALLBACK_TITLE
  end

  private

  def humanized_name
    File.basename(@filename.to_s, ".*").tr("_-", " ").squish.humanize
  end
end
