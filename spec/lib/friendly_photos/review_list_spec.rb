# frozen_string_literal: true

require 'rails_helper'

RSpec.describe FriendlyPhotos::ReviewList do
  def hit(overrides = {})
    FriendlyPhotos::Hit.new({
      source: 'wikimedia_commons',
      title: 'Jane Roe family portrait',
      image_url: 'https://upload.wikimedia.org/wikipedia/commons/a/ab/Jane_Roe.jpg',
      page_url: 'https://commons.wikimedia.org/wiki/File:Jane_Roe.jpg',
      license: 'CC BY-SA 4.0',
      license_url: 'https://creativecommons.org/licenses/by-sa/4.0/',
      author: 'A. Neighbor',
      description: 'Portrait',
      likely_mugshot: false
    }.merge(overrides))
  end

  def entry(title: 'Jane Roe', name: 'Jane Roe', city: 'Albany')
    described_class::Entry.new(title: title, url: 'https://staging.example.org/cases/jane-roe/friendly_photo',
                               name: name, city: city)
  end

  def list_for(results, per_case: described_class::DEFAULT_PER_CASE, **options)
    searches = []
    search = lambda do |name:, city:|
      searches << [name, city]
      results.fetch(name, [])
    end
    [described_class.new(search: search, per_case: per_case, **options), searches]
  end

  it 'searches each case by its name and city' do
    list, searches = list_for({})
    list.call([entry, entry(title: 'John Doe', name: 'John Doe', city: 'Boston')])

    expect(searches).to eq([['Jane Roe', 'Albany'], ['John Doe', 'Boston']])
  end

  it 'lists each candidate with its source page and rights link' do
    list, = list_for({ 'Jane Roe' => [hit] })
    text = list.call([entry])

    expect(text).to include('Case: [Open photo finder](<https://staging.example.org/cases/jane-roe/friendly_photo>) ' \
                            '· Searched for: Jane Roe, Albany')
    expect(text).to include(
      '1. [Jane Roe family portrait](<https://commons.wikimedia.org/wiki/File:Jane_Roe.jpg>) · ' \
      'wikimedia\_commons · rights: CC BY-SA 4.0 <https://creativecommons.org/licenses/by-sa/4.0/>'
    )
  end

  it 'says none found for a case with no candidates' do
    list, = list_for({})

    expect(list.call([entry])).to include("Searched for: Jane Roe, Albany\n\nNone found.")
  end

  it 'flags a likely booking photo and does not count it as found' do
    list, = list_for({ 'Jane Roe' => [hit(likely_mugshot: true)] })
    text = list.call([entry])

    expect(text).to include('None found.', 'FLAGGED: likely booking photo, do not use')
    expect(text).to include('1 cases searched. 0 with at least one candidate that isn\'t flagged, 1 with none.')
  end

  it 'counts cases with a usable candidate in the heading' do
    list, = list_for({ 'Jane Roe' => [hit] })
    text = list.call([entry, entry(title: 'John Doe', name: 'John Doe')])

    expect(text).to start_with("# Photo candidates for cases with no photo\n")
    expect(text).to include('2 cases searched. 1 with at least one candidate that isn\'t flagged, 1 with none.')
  end

  it 'keeps only the first candidates per case' do
    hits = Array.new(5) { |i| hit(title: "Photo #{i}") }
    list, = list_for({ 'Jane Roe' => hits }, per_case: 2)
    text = list.call([entry])

    expect(text).to include('1. [Photo 0]', '2. [Photo 1]')
    expect(text).not_to include('Photo 2')
  end

  it 'does not link a source page outside the allowed hosts' do
    list, = list_for({ 'Jane Roe' => [hit(page_url: 'https://example.com/jane')] })

    expect(list.call([entry])).to include('1. Jane Roe family portrait (no source page)')
  end

  it 'links allowed source pages with unmatched parentheses' do
    url = 'https://commons.wikimedia.org/wiki/File:Jane_(portrait.jpg'
    list, = list_for({ 'Jane Roe' => [hit(page_url: url)] })

    expect(list.call([entry])).to include("[Jane Roe family portrait](<#{url}>)")
  end

  it 'preserves entity-shaped URL segments verbatim in terminal output' do
    url = 'https://commons.wikimedia.org/wiki/File:Alice&amp;Bob.jpg'
    list, = list_for({ 'Jane Roe' => [hit(page_url: url)] }, format: :terminal)
    text = list.call([entry])

    expect(text).to include("(<#{url}>)")
    expect(text).not_to include('File:Alice&amp;amp;Bob.jpg')
  end

  it 'escapes entity-shaped URL segments in Markdown links by default' do
    url = 'https://commons.wikimedia.org/wiki/File:Alice&amp;Bob.jpg'
    list, = list_for({ 'Jane Roe' => [hit(page_url: url)] })

    expect(list.call([entry])).to include('File:Alice&amp;amp;Bob.jpg')
  end

  it 'escapes entity-shaped segments in the rights link for Markdown only' do
    url = 'https://creativecommons.org/licenses/by-sa/4.0/?a=1&amp;b=2'
    portrait = hit(license_url: url)
    markdown, = list_for({ 'Jane Roe' => [portrait] })
    terminal, = list_for({ 'Jane Roe' => [portrait] }, format: :terminal)

    expect(markdown.call([entry])).to include('<https://creativecommons.org/licenses/by-sa/4.0/?a=1&amp;amp;b=2>')
    expect(terminal.call([entry])).to include("<#{url}>")
  end

  it 'prints a plain ampersand in a source URL as is' do
    url = 'https://commons.wikimedia.org/w/index.php?title=File:Jane.jpg&oldid=12'
    list, = list_for({ 'Jane Roe' => [hit(page_url: url)] })

    text = list.call([entry])
    expect(text).to include("(<#{url}>)")
    expect(text).not_to include('&amp;')
  end

  it 'preserves a trailing hash in the case title' do
    list, = list_for({})

    expect(list.call([entry(title: 'Jane Roe #')])).to include('## Jane Roe \#')
  end

  it 'removes control characters from license labels' do
    list, = list_for({ 'Jane Roe' => [hit(license: "CC\u0007 BY")] })
    text = list.call([entry])

    expect(text).to include('rights: CC BY')
    expect(text).not_to include("\u0007")
  end

  it 'escapes Markdown punctuation in external labels without breaking the source link' do
    portrait = hit(title: 'Trailing slash' + "\\", license: '[CC BY](https://example.org)')
    list, = list_for({ 'Jane Roe' => [portrait] })
    text = list.call([entry])

    expect(text).to include("[Trailing slash\\\\](<#{portrait.page_url}>)")
    expect(text).to include('rights: \[CC BY\](https\://example.org)')
  end

  it 'says when no rights were recorded' do
    list, = list_for({ 'Jane Roe' => [hit(license: '', license_url: 'javascript:alert(1)')] })
    text = list.call([entry])

    expect(text).to include('rights: not recorded')
    expect(text).not_to include('javascript')
  end

  it 'does not list the Wikipedia page image placeholder as rights' do
    page_image = hit(source: 'wikipedia', license: 'Wikipedia page image', license_url: nil)
    list, = list_for({ 'Jane Roe' => [page_image] })
    text = list.call([entry])

    expect(text).to include('wikipedia · rights: not recorded')
    expect(text).not_to include('Wikipedia page image')
  end

  it 'strips markup, brackets and table pipes from outside text' do
    title = '<b>Jane</b> [portrait] | 2019'
    list, = list_for({ 'Jane Roe' => [hit(title: title)] })

    expect(list.call([entry(title: 'Jane | Roe')])).to include('## Jane Roe', '[Jane (portrait) 2019]')
  end
end
