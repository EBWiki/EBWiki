# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

# Unit: Handoff calls the header block at most once, and never loses a 429.
RSpec.describe NewsSuggestions::Gdelt::Handoff do
  let(:seen) { NewsSuggestions::Gdelt::SocketLimits::ReplySeen.new(429, '30', 4.0) }

  it 'hands a 429 that never reached the block over at cleanup, with its age' do
    handed = []
    handoff = described_class.new(->(*args) { handed << args })

    handoff.settle(seen, 10.0)

    expect(handed).to eq([[429, { 'retry-after' => ['30'] }, 6.0]])
  end

  it 'does not hand a reply over twice' do
    handed = []
    handoff = described_class.new(->(*args) { handed << args })
    handoff.call(429, { 'retry-after' => ['30'] }, 0.0)

    handoff.settle(seen, 10.0)

    expect(handed.size).to eq(1)
  end

  it 'lets the callback finish, and only then counts it as handed, when the caller is cancelled during it' do
    target = nil
    finished = []
    block = lambda do |*|
      Thread.new { target.raise(Interrupt) }.join
      finished << :hold_set
    end
    handoff = described_class.new(block)
    target = Thread.new { handoff.call(429, {}, 0.0) }
    target.report_on_exception = false

    expect { target.join }.to raise_error(Interrupt)
    expect(finished).to eq([:hold_set])
  end

  it 'counts a callback that raised as not handed, so cleanup tries again' do
    calls = 0
    handoff = described_class.new(lambda do |*|
      calls += 1
      raise 'boom' if calls == 1
    end)

    expect { handoff.call(429, {}, 0.0) }.to raise_error('boom')
    handoff.settle(seen, 10.0)
    expect(calls).to eq(2)
  end

  it 'turns an error after a 429 status line into RateLimitedReply, and leaves others alone' do
    other = NewsSuggestions::Gdelt::SocketLimits::ReplySeen.new(200, nil, nil)

    expect(described_class.broken(EOFError.new, seen, 10.0))
      .to have_attributes(class: NewsSuggestions::Gdelt::HttpClient::RateLimitedReply, retry_after_age: 6.0)
    expect(described_class.broken(EOFError.new, other, 10.0)).to be_a(EOFError)
  end
end
