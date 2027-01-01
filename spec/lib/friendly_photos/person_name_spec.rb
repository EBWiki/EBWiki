# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotos::PersonName do
  it 'drops accents, punctuation and suffixes' do
    expect(described_class.new("José O’Neil-Smith Jr.").tokens).to eq(%w[jose oneil smith])
  end

  it 'finds first and last name as whole words only' do
    name = described_class.new('Jane Doe')
    expect(name.found_in?('Portrait of Jane A. Doe, 2019')).to be(true)
    expect(name.found_in?('Janet Doerr')).to be(false)
  end

  it 'needs the last name to follow the first within two words' do
    name = described_class.new('Asia Williams')
    expect(name.found_in?('Asia Marie Ann Williams')).to be(true)
    expect(name.found_in?('Map of Asia, drawn by Samuel Williams')).to be(false)
    expect(name.found_in?('Williams Asia')).to be(false)
  end

  it 'never matches a single-word name' do
    expect(described_class.new('Jane').found_in?('Jane Jane')).to be(false)
  end
end
