# frozen_string_literal: true

require 'json'
require 'optparse'
require_relative '../friendly_photos'
require_relative 'news_photos'

module FriendlyPhotos
  # Command line front end for the news and memorial photo report. Reads
  # case exports that carry each case's source links, looks at those pages
  # for a lead photo of each person without one, and writes a CSV and a JSON
  # summary of counts.
  #
  #   bin/friendly_photos_news_report --export staging=staging.log \
  #     --base-url staging=https://staging.ebwiki.org \
  #     --out news_photos.csv --summary news_photos_summary.json
  class NewsPhotoCli
    USER_AGENT = 'EBWikiPhotos/1.0 (https://ebwiki.org; info@ebwiki.org)'

    # collaborators: fetcher:, http: and image_fetcher:, each replaced in tests
    def self.call(argv, out: $stdout, err: $stderr, **collaborators)
      new(out: out, err: err, **collaborators).call(argv)
    end

    def initialize(out:, err:, fetcher: nil, http: nil, image_fetcher: nil)
      @out = out
      @err = err
      # Two retries: the Internet Archive often drops connections when busy.
      @fetcher = fetcher || PageFetcher.new(user_agent: USER_AGENT, retries: 2)
      @http = http || HttpClient.new(user_agent: USER_AGENT, retries: 2)
      @image_fetcher = image_fetcher || ImageFetcher.new(user_agent: USER_AGENT, retries: 1)
    end

    def call(argv)
      options = parse(argv)
      people = PeopleRoster.new(load_records(options[:exports])).to_a
      people = people.first(options[:limit]) if options[:limit]
      rows = report(options).call(people)
      write(options, rows)
      0
    rescue OptionParser::ParseError, ArgumentError => e
      @err.puts("friendly_photos_news_report: #{e.message}")
      2
    end

    private

    def parse(argv)
      options = { exports: {}, base_urls: {}, workers: 6, out: 'news_photos.csv' }
      option_parser(options).parse!(argv)
      raise ArgumentError, 'give at least one --export SOURCE=PATH' if options[:exports].empty?

      options
    end

    def option_parser(options)
      OptionParser.new do |parser|
        parser.on('--export SOURCE=PATH') { |value| pair(value, options[:exports]) }
        parser.on('--base-url SOURCE=URL') { |value| pair(value, options[:base_urls]) }
        run_options(parser, options)
      end
    end

    def run_options(parser, options)
      parser.on('--out PATH') { |value| options[:out] = value }
      parser.on('--summary PATH') { |value| options[:summary] = value }
      parser.on('--workers N', Integer) { |value| options[:workers] = value.clamp(1, 12) }
      parser.on('--limit N', Integer) { |value| options[:limit] = value }
    end

    def pair(value, into)
      key, path = value.split('=', 2)
      missing = key.to_s.empty? || path.to_s.empty?
      raise ArgumentError, "expected SOURCE=VALUE, got #{value}" if missing

      into[key] = path
    end

    def load_records(exports)
      exports.flat_map { |source, path| CaseExport.read_file(path, source: source, err: @err) }
    end

    def report(options)
      search = NewsPhotoSearch.new(fetcher: @fetcher, wayback: WaybackLookup.new(http: @http),
                                   sizer: ImageSizeProbe.new(fetcher: @image_fetcher))
      NewsPhotoReport.new(search: search, workers: options[:workers], on_row: progress)
    end

    # Prints a count every 100 people, so a long run shows it is moving.
    def progress
      done = 0
      lambda do |_row|
        done += 1
        @err.puts(done.to_s) if (done % 100).zero?
      end
    end

    def write(options, rows)
      File.write(options[:out], NewsPhotoCsv.new(base_urls: options[:base_urls]).generate(rows),
                 encoding: Encoding::UTF_8)
      counts = NewsPhotoReport.counts(rows)
      write_summary(options[:summary], counts, rows)
      @out.puts(JSON.generate(counts))
    end

    # The summary adds why pages couldn't be read, and why pages that were
    # read gave no photo, each counted by reason.
    def write_summary(path, counts, rows)
      failures = NewsPhotoReport.failure_reasons(rows)
      failures.first(10).each { |reason, total| @err.puts("page not read: #{reason} x#{total}") }
      return if path.nil?

      extra = { 'page_failure_reasons' => failures,
                'page_miss_reasons' => NewsPhotoReport.miss_reasons(rows) }
      summary = counts.merge(extra.reject { |_, reasons| reasons.empty? })
      File.write(path, "#{JSON.pretty_generate(summary)}\n")
    end
  end
end
