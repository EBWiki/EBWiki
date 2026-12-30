# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotos::PersonName do
  it 'keeps letters outside plain English whole' do
    expect(described_class.new('Søren Kjær').tokens).to eq(%w[søren kjær])
    expect(described_class.new('Søren Kjær').found_in?('Portrait of Søren Kjær')).to be(true)
  end

  it 'reads a name written in another script' do
    expect(described_class.new('李 明').found_in?('李 明 portrait')).to be(true)
  end

  it 'still matches a name written with or without accents' do
    expect(described_class.new('José Peña').found_in?('Jose Pena')).to be(true)
  end

  it 'does not join a first name to a later person with the same last name' do
    expect(described_class.new('Jane Doe').found_in?('Jane Smith and John Doe')).to be(false)
  end
end
