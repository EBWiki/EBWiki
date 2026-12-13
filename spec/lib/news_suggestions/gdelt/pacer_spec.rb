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
end
