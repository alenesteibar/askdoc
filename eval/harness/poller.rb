# frozen_string_literal: true

# Calls a block on an interval until it returns a truthy value or retries are exhausted.
class Poller
  class TimeoutError < StandardError; end

  def initialize(interval:, max_retries:)
    @interval = interval
    @max_retries = max_retries
  end

  def poll(description: "operation")
    @max_retries.times do
      result = yield
      return result if result
      sleep @interval
    end
    raise TimeoutError, "Timed out waiting for #{description} (#{@max_retries * @interval}s)"
  end
end
