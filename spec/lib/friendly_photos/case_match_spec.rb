# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotos::CaseMatch do
  # Every person, place and event here is made up.
  def matcher(name: 'Jane Roe', city: 'Springfield', state: 'Ohio', year: 2015)
    described_class.new(person: FriendlyPhotos::PersonName.new(name),
                        city: city, state: state, year: year)
  end

  def hit(title: 'Jane Roe', description: nil, page_text: nil)
    FriendlyPhotos::Hit.new(title: title, description: description, page_text: page_text)
  end

  def about(text, **facts)
    matcher(**facts).match?(hit(page_text: text))
  end

  it 'matches a page that gives the name, the city and the year' do
    expect(about('Jane Roe was killed by police in Springfield on April 4, 2015.')).to be(true)
  end

  it 'matches on the state when the city is not given' do
    expect(about('Jane Roe was an Ohio resident who died in 2015.')).to be(true)
  end

  it 'reads the title and the description together' do
    result = hit(title: 'File:Jane_Roe_Springfield.jpg', description: 'Vigil, 2015-04-10')

    expect(matcher.match?(result)).to be(true)
  end

  it 'does not confirm a same-name page about someone else' do
    text = 'Jane Roe (born 1961) is a violinist from Lakewood, Oregon.'

    expect(about(text)).to be(false)
  end

  it 'needs both the place and the year' do
    expect(about('Jane Roe taught in Springfield.')).to be(false)
    expect(about('Jane Roe won a medal in 2015.')).to be(false)
  end

  it 'needs the source text to name the person' do
    result = hit(title: 'Springfield vigil', description: 'Springfield, Ohio, 2015')

    expect(matcher.match?(result)).to be(false)
  end

  it 'does not take a year or a city from inside a longer word or number' do
    expect(about('Jane Roe, Springfield, catalogue number 120159.')).to be(false)
    expect(about('Jane Roe, Springfields, 2015.')).to be(false)
  end

  it 'does not let a name stand in for the city or state it shares a word with' do
    facts = { name: 'John Jackson', city: 'Jackson', state: 'Mississippi' }

    expect(matcher(**facts).match?(hit(title: 'John Jackson', page_text: 'Born 2015.'))).to be(false)
    expect(matcher(**facts).match?(hit(title: 'John Jackson', page_text: 'Mississippi, 2015.'))).to be(true)
  end

  it 'does not take another place whose name contains the city or state' do
    expect(about('Jane Roe, New York, 2015.', city: 'York', state: 'Maine')).to be(false)
    expect(about('Jane Roe, West Virginia, 2015.', city: 'Salem', state: 'Virginia')).to be(false)
    expect(about('Jane Roe, Washington, D.C., 2015.', city: 'Yakima', state: 'Washington')).to be(false)
    expect(about('Jane Roe of York, not New York, 2015.', city: 'York', state: 'Maine')).to be(true)
  end

  it 'leaves out a longer place name that comes twice in a row' do
    york = { city: 'York', state: 'Maine' }

    expect(about('Jane Roe, New York, New York, 2015.', **york)).to be(false)
    expect(about('Jane Roe, West Virginia West Virginia, 2015.', city: 'Salem', state: 'Virginia')).to be(false)
  end

  it 'still matches Washington, D.C. as the case city' do
    facts = { city: 'Washington', state: 'District of Columbia' }

    expect(about('Jane Roe died in Washington, D.C. in 2015.', **facts)).to be(true)
  end

  it 'ignores accents and punctuation in a place name' do
    facts = { city: 'Española', state: 'New Mexico' }

    expect(about('Jane Roe, Espanola, 2015.', **facts)).to be(true)
  end

  it 'confirms nothing when the case has no date or no place' do
    text = 'Jane Roe, Springfield, Ohio, 2015.'

    expect(about(text, year: nil)).to be(false)
    expect(about(text, city: '', state: nil)).to be(false)
  end
end
