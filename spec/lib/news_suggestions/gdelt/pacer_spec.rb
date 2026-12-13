# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

RSpec.describe NewsSuggestions::Gdelt::Pacer do
  let(:now) { [100.0] }
  let(:sleeps) { [] }
  # Single-threaded tests never wait on another request, so the waiter only
  # sees timed waits; it moves the simulated clock instead of sleeping.
  let(:pacer) do
    described_class.new(interval: 5, clock: -> { now.first },
                        waiter: lambda { |_ready, _lock, seconds|
                          sleeps << seconds
                          now[0] += seconds
                        })
  end

  it 'reports a long hold even while the first response is still being read' do
    pacer.run do
      pacer.cooldown(3600)
      expect { pacer.run { raise 'unexpected request' } }.to raise_error(described_class::Busy)
    end
    expect(sleeps).to eq([])
  end

  it 'does not wait before the first request and returns the block value' do
    expect(pacer.run { :done }).to eq(:done)
    expect(sleeps).to eq([])
  end

  it 'waits out the rest of the interval before the next request' do
    pacer.run { nil }
    now[0] += 1.5
    pacer.run { nil }

    expect(sleeps).to eq([3.5])
  end

  it 'does not wait when the interval has already passed' do
    pacer.run { nil }
    now[0] += 9
    pacer.run { nil }

    expect(sleeps).to eq([])
  end

  it 'counts the interval from when the last request finished' do
    3.times { pacer.run { nil } }

    expect(sleeps).to eq([5.0, 5.0])
  end

  it 'lets the next request in after a request raises' do
    expect { pacer.run { raise IOError } }.to raise_error(IOError)
    expect(pacer.run { :next }).to eq(:next)
  end

  it 'holds the next request for a cooldown counted from when it was set' do
    pacer.run { nil }
    now[0] += 1
    pacer.cooldown(30)
    pacer.run { nil }

    expect(sleeps).to eq([30.0])
  end

  it 'keeps the longer hold when a shorter cooldown follows' do
    pacer.cooldown(30)
    pacer.cooldown(2)
    pacer.run { nil }

    expect(sleeps).to eq([30.0])
  end

  it 'still keeps the interval after a cooldown of zero' do
    pacer.run { nil }
    pacer.cooldown(0)
    pacer.run { nil }

    expect(sleeps).to eq([5.0])
  end

  it 'ignores a cooldown that is not a finite, non-negative number' do
    pacer.cooldown(Float::INFINITY)
    pacer.cooldown(Float::NAN)
    pacer.cooldown(-10)
    pacer.run { nil }

    expect(sleeps).to eq([])
  end

  # Two real threads with a simulated clock. Request A gets a 429 while B
  # waits for its turn; B must start only when the 30-second cooldown, counted
  # from the 429 at t=6, has passed. With a pacer that only spaced request
  # starts, B would start at t=5, before A's reply arrived.
  it 'starts the next request only after a 429 in flight has set its cooldown' do
    clock = [0.0]
    waiting = Queue.new
    # A wait behind an active request gets the remaining max_wait budget (here
    # close to 1000 s); a timed wait is at most the 30-second cooldown. An
    # early wake, such as the broadcast from A's cooldown, just waits again
    # without moving the simulated clock.
    waiter = lambda do |ready, lock, seconds|
      if seconds > 100
        waiting << true
        ready.wait(lock)
      else
        clock[0] += seconds
      end
    end
    shared = described_class.new(interval: 5, max_wait: 1000, clock: -> { clock.first }, waiter: waiter)
    reply = Queue.new
    in_flight = Queue.new
    first = Thread.new do
      shared.run do
        in_flight << true
        reply.pop
        clock[0] = 6.0
        shared.cooldown(30)
      end
    end
    in_flight.pop # A has started and is waiting for its reply
    second = Thread.new { shared.run { clock.first } }
    waiting.pop # B is waiting while A's request is in flight
    reply << :rate_limited

    expect(second.value).to eq(36.0)
    first.join
  end

  it 'starts a waiting request the interval after the previous finish' do
    clock = [0.0]
    waiting = Queue.new
    # A wait behind an active request gets the remaining max_wait budget (here
    # close to 1000 s); a timed wait is at most the 30-second cooldown. An
    # early wake, such as the broadcast from A's cooldown, just waits again
    # without moving the simulated clock.
    waiter = lambda do |ready, lock, seconds|
      if seconds > 100
        waiting << true
        ready.wait(lock)
      else
        clock[0] += seconds
      end
    end
    shared = described_class.new(interval: 5, max_wait: 1000, clock: -> { clock.first }, waiter: waiter)
    done = Queue.new
    in_flight = Queue.new
    first = Thread.new do
      shared.run do
        in_flight << true
        done.pop
        clock[0] = 1.0
      end
    end
    in_flight.pop
    second = Thread.new { shared.run { clock.first } }
    waiting.pop # B waits while A is in flight
    done << :replied

    expect(second.value).to eq(6.0)
    first.join
  end

  it 'limits the total wait behind an active request' do
    pacer.run do
      expect { pacer.run { raise 'unexpected request' } }.to raise_error(described_class::Busy)
    end
    expect(sleeps).to eq([60.0])
  end

  it 'gives every caller the same shared pacer' do
    expect(described_class.shared).to be(described_class.shared)
  end

  it 'returns at once with the time left when a cooldown is longer than max_wait' do
    pacer.cooldown(86_400)

    expect { pacer.run { raise 'request must not be sent' } }
      .to raise_error(described_class::Busy) { |busy| expect(busy.seconds).to eq(86_400.0) }
    now[0] += 3600
    expect { pacer.run { nil } }
      .to raise_error(described_class::Busy) { |busy| expect(busy.seconds).to eq(82_800.0) }
    expect(sleeps).to eq([])
  end

  it 'waits for a cooldown no longer than max_wait' do
    pacer.cooldown(60)
    pacer.run { nil }

    expect(sleeps).to eq([60.0])
  end

  it 'defers a caller that wakes after the admission deadline' do
    slow = described_class.new(clock: -> { now.first }, waiter: ->(*) { now[0] += 61 })
    slow.run { nil }
    expect { slow.run { raise 'late request' } }.to raise_error(described_class::Busy)
  end

  it 'releases the slot when cancellation arrives just after admission' do
    cancelled = Class.new(StandardError)
    shared = described_class.new(interval: 0, waiter: ->(*) { raise 'slot still busy' })
    interrupted = false
    allow(shared).to receive(:admit).and_wrap_original do |original|
      original.call
      Thread.current.raise(cancelled) unless interrupted
    end

    expect { shared.run { nil } }.to raise_error(cancelled)
    interrupted = true
    expect(shared.run { :next }).to eq(:next)
  end

  it 'keeps at most a one-day hold for an out-of-policy Retry-After' do
    pacer.cooldown(1e9)

    expect { pacer.run { nil } }
      .to raise_error(described_class::Busy) { |busy| expect(busy.seconds).to eq(86_400.0) }
  end
end
