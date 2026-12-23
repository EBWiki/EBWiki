# frozen_string_literal: true

require 'fileutils'
require 'json'
require 'optparse'
require_relative 'sections'
require_relative '../image_fetcher'
require_relative 'image_store'
require_relative 'contact_sheet'
require_relative 'screenshotter'
require_relative '../site_avatar'

module FriendlyPhotos
  module Proof
    # Builds the visual proof for the photo reports: one PNG contact sheet
    # per section, plus a JSON summary of how many photos loaded.
    #
    #   bin/friendly_photos_proof --news data/friendly_photos/news_photos.csv \
    #     --images data/friendly_photos/people_images.csv \
    #     --work tmp/proof --out data/friendly_photos/proof
    class Cli
      USER_AGENT = 'EBWikiPhotos/1.0 (https://ebwiki.org; info@ebwiki.org)'
      OPTIONS = { '--news PATH' => :news, '--images PATH' => :images, '--work DIR' => :work,
                  '--out DIR' => :out }.freeze

      def self.call(argv, out: $stdout, err: $stderr, fetcher: nil, screenshotter: nil)
        new(out: out, err: err, fetcher: fetcher, screenshotter: screenshotter).call(argv)
      end

      def initialize(out:, err:, fetcher:, screenshotter:)
        @out = out
        @err = err
        @fetcher = fetcher || ImageFetcher.new(user_agent: USER_AGENT, retries: 2)
        @screenshotter = screenshotter || Screenshotter.new
      end

      def call(argv)
        options = parse(argv)
        sections = Sections.from_files(news_path: options[:news], image_path: options[:images]).to_a
        summary = sections.to_h { |section| [section.key, build(section, options)] }
        File.write(File.join(options[:out], 'summary.json'), "#{JSON.pretty_generate(summary)}\n")
        @out.puts(JSON.pretty_generate(summary))
        0
      rescue OptionParser::ParseError, ArgumentError, Errno::ENOENT => e
        @err.puts("friendly_photos_proof: #{e.message}")
        2
      end

      private

      def parse(argv)
        options = { work: 'tmp/friendly_photos_proof', out: 'data/friendly_photos/proof' }
        OptionParser.new do |parser|
          OPTIONS.each { |flag, key| parser.on(flag) { |value| options[key] = value } }
        end.parse!(argv)
        raise ArgumentError, 'give --news and --images' unless options[:news] && options[:images]

        FileUtils.mkdir_p([options[:work], options[:out]])
        options
      end

      def build(section, options)
        dir = File.join(options[:work], section.key)
        images = download(section, dir)
        sheet = ContactSheet.new(section, images)
        html = File.join(dir, 'index.html')
        File.write(html, sheet.to_html)
        png = File.join(options[:out], "#{section.key}.png")
        @screenshotter.call(html_path: html, png_path: png,
                            width: sheet.width, height: sheet.height)
        counts(section, images)
      end

      def download(section, dir)
        FileUtils.mkdir_p(dir)
        store = ImageStore.new(fetcher: @fetcher, dir: dir)
        section.people.each_with_index.map { |entry, index| store.fetch(entry, index) }
      end

      # Shown photos that can't fill the 250x250 case picture, or whose size
      # couldn't be read.
      def too_small(images)
        images.count do |image|
          image.file && !(image.image_size && SiteAvatar.fits?(image.image_size))
        end
      end

      def counts(section, images)
        hidden = images.count { |image| image.error == 'not_shown' }
        failed = images.filter_map(&:error).reject { |error| error == 'not_shown' }
        { 'title' => section.title, 'people' => section.people.size,
          'photos_shown' => images.count(&:file), 'too_small' => too_small(images),
          'not_shown' => hidden, 'failed' => failed.tally }
      end
    end
  end
end
