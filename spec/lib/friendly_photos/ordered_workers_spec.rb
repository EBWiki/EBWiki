# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotos::OrderedWorkers do
  it 'returns results in the order of the input, whatever finishes first' do
    workers = described_class.new(count: 4)
    results = workers.map([3, 1, 2, 0]) do |delay|
      sleep(delay * 0.01)
      delay * 10
    end
    expect(results).to eq([30, 10, 20, 0])
  end

  it 'calls on_result once per item' do
    seen = []
    described_class.new(count: 3, on_result: ->(result) { seen << result }).map(1..5) { |n| n }
    expect(seen.sort).to eq([1, 2, 3, 4, 5])
  end

  it 'treats a count below one as one worker' do
    expect(described_class.new(count: 0).map(%w[a b]) { |word| word.upcase }).to eq(%w[A B])
  end

  it 'returns an empty list for no items' do
    expect(described_class.new(count: 2).map([]) { |item| item }).to eq([])
  end
end
