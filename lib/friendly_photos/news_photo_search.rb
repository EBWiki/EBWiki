# frozen_string_literal: true

require 'uri'
require_relative 'article_page'
require_relative 'news_match'
require_relative 'request_error'

module FriendlyPhotos
  # Looks for a photo of one person in the news and memorial pages their
  # EBWiki cases already link to. A page that is gone (404, 410, or no
  # longer answering) is read from the Internet Archive's copy instead.
  # Reads only.
  class NewsPhotoSearch
    Finding = Struct.new(:page, :article_url, :archive_url, :grade, :order, keyword_init: true) do
      def image_url
        page.image_url
      end

      def clean?
        !grade.booking && !grade.scene
      end
    end

    Result = Struct.new(:findings, :tried, :reached, keyword_init: true)

    MAX_LINKS = 6
    GONE = %w[http_404 http_410 network_error].freeze
    # Pages whose share image is rarely a photo of the person, or that need a
    # sign-in to read.
    SKIPPED_HOSTS = /(\A|\.)(facebook|instagram|twitter|x|tiktok|youtube|youtu|linkedin|
                     gofundme|change|scribd|dropbox|drive\.google)\.(com|be|org)\z/ix
    NOT_A_PAGE = /\.(pdf|jpe?g|png|gif|webp|mp4|mov|mp3|docx?|xlsx?)\z/i

    # fetcher: #get(url) -> page with #url and #body, raising RequestError
    # wayback: callable(url) -> archived copy's address or nil
    def initialize(fetcher:, wayback:, max_links: MAX_LINKS)
      @fetcher = fetcher
      @wayback = wayback
      @max_links = max_links
    end

    # Stops at the first sure, clean photo, so most people cost one or two
    # page reads.
    def call(person)
      links = readable_links(person.source_urls).first(@max_links)
      result = Result.new(findings: [], tried: links.size, reached: 0)
      match = NewsMatch.new(person)
      links.each_with_index do |url, order|
        finding = visit(match, url, order, result)
        break if finding&.grade&.high? && finding.clean?
      end
      result
    end

    private

    def readable_links(urls)
      urls.select do |url|
        uri = URI(url)
        !uri.host.to_s.match?(SKIPPED_HOSTS) && !uri.path.to_s.match?(NOT_A_PAGE)
      rescue URI::Error
        false
      end
    end

    def visit(match, url, order, result)
      page, archive_url = read(url)
      return nil if page.nil?

      result.reached += 1
      finding = finding_for(match, page, url, archive_url, order)
      result.findings << finding if finding
      finding
    end

    def finding_for(match, page, url, archive_url, order)
      grade = match.grade(page)
      return nil if grade.nil?

      Finding.new(page: page, article_url: url, archive_url: archive_url, grade: grade,
                  order: order)
    end

    # [ArticlePage, archive address or nil], or nil when neither the page nor
    # an archived copy can be read.
    def read(url)
      [parse(url, @fetcher.get(url)), nil]
    rescue RequestError => e
      return nil unless GONE.include?(e.message)

      read_archived(url)
    end

    def read_archived(url)
      snapshot = @wayback.call(url)
      return nil if snapshot.nil?

      [parse(url, @fetcher.get(snapshot)), snapshot]
    rescue RequestError
      nil
    end

    # Parsed against the original address, so the owner is the news site and
    # not the archive. The raw ("id_") copy keeps the page's own image address.
    def parse(url, fetched)
      ArticlePage.parse(url, fetched.body)
    end
  end
end
