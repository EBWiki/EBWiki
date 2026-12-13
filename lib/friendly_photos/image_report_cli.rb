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
    RETRIES = 3

    def self.call(argv, out: $stdout, err: $stderr, http: nil)
      new(out: out, err: err, http: http).call(argv)
    end

    def initialize(out:, err:, http:)
      @out = out
      @err = err
      @http = http || HttpClient.new(user_agent: USER_AGENT, retries: RETRIES)
      @failures = FailureTally.new(ErrorReporter.new(logger: Logger.new(@err, level: Logger::ERROR)))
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
      options = { exports: {}, base_urls: {}, workers: 4, out: 'people_images.csv' }
      option_parser(options).parse!(argv)
      raise ArgumentError, 'give at least one --export SOURCE=PATH' if options[:exports].empty?

      options
    end

    def option_parser(options)
      OptionParser.new do |parser|
        source_options(parser, options)
        run_options(parser, options)
      end
    end

    def source_options(parser, options)
      parser.on('--export SOURCE=PATH') { |value| pair(value, options[:exports]) }
      parser.on('--base-url SOURCE=URL') { |value| pair(value, options[:base_urls]) }
    end

    def run_options(parser, options)
      parser.on('--out PATH') { |value| options[:out] = value }
      parser.on('--summary PATH') { |value| options[:summary] = value }
      parser.on('--workers N', Integer) { |value| options[:workers] = value.clamp(1, 8) }
      parser.on('--limit N', Integer) { |value| options[:limit] = value }
    end

    def pair(value, into)
      key, path = value.split('=', 2)
      raise ArgumentError, "expected SOURCE=VALUE, got #{value}" if blank?(key) || blank?(path)

      into[key] = path
    end

    def blank?(value)
      value.to_s.empty?
    end

    def load_records(exports)
      exports.flat_map do |source, path|
        text = File.read(path, encoding: Encoding::UTF_8)
        records = CaseExport.parse(text, source: source)
        expected = CaseExport.expected_count(text)
        if expected && expected != records.size
          @err.puts("warning: #{source} export says #{expected} cases, read #{records.size}")
        end
        records
      end
    end

    def build_report(people, options)
      ImageReport.new(
        search: ReportSearch.new(http: @http, reporter: @failures),
        context: PageContext.new(http: @http, reporter: @failures),
        workers: options[:workers],
        on_row: progress(people.size)
      ).call(people)
    end

    # Prints "done/total" every 100 people, so a long run shows it is moving.
    def progress(total)
      done = 0
      lambda do |_row|
        done += 1
        @err.puts("#{done}/#{total}") if (done % 100).zero?
      end
    end

    def write(options, rows)
      csv = ImageReportCsv.new(base_urls: options[:base_urls]).generate(rows)
      File.write(options[:out], csv, encoding: Encoding::UTF_8)
      counts = ImageReport.counts(rows)
      write_summary(options[:summary], counts)
      @out.puts(JSON.generate(counts))
    end

    # The summary adds why searches failed, counted by provider and reason.
    def write_summary(path, counts)
      reasons = @failures.to_h
      reasons.each { |reason, total| @err.puts("search failed: #{reason} x#{total}") }
      return if path.nil?

      summary = reasons.empty? ? counts : counts.merge('search_failure_reasons' => reasons)
      File.write(path, "#{JSON.pretty_generate(summary)}\n")
    end
  end
end
