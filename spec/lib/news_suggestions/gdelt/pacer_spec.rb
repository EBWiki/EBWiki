# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

RSpec.describe NewsSuggestions::Gdelt::Pacer do
  let(:now) { [100.0] }
  let(:sleeps) { [] }
  let(:pacer) do
    described_class.new(interval: 5, clock: -> { now.first },
                        sleeper: lambda { |seconds|
                          sleeps << seconds
                          now[0] += seconds
                        })
  end

  it 'does not wait before the first request' do
    pacer.wait

    expect(sleeps).to eq([])
  end

  it 'waits out the rest of the interval before the next request' do
    pacer.wait
    now[0] += 1.5
    pacer.wait

    expect(sleeps).to eq([3.5])
  end

  it 'does not wait when the interval has already passed' do
    pacer.wait
    now[0] += 9
    pacer.wait

    expect(sleeps).to eq([])
  end

  it 'counts the interval from when the last request was allowed to go' do
    3.times { pacer.wait }

    expect(sleeps).to eq([5.0, 5.0])
  end

  it 'holds the next request for a cooldown counted from when it was set' do
    pacer.wait
    now[0] += 1
    pacer.cooldown(30)
    pacer.wait

    expect(sleeps).to eq([30.0])
  end

  it 'keeps the longer hold when a shorter cooldown follows' do
    pacer.cooldown(30)
    pacer.cooldown(2)
    pacer.wait

    expect(sleeps).to eq([30.0])
  end

  it 'still keeps the interval after a cooldown of zero' do
    pacer.wait
    pacer.cooldown(0)
    pacer.wait

    expect(sleeps).to eq([5.0])
  end

  it 'admits threads that share it one at a time' do
    real = described_class.new(interval: 0.05)
    admitted = Queue.new
    Array.new(4) { Thread.new { admitted << real.wait } }.each(&:join)
    sorted = Array.new(4) { admitted.pop }.sort

    expect(sorted.each_cons(2).map { |a, b| b - a }).to all(be >= 0.0499)
  end

  it 'gives every caller the same shared pacer' do
    expect(described_class.shared).to be(described_class.shared)
  end
end
