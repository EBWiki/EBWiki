# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotos::PlainText do
  it 'removes tags and collapses the space they leave' do
    text = described_class.strip("  <b>County</b>\n<i>archive</i>  ")

    expect(text).to eq('County archive')
  end

  it 'decodes a character reference before the booking words are read' do
    expect(described_class.strip('County booking&#32;photo')).to eq('County booking photo')
    expect(described_class.strip('County booking&amp;#32;photo')).to eq('County booking photo')
  end

  it 'leaves a long run of angle brackets as text when no tag closes' do
    marks = '<' * 40

    expect(described_class.strip("#{marks}portrait")).to eq("#{marks}portrait")
  end
end
