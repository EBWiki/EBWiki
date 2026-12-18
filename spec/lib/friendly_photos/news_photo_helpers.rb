# frozen_string_literal: true

require_relative '../../../lib/friendly_photos/news_photos'

# Shared builders for the news photo report specs.
module NewsPhotoHelpers
  # A news page with share tags. Pass nil to leave a tag out. By default the
  # image caption names Jane Doe, so the page is a sure match for her.
  def article_html(title: 'Jane Doe killed by police in Albany', image: 'https://news.example.com/img/jane-doe.jpg',
                   alt: 'Jane Doe in 2018', description: nil, site: 'Albany News', body: 'Story text.')
    tags = { 'og:title' => title, 'og:image' => image, 'og:image:alt' => alt,
             'og:description' => description, 'og:site_name' => site }
    meta = tags.compact.map { |property, value| %(<meta property="#{property}" content="#{value}">) }.join
    "<html><head><title>Page</title>#{meta}</head><body><p>#{body}</p></body></html>"
  end

  # Answers #get from a table of address => HTML, or => an error code to raise.
  class FakeFetcher
    Page = Struct.new(:url, :body)

    attr_reader :calls

    def initialize(pages)
      @pages = pages
      @calls = []
    end

    def get(url)
      @calls << url
      answer = @pages.fetch(url, 'http_404')
      raise FriendlyPhotos::RequestError, answer if answer.start_with?('http_', 'network_')

      Page.new(url, answer)
    end
  end

  def news_person(urls, name: 'Jane Doe', avatar: nil)
    record = FriendlyPhotos::CaseRecord.new(
      source: 'staging', case_id: 1, slug: name.downcase.tr(' ', '-'), title: name, city: 'Albany',
      state_name: 'New York', date: '2019-05-04', subject_names: [name], avatar: avatar, source_urls: urls
    )
    FriendlyPhotos::Person.new(name: name, cases: [record])
  end

  def no_archive
    ->(_url) {}
  end
end
