# frozen_string_literal: true

require 'rails_helper'
require 'news_suggestions'

RSpec.describe NewsSuggestions::Ranker do
  let(:profile) do
    NewsSuggestions::CaseProfile.new(
      case_id: 1, names: ['Tamir Rice'], city: 'Cleveland', state_name: 'Ohio',
      incident_date: Date.new(2014, 11, 22), agency_names: [],
      linked_url_keys: ['already.example/story']
    )
  end

  def candidate(url, title, published_on = '2014-11-25')
    NewsSuggestions::Candidate.from_h(url: url, title: title, published_on: published_on)
  end

  it 'ranks full-name matches by score and keeps the reasons' do
    suggestions = described_class.new.call(profile, [
      candidate('https://a.example/1', 'Tamir Rice shot in Ohio'),
      candidate('https://b.example/2', 'Tamir Rice shot in Cleveland, Ohio')
    ])

    expect(suggestions.map { |s| s.candidate.url }).to eq(%w[https://b.example/2 https://a.example/1])
    expect(suggestions.first.points).to eq(70)
    expect(suggestions.first.reasons).to include('city: Cleveland')
  end

  it 'drops articles the case already links, in any form of the address' do
    suggestions = described_class.new.call(profile, [
      candidate('https://www.already.example/story/?utm_source_platform=feed',
                'Tamir Rice shot in Cleveland')
    ])

    expect(suggestions).to be_empty
  end

  it 'keeps one suggestion for duplicate addresses' do
    suggestions = described_class.new.call(profile, [
      candidate('https://a.example/1', 'Tamir Rice shot in Cleveland'),
      candidate('http://www.a.example/1/', 'Tamir Rice shot in Cleveland')
    ])

    expect(suggestions.size).to eq(1)
  end

  it 'keeps the higher-scoring of two qualifying matches for a shared URL in either order' do
    weaker = candidate('https://a.example/1', 'Tamir Rice shot in Cleveland')
    stronger = candidate('http://www.a.example/1/', 'Tamir Rice shot in Cleveland, Ohio')
    ranker = described_class.new
    scorer = NewsSuggestions::Scorer.new

    expect([weaker, stronger].map { |c| scorer.call(profile, c).points }).to eq([65, 70])
    expect(ranker.call(profile, [weaker, stronger]).map(&:candidate)).to eq([stronger])
    expect(ranker.call(profile, [stronger, weaker]).map(&:candidate)).to eq([stronger])
  end

  it 'drops an article about a town that shares the name, in both city-state forms' do
    john_day = profile.with(names: ['John Day'], city: 'John Day', state_name: 'Oregon')
    forms = ['John Day, OR, council approves budget as Oregon officials look on',
             'John Day, Oregon, council approves budget as Oregon officials look on']

    forms.each do |title|
      expect(described_class.new.call(john_day, [candidate('https://a.example/1', title)])).to be_empty
    end
  end

  it 'drops an article that names a longer name starting with the case name' do
    longer = candidate('https://a.example/1', 'Tamir Rice Jones wins a swim meet in Cleveland', nil)

    expect(described_class.new.call(profile, [longer])).to be_empty
  end

  it 'requires corroborating context even when the full name and date score enough' do
    unrelated = candidate('https://a.example/1', 'Tamir Rice wins a swim meet in Florida')

    expect(described_class.new.call(profile, [unrelated])).to be_empty
  end

  it 'requires a location mention outside the full name' do
    washington = profile.with(names: ['Anthony Washington'], city: 'Seattle', state_name: 'Washington')
    unrelated = candidate('https://a.example/1', 'Anthony Washington wins a swim meet in Florida')
    related = candidate('https://b.example/2', 'Anthony Washington shot in Washington')

    expect(described_class.new.call(washington, [unrelated, related]).map(&:candidate)).to eq([related])
  end

  it 'does not join title and snippet words into a location' do
    kansas_city = profile.with(names: ['John Doe'], city: 'Kansas City', state_name: nil)
    article = NewsSuggestions::Candidate.from_h(
      url: 'https://a.example/1', title: 'John Doe visits family in Kansas',
      snippet: 'City officials confirmed another event', published_on: '2014-11-25'
    )

    expect(described_class.new.call(kansas_city, [article])).to be_empty
  end

  it 'keeps matches for non-Latin names and titles supplied in another encoding' do
    unicode = profile.with(names: ['李明'])
    latin = profile.with(names: ['Zoë Washington'])
    chinese = candidate('https://a.example/1', '李明 shot in Cleveland')
    latin1 = candidate('https://b.example/2', 'Zoë Washington shot in Cleveland'.encode(Encoding::ISO_8859_1))

    expect(described_class.new.call(unicode, [chinese]).map(&:candidate)).to eq([chinese])
    expect(described_class.new.call(latin, [latin1]).map(&:candidate)).to eq([latin1])
  end

  it 'never suggests an article without the full name, however many other details match' do
    suggestions = described_class.new.call(profile, [
      candidate('https://a.example/1', 'Rice family in Cleveland, Ohio')
    ])

    expect(suggestions).to be_empty
  end

  it 'does not match the start of a longer name written in Chinese' do
    unicode = profile.with(names: ['李明'])
    article = candidate('https://a.example/1', '李明华 shot in Cleveland')

    expect(described_class.new.call(unicode, [article])).to be_empty
  end

  it 'requires a separate personal mention when the agency name includes the full name' do
    john_day = profile.with(names: ['John Day'], city: 'John Day',
                            agency_names: ['John Day Police Department'])
    agency_only = candidate('https://a.example/1', 'John Day Police Department announces road closures')
    separate_name = candidate('https://a.example/2', 'John Day killed by John Day Police Department')
    suggestions = described_class.new.call(john_day, [agency_only, separate_name])

    expect(suggestions.map(&:candidate)).to eq([separate_name])
  end

  it 'recognizes a punctuation break after an accented name but rejects a glued agency name' do
    accented = profile.with(names: ['José León'], agency_names: ['Jose Leon Police Department'])
    personal = candidate('https://a.example/1', 'ﬂash: José León, Police Department in Cleveland')
    agency = candidate('https://a.example/2', 'José León-Police Department in Cleveland')

    expect(described_class.new.call(accented, [personal, agency]).map(&:candidate)).to eq([personal])
  end

  it 'still suggests a full match dated one day before the incident' do
    suggestions = described_class.new.call(profile, [
      candidate('https://a.example/1', 'Tamir Rice shot in Cleveland, Ohio', '2014-11-21')
    ])

    expect(suggestions.map(&:points)).to eq([60])
  end

  it 'leaves out low scores and invalid addresses' do
    suggestions = described_class.new.call(profile, [
      candidate('https://a.example/1', 'Tamir Rice', '2013-01-01'),
      candidate('not a url', 'Tamir Rice shot in Cleveland'),
      candidate('http:///story', 'Tamir Rice shot in Cleveland', '2014-11-22')
    ])

    expect(suggestions).to be_empty
  end

  it 'skips a result with broken bytes in its address and keeps the rest of the batch' do
    broken = ->(text) { (+text).force_encoding(Encoding::UTF_8) }
    suggestions = described_class.new.call(profile, [
      candidate(broken.call("https://a.example/\xFF"), 'Tamir Rice shot in Cleveland'),
      candidate('https://b.example/2', broken.call("Tamir Rice \xFF shot in Cleveland")),
      candidate('https://c.example/3', 'Tamir Rice shot in Cleveland'.b)
    ])

    expect(suggestions.map { |s| s.candidate.url }).to eq(%w[https://b.example/2 https://c.example/3])
  end

  it 'returns at most the limit, newest first on equal scores' do
    candidates = (1..5).map do |day|
      candidate("https://a.example/#{day}", 'Tamir Rice shot in Cleveland', "2014-12-0#{day}")
    end

    suggestions = described_class.new(limit: 2).call(profile, candidates)

    expect(suggestions.map { |s| s.candidate.url }).to eq(%w[https://a.example/5 https://a.example/4])
  end

  it 'returns at most three suggestions by default' do
    candidates = (1..5).map do |day|
      candidate("https://a.example/#{day}", 'Tamir Rice shot in Cleveland', "2014-12-0#{day}")
    end

    expect(described_class.new.call(profile, candidates).size).to eq(3)
  end

  it 'keeps a score of exactly 50 and drops one just below it' do
    in_text = lambda do |url, snippet|
      NewsSuggestions::Candidate.from_h(url: url, title: 'Local news', snippet: snippet)
    end
    at_minimum = in_text.call('https://a.example/1', 'Tamir Rice shot in Cleveland, Ohio')
    below = in_text.call('https://a.example/2', 'Tamir Rice shot in Cleveland')
    suggestions = described_class.new.call(profile, [at_minimum, below])

    expect(suggestions.map { |s| [s.candidate, s.points] }).to eq([[at_minimum, 50]])
  end

  it 'does not combine two different misleading mentions into one name match' do
    article = candidate('https://a.example/1', 'Tamir Rice-Jones and Tamir Rices compete in Cleveland', nil)

    expect(described_class.new.call(profile, [article])).to be_empty
  end

  it 'reads a name without a comma as a person even when it matches the city and state' do
    gary = profile.with(names: ['Gary Indiana'], city: 'Gary', state_name: 'Indiana')
    article = candidate('https://a.example/1', 'Gary Indiana killed in Gary, Indiana')
    suggestions = described_class.new.call(gary, [article])

    expect(suggestions.map(&:candidate)).to eq([article])
    expect(suggestions.first.reasons).to include('full name in title: Gary Indiana', 'city: Gary', 'state: Indiana')
  end

  it 'keeps a city named like the person as place evidence' do
    john_day = profile.with(names: ['John Day'], city: 'John Day', state_name: 'Oregon')
    article = candidate('https://a.example/1', 'John Day killed near John Day, Oregon', nil)
    suggestions = described_class.new.call(john_day, [article])

    expect(suggestions.map(&:points)).to eq([60])
    expect(suggestions.first.reasons).to include('city: John Day', 'state: Oregon')
  end

  it 'distinguishes a city after a preposition from a separate personal mention' do
    town = profile.with(names: ['John Day'], city: 'John Day', state_name: 'Oregon')
    roads = candidate('https://a.example/1',
                      'Road closures in John Day through Friday, Oregon officials say')
    person = candidate('https://a.example/2', 'John Day injured in John Day, Oregon')

    expect(described_class.new.call(town, [roads, person]).map(&:candidate)).to eq([person])
  end

  it 'keeps slash-separated agency words together' do
    town = profile.with(names: ['John Day'], agency_names: ['John Day Police/Fire Department'])
    article = candidate('https://a.example/1',
                        'John Day Police/Fire Department announces changes in Cleveland')

    expect(described_class.new.call(town, [article])).to be_empty
  end

  it 'keeps names within a line' do
    article = candidate('https://a.example/1',
                        "Police interviewed Tamir\nRice farmers protest in Cleveland")

    expect(described_class.new.call(profile, [article])).to be_empty
  end

  it 'does not find a name inside a longer name joined by an apostrophe' do
    neil = profile.with(names: ['Neil Smith'])
    articles = ['Shaun O’Neil Smith wins election in Cleveland', "Shaun O'Neil Smith wins election in Cleveland",
                'Shaun OʼNeil Smith wins election in Cleveland']
               .each_with_index.map do |title, index|
      candidate("https://a.example/#{index}", title)
    end

    expect(described_class.new.call(neil, articles)).to be_empty
  end

  it 'still finds a possessive name and a name written with initials' do
    initials = profile.with(names: ['J.R. Smith'])
    possessive = candidate('https://a.example/1', 'Tamir Rice’s family speaks in Cleveland')
    with_initials = candidate('https://a.example/2', 'J. R. Smith shot in Cleveland')

    expect(described_class.new.call(profile, [possessive]).map(&:candidate)).to eq([possessive])
    expect(described_class.new.call(initials, [with_initials]).map(&:candidate)).to eq([with_initials])
  end

  it 'does not join name words across a sentence break or a comma' do
    articles = [
      candidate('https://a.example/1', 'Police met Tamir. Rice farmers protest in Cleveland'),
      candidate('https://a.example/2', 'Tamir, Rice and Ohio pass a budget in Cleveland')
    ]

    expect(described_class.new.call(profile, articles)).to be_empty
  end

  it 'does not read a name inside a longer agency name as the person' do
    john_day = profile.with(names: ['John Day'], city: '', state_name: 'Oregon',
                            agency_names: ['Historic John Day Police Department'])
    agency_only = candidate('https://a.example/1', 'Historic John Day Police Department reopens in Oregon')

    expect(described_class.new.call(john_day, [agency_only])).to be_empty
  end

  it 'reads text that arrives tagged as binary as UTF-8' do
    latin = profile.with(names: ['Zoë Washington'])
    unicode = profile.with(names: ['李明'])
    accented = candidate('https://a.example/1', 'Zoë Washington shot in Cleveland'.b)
    chinese = candidate('https://a.example/2', '李明 shot in Cleveland'.b)

    expect(described_class.new.call(latin, [accented]).map(&:candidate)).to eq([accented])
    expect(described_class.new.call(unicode, [chinese]).map(&:candidate)).to eq([chinese])
  end

  it 'drops an article the case already links when the address has dot segments' do
    article = candidate('https://already.example/news/../story', 'Tamir Rice shot in Cleveland')

    expect(described_class.new.call(profile, [article])).to be_empty
  end

  it 'does not count a personal mention as agency evidence too' do
    accented = profile.with(names: ['José León'], agency_names: ['Jose Leon Police Department'])
    article = candidate('https://a.example/1', 'José León, Police Department in Cleveland')
    suggestions = described_class.new.call(accented, [article])

    expect(suggestions.first.reasons).to include('full name in title: José León', 'city: Cleveland')
    expect(suggestions.first.reasons.grep(/\Aagency/)).to be_empty
  end
end
