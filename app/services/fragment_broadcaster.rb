# frozen_string_literal: true

class FragmentBroadcaster
  DEFAULT_INTERVAL = 0.075
  DEFAULT_CLOCK = -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
  FRAGMENT_TYPE = "fragment"

  def initialize(stream_name, interval: DEFAULT_INTERVAL, clock: DEFAULT_CLOCK, broadcaster: ActionCable.server)
    @stream_name = stream_name
    @interval = interval
    @clock = clock
    @broadcaster = broadcaster
    @buffer = +""
    @seq = 0
    @last_broadcast_at = nil
    @unflushed = false
  end

  def push(fragment)
    return if fragment.nil? || fragment.empty?

    @buffer << fragment
    @unflushed = true
    now = current_time
    emit(now) if broadcast_due?(now)
  end

  def flush
    emit(current_time) if @unflushed
  end

  private

  def broadcast_due?(now)
    @last_broadcast_at.nil? || (now - @last_broadcast_at) >= @interval
  end

  def emit(now)
    @seq += 1
    @broadcaster.broadcast(@stream_name, { type: FRAGMENT_TYPE, seq: @seq, content: @buffer.dup })
    @last_broadcast_at = now
    @unflushed = false
  end

  def current_time
    @clock.call
  end
end
