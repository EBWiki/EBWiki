# frozen_string_literal: true

require 'uri'

module ShootingRecords
  # One row of supplied shooting data, with the reasons it can't be used.
  class Record
    COLUMNS = %w[name date city state age source_url source_title].freeze
    # A spreadsheet can run a cell that starts with one of these as a formula.
    FORMULA_START = /\A[=+\-@\t\r]/

    attr_reader :line, :date

    def initialize(row, line:, today: Date.current)
      @values = COLUMNS.index_with { |column| row[column].to_s.strip }
      @line = line
      @today = today
      @date = parse_date
    end

    %w[name city age source_url source_title].each do |column|
      define_method(column) { @values[column] }
    end

    def state_code
      @values['state'].upcase
    end

    def state
      return @state if defined?(@state)

      @state = State.find_by(ansi_code: state_code)
    end

    def normalized_name
      Name.normalize(name)
    end

    def errors
      @errors ||= [*presence_errors, *formula_errors, *date_errors, *state_errors, *age_errors,
                   *url_errors]
    end

    def valid?
      errors.empty?
    end

    def to_h
      @values.merge('state' => state_code)
    end

    private

    def parse_date
      return nil unless @values['date'].match?(/\A\d{4}-\d{2}-\d{2}\z/)

      Date.iso8601(@values['date'])
    rescue Date::Error
      nil
    end

    def presence_errors
      errors = %w[name city source_url].filter_map do |field|
        "#{field} is blank" if public_send(field).blank?
      end
      errors << 'name has no letters or digits' if name.present? && normalized_name.empty?
      errors
    end

    def formula_errors
      %w[name city source_title].filter_map do |field|
        next unless public_send(field).match?(FORMULA_START)

        "#{field} starts with a spreadsheet formula character"
      end
    end

    def date_errors
      return ["date '#{@values['date']}' is not YYYY-MM-DD"] if date.nil?
      return ["date #{date} is before #{EARLIEST_DATE}"] if date < EARLIEST_DATE
      return ["date #{date} is in the future"] if date > @today

      []
    end

    def state_errors
      state ? [] : ["state '#{state_code}' is not a known two-letter code"]
    end

    def age_errors
      age.blank? || age.match?(/\A\d{1,3}\z/) ? [] : ["age '#{age}' is not a whole number"]
    end

    def url_errors
      return [] if source_url.blank? || web_address?(source_url)

      ["source_url '#{source_url}' is not an http(s) address"]
    end

    def web_address?(value)
      uri = URI.parse(value)
      uri.is_a?(URI::HTTP) && uri.host.to_s.include?('.') && !value.match?(/\s/)
    rescue URI::InvalidURIError
      false
    end
  end
end
