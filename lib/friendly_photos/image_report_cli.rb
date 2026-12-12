# frozen_string_literal: true

require 'json'
require 'logger'
require 'optparse'
require_relative '../friendly_photos'

module FriendlyPhotos
  # Command line front end for the people image report. Reads one or more
  # case exports (from friendly_photos:export_cases), searches for a photo of
  # each person without one, and writes a CSV and a JSON summary of counts.
  #
  #   bin/friendly_photos_image_report --export staging=staging.log \
  #     --export production=prod.log --base-url staging=https://staging.ebwiki.org \
  #     --out people_images.csv --summary people_images_summary.json
  class ImageReportCli
    USER_AGENT = 'EBWikiPhotos/1.0 (https://ebwiki.org; info@ebwiki.org)'

    def self.call(argv, out: $stdout, err: $stderr, http: nil)
      new(out: out, err: err, http: http).call(argv)
    end

    def initialize(out:, err:, http:)
      @out = out
      @err = err
      @http = http || HttpClient.new(user_agent: USER_AGENT)
    end

    def call(argv)
      options = parse(argv)
      records = load_records(options[:exports])
      people = PeopleRoster.new(records).to_a
      people = people.first(options[:limit]) if options[:limit]
      rows = build_report(people, options)
      write(options, rows)
      0
    rescue OptionParser::ParseError, ArgumentError => e
      @err.puts("friendly_photos_image_report: #{e.message}")
      2
    end

    private

    def parse(argv)
      options = { exports: {}, base_urls: {}, workers: 4, out: 'people_images.csv', summary: nil, limit: nil }
      OptionParser.new do |parser|
        parser.on('--export SOURCE=PATH') { |value| pair(value, options[:exports]) }
        parser.on('--base-url SOURCE=URL') { |value| pair(value, options[:base_urls]) }
        parser.on('--out PATH') { |value| options[:out] = value }
        parser.on('--summary PATH') { |value| options[:summary] = value }
        parser.on('--workers N', Integer) { |value| options[:workers] = value.clamp(1, 8) }
        parser.on('--limit N', Integer) { |value| options[:limit] = value }
      end.parse!(argv)
      raise ArgumentError, 'give at least one --export SOURCE=PATH' if options[:exports].empty?

      options
    end

    def pair(value, into)
      key, path = value.split('=', 2)
      raise ArgumentError, "expected SOURCE=VALUE, got #{value}" if key.to_s.empty? || path.to_s.empty?

      into[key] = path
    end

    def load_records(exports)
      exports.flat_map do |source, path|
        text = File.read(path)
        records = CaseExport.parse(text, source: source)
        expected = CaseExport.expected_count(text)
        if expected && expected != records.size
          @err.puts("warning: #{source} export says #{expected} cases, read #{records.size}")
        end
        records
      end
    end

    def build_report(people, options)
      reporter = ErrorReporter.new(logger: Logger.new(@err, level: Logger::ERROR))
      done = 0
      ImageReport.new(
        search: ReportSearch.new(http: @http, reporter: reporter),
        context: PageContext.new(http: @http, reporter: reporter),
        workers: options[:workers],
        on_row: lambda do |_row|
          done += 1
          @err.puts("#{done}/#{people.size}") if (done % 100).zero?
        end
      ).call(people)
    end

    def write(options, rows)
      File.write(options[:out], ImageReportCsv.new(base_urls: options[:base_urls]).generate(rows))
      counts = ImageReport.counts(rows)
      File.write(options[:summary], "#{JSON.pretty_generate(counts)}\n") if options[:summary]
      @out.puts(JSON.generate(counts))
    end
  end
end
