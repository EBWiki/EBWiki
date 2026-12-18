# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

RSpec.describe NewsSuggestions::Scorer do
  let(:profile) do
    NewsSuggestions::CaseProfile.new(
      case_id: 1, names: ['Tamir Rice'], city: 'Cleveland', state_name: 'Ohio',
      incident_date: Date.new(2014, 11, 22), agency_names: ['Cleveland Division of Police'],
      linked_url_keys: []
    )
  end

  def candidate(title:, snippet: '', published_on: nil)
    NewsSuggestions::Candidate.from_h(
      url: 'https://example.com/a', title: title, snippet: snippet, published_on: published_on
    )
  end

  def score(**)
    described_class.new.call(profile, candidate(**))
  end

  it 'keeps the person in a shot-at phrase even when the town shares the name' do
    town = profile.with(names: ['John Day'], city: 'John Day', state_name: 'Oregon')
    article = candidate(title: 'Police shot at John Day in Oregon')

    expect(described_class.new.call(town, article)).to be_name_match
  end

  it 'recognizes agency ordinals with adjacent digits and letters' do
    precinct = profile.with(agency_names: ['NYPD 73rd Precinct'])
    article = candidate(title: 'Tamir Rice and NYPD 73rd Precinct')

    expect(described_class.new.call(precinct, article).reasons).to include('agency: NYPD 73rd Precinct')
  end

  it 'does not join city words across sentences' do
    kansas = profile.with(city: 'Kansas City')
    article = candidate(title: 'Tamir Rice wins in Kansas. City officials respond.')

    expect(described_class.new.call(kansas, article).reasons).not_to include('city: Kansas City')
  end

  it 'matches final sigma across letter cases' do
    greek = profile.with(names: ['Νίκος Παπάς'])
    article = candidate(title: 'ΝΊΚΟΣ ΠΑΠΆΣ in Cleveland')

    expect(described_class.new.call(greek, article)).to be_name_match
  end

  it 'scores a full match in the title with every reason listed' do
    result = score(
      title: 'Tamir Rice, 12, shot by Cleveland police',
      snippet: 'The Cleveland Division of Police said ... in Ohio',
      published_on: '2014-11-24'
    )

    expect(result.points).to eq(85)
    expect(result.reasons).to eq(
      ['full name in title: Tamir Rice', 'city: Cleveland', 'state: Ohio',
       'agency: Cleveland Division of Police', 'published 2 days after the incident']
    )
    expect(result.name_match?).to be(true)
  end

  it 'scores a name found only in the text lower than one in the title' do
    in_text = score(title: 'Boy shot in park', snippet: 'Tamir Rice was 12')
    in_title = score(title: 'Tamir Rice shot in park')

    expect(in_text.points).to be < in_title.points
    expect(in_text.reasons).to include('full name in text: Tamir Rice')
  end

  it 'gives a surname alone only a few points and no name match' do
    result = score(title: 'Condoleezza Rice speaks in Cleveland')

    expect(result.reasons).to include('surname only: Rice')
    expect(result.name_match?).to be(false)
    expect(result.points).to eq(25)
  end

  it 'requires location evidence outside all overlapping full names' do
    overlapping = profile.with(names: ['John Paul', 'Paul Washington'], city: 'Washington')
    name_only = candidate(title: 'John Paul Washington wins a swimming medal')
    separate_place = candidate(title: 'John Paul Washington spoke at an event in Washington')

    expect(described_class.new.call(overlapping, name_only).context_match).to be(false)
    expect(described_class.new.call(overlapping, separate_place).context_match).to be(true)
  end

  it 'does not read the start of a longer hyphenated name as the full name' do
    longer = score(title: 'Tamir Rice-Jones wins swim meet in Cleveland')
    prefixed = score(title: 'Ana-Tamir Rice wins swim meet in Cleveland')
    possessive = score(title: "Tamir Rice's family speaks in Cleveland")

    expect([longer, prefixed].map(&:name_match?)).to eq([false, false])
    expect(longer.points).to eq(25)
    expect(possessive.reasons).to include('full name in title: Tamir Rice')
  end

  it 'does not read the front of a longer space-separated name as the full name' do
    longer = score(title: 'Tamir Rice Jones wins a swim meet in Cleveland')
    standalone = score(title: 'Tamir Rice was shot in Cleveland')
    named_after = score(title: 'The Tamir Rice Foundation opens a center in Cleveland')

    expect(longer.name_match?).to be(false)
    expect(longer.points).to eq(25)
    expect(standalone.reasons).to include('full name in title: Tamir Rice')
    expect(named_after.reasons).to include('full name in title: Tamir Rice')
  end

  it 'keeps full-name matches in title-case headlines, where capitals say nothing' do
    expect(score(title: 'Tamir Rice Shot By Police In Cleveland')).to be_name_match
  end

  it 'does not count a state used as another person\'s surname as location evidence' do
    seattle = profile.with(names: ['John Doe'], city: 'Seattle', state_name: 'Washington',
                           agency_names: [])
    surname = candidate(title: 'John Doe beats Anthony Washington at a swim meet in Florida',
                        published_on: '2014-11-25')
    place = candidate(title: 'John Doe was shot by police in Washington',
                      published_on: '2014-11-25')

    expect(described_class.new.call(seattle, surname).reasons).not_to include('state: Washington')
    expect(described_class.new.call(seattle, surname).context_match).to be(false)
    expect(described_class.new.call(seattle, place).reasons).to include('state: Washington')
  end

  it 'keeps the period in a name abbreviation such as "St."' do
    st_john = profile.with(names: ['Mary St. John'])
    article = candidate(title: 'Mary St. John injured in Cleveland')
    broken = candidate(title: 'Fields of Tamir. Rice prices rise in Cleveland')

    expect(described_class.new.call(st_john, article).reasons)
      .to include('full name in title: Mary St. John')
    expect(score(title: broken.title).name_match?).to be(false)
  end

  it 'reads "City, ST" with a capitalized postal code as a place, and lowercase "or" as a word' do
    john_day = profile.with(names: ['John Day'], city: 'John Day', state_name: 'Oregon')
    postal = candidate(title: 'John Day, OR, council approves budget as Oregon officials look on')
    word = candidate(title: 'John Day, or his brother, was shot near the Oregon line')

    expect(described_class.new.call(john_day, postal).name_match?).to be(false)
    expect(described_class.new.call(john_day, word).reasons).to include('full name in title: John Day')
  end

  it 'reads "City, State" as a place when the person shares the city name' do
    john_day = profile.with(names: ['John Day'], city: 'John Day', state_name: 'Oregon')
    place = candidate(title: 'John Day, Oregon, opens a new library', published_on: '2014-12-01')
    person = candidate(title: 'John Day of John Day, Oregon, killed by police')

    expect(described_class.new.call(john_day, place).name_match?).to be(false)
    expect(described_class.new.call(john_day, place).points).to eq(40)
    expect(described_class.new.call(john_day, place).reasons).to include('city: John Day', 'state: Oregon')
    expect(described_class.new.call(john_day, person).reasons)
      .to include('full name in title: John Day')
  end

  it 'takes points away from an article dated before the incident' do
    result = score(title: 'Tamir Rice wins school award', published_on: '2013-05-01')

    expect(result.points).to eq(10)
    expect(result.reasons).to include('published 570 days before the incident')
  end

  it 'neither rewards nor penalizes an article dated a day or two early' do
    result = score(title: 'Tamir Rice shot in Cleveland', published_on: '2014-11-21')

    expect(result.points).to eq(55)
    expect(result.reasons.grep(/published/)).to be_empty
  end

  it 'adds nothing for an article more than a year after the incident' do
    result = score(title: 'Tamir Rice', published_on: '2020-01-01')
    expect(result.points).to eq(40)
  end

  it 'scores an unrelated article at zero' do
    result = score(title: 'Weather in Miami')
    expect(result.points).to eq(0)
    expect(result.reasons).to be_empty
  end
end
