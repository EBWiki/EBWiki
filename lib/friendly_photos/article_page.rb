# frozen_string_literal: true

require 'nokogiri'
require 'uri'

module FriendlyPhotos
  # What a news or memorial page says about itself in its share tags: the
  # lead image, its caption, the headline, the site that owns it, the author
  # and the date. Also keeps a slice of the page text for the name check.
  class ArticlePage
    BODY_LIMIT = 20_000
    IMAGE_TAGS = %w[og:image:secure_url og:image twitter:image twitter:image:src].freeze

    attr_reader :url, :image_url, :image_alt, :title, :description, :site_name, :author,
                :published, :body_text

    def self.parse(url, html)
      new(url, Nokogiri::HTML(html.to_s))
    end

    def initialize(url, document)
      @url = url
      @document = document
      @image_url = absolute(meta(*IMAGE_TAGS))
      @image_alt = meta('og:image:alt', 'twitter:image:alt')
      @title = meta('og:title', 'twitter:title') || text_of('title')
      @description = meta('og:description', 'twitter:description', 'description')
      @site_name = meta('og:site_name', 'application-name')
      @author = meta('author', 'article:author', 'byl')
      @published = meta('article:published_time', 'datePublished', 'date', 'pubdate')
      @body_text = page_text
    end

    def image?
      !image_url.nil?
    end

    # The page's owner as a person would name it: the site name it gives,
    # else its web address without "www.".
    def owner
      site_name || host
    end

    def host
      URI(url).host.to_s.delete_prefix('www.')
    rescue URI::Error
      ''
    end

    # Headline, summary and image caption: the text that says who the page
    # and its picture are about.
    def lead_text
      [title, description, image_alt].compact.join(' ')
    end

    private

    def meta(*names)
      names.each do |name|
        node = @document.at_xpath(meta_xpath(name))
        value = clean(node&.[]('content'))
        return value if value
      end
      nil
    end

    def meta_xpath(name)
      quoted = name.include?("'") ? %("#{name}") : "'#{name}'"
      "//meta[@property=#{quoted} or @name=#{quoted} or @itemprop=#{quoted}]"
    end

    def text_of(selector)
      clean(@document.at_css(selector)&.text)
    end

    def page_text
      body = @document.at_css('body')
      return '' if body.nil?

      body.css('script, style, noscript').each(&:remove)
      body.text.split.join(' ')[0, BODY_LIMIT]
    end

    def absolute(value)
      return nil if value.nil?

      address = URI.join(url, value).to_s
      address.match?(%r{\Ahttps?://}i) ? address : nil
    rescue URI::Error
      nil
    end

    def clean(value)
      text = value.to_s.split.join(' ')
      text.empty? ? nil : text
    end
  end
end
