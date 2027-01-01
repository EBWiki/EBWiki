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

  it 'does not join the names of two people' do
    jane = described_class.new('Jane Doe')

    ['Jane Smith and John Doe', 'Jane Smith & John Doe', 'Jane Smith, John Doe', 'Jane; Doe',
     'Jane Smith / John Doe'].each do |text|
      expect(jane.found_in?(text)).to be(false), text
    end
    expect(jane.found_in?('Rally for Jane A. Doe, 2014')).to be(true)
  end

  it 'keeps the marks that tell names apart outside Latin script' do
    expect(described_class.new('सुनील कुमार').found_in?('सनील कुमार')).to be(false)
    expect(described_class.new('सुनील कुमार').found_in?('सुनील कुमार')).to be(true)
  end
end
