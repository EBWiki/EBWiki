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
    Finding = Struct.new(:page, :article_url, :archive_url, :grade, :order, :image_size,
                         keyword_init: true) do
      def image_url
        page.image_url
      end

      def clean?
        !grade.booking && !grade.scene
      end
    end

    # failures: why pages couldn't be read, counted by reason (http_403 => 2)
    # misses: why pages that were read gave no photo (no_image => 1)
    Result = Struct.new(:findings, :tried, :reached, :failures, :misses, keyword_init: true)

    MAX_LINKS = 6
    GONE = %w[http_404 http_410 network_error].freeze
    # Pages whose share image is rarely a photo of the person, or that need a
    # sign-in to read.
    SKIPPED_HOSTS = /(\A|\.)(facebook|instagram|twitter|x|tiktok|youtube|youtu|linkedin|
                     gofundme|change|scribd|dropbox|drive\.google)\.(com|be|org)\z/ix
    NOT_A_PAGE = /\.(pdf|jpe?g|png|gif|webp|mp4|mov|mp3|docx?|xlsx?)\z/i

    # fetcher: #get(url) -> page with #url and #body, raising RequestError
    # wayback: callable(url) -> archived copy's address or nil
    # sizer: callable(image_url) -> ImageSize or nil; asked only about images
    #        that pass every other check
    def initialize(fetcher:, wayback:, max_links: MAX_LINKS, sizer: nil)
      @fetcher = fetcher
      @wayback = wayback
      @max_links = max_links
      @sizer = sizer
    end

    # Stops at the first sure, clean photo, so most people cost one or two
    # page reads.
    def call(person)
      links = readable_links(person.source_urls).first(@max_links)
      result = Result.new(findings: [], tried: links.size, reached: 0, failures: Hash.new(0),
                          misses: Hash.new(0))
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
      page, archive_url = read(url, result.failures)
      return nil if page.nil?

      result.reached += 1
      size = size_of(match, page)
      finding = finding_for(match.grade(page, size: size), page, url, archive_url, order)
      finding&.image_size = size
      finding ? result.findings << finding : result.misses[match.miss(page, size: size)] += 1
      finding
    end

    # Downloads nothing for an image that fails on its address or the page.
    def size_of(match, page)
      return nil if @sizer.nil? || !match.miss(page).nil?

      @sizer.call(page.image_url)
    end

    def finding_for(grade, page, url, archive_url, order)
      return nil if grade.nil?

      Finding.new(page: page, article_url: url, archive_url: archive_url, grade: grade,
                  order: order)
    end

    # [ArticlePage, archive address or nil], or nil when neither the page nor
    # an archived copy can be read.
    def read(url, failures)
      [parse(url, @fetcher.get(url)), nil]
    rescue RequestError => e
      failures[e.message] += 1
      GONE.include?(e.message) ? read_archived(url, failures) : nil
    rescue StandardError => e
      # One odd page shouldn't stop a run of thousands; the summary counts it.
      failures["unexpected_#{e.class.name}"] += 1
      nil
    end

    def read_archived(url, failures)
      snapshot = @wayback.call(url)
      if snapshot.nil?
        failures['no_archive_copy'] += 1
        return nil
      end

      [parse(url, @fetcher.get(snapshot)), snapshot]
    rescue RequestError => e
      failures["archive_#{e.message}"] += 1
      nil
    end

    # Parsed against the original address, so the owner is the news site and
    # not the archive. The raw ("id_") copy keeps the page's own image address.
    def parse(url, fetched)
      ArticlePage.parse(url, fetched.body)
    rescue ArgumentError, EncodingError
      raise RequestError, 'unreadable_page'
    end
  end
end
