# frozen_string_literal: true

# Writes and reads dates in the visitor's browser language order. Stored dates are untouched.
class VisitorDates
  # How a numeric date is written and typed.
  NUMBERS = {
    'mdy' => { date: '%m/%d/%Y', picker: 'MM/DD/YYYY' },
    'dmy' => { date: '%d/%m/%Y', picker: 'DD/MM/YYYY' },
    'ymd' => { date: '%Y-%m-%d', picker: 'YYYY-MM-DD' }
  }.freeze
  # How a long date and the time beside it are written.
  WORDS = {
    'mdy' => { long: '%B %-d, %Y', clock: '%-l:%M %p', seconds: '%-l:%M:%S %p',
               stamp: '%A, %b %-d, %Y at %-l:%M %p' },
    'dmy' => { long: '%-d %B %Y', clock: '%H:%M', seconds: '%H:%M:%S', stamp: '%A, %-d %b %Y at %H:%M' },
    'ymd' => { long: '%Y %B %-d', clock: '%H:%M', seconds: '%H:%M:%S', stamp: '%A, %Y %b %-d at %H:%M' }
  }.freeze
  LANGUAGE_TAG = /\A
    (?<language>[a-z]{2,8})(?:-[a-z]{3}){0,3}
    (?:-(?<script>[a-z]{4}))?
    (?:-(?<region>[a-z]{2}|\d{3}))?
    (?:-(?:[a-z0-9]{5,8}|\d[a-z0-9]{3}))*
    (?:-[a-wyz0-9](?:-[a-z0-9]{2,8})+)*
    (?:-x(?:-[a-z0-9]{1,8})+)?
  \z/ix
  QUALITY = /\Aq=(0(\.\d{0,3})?|1(\.0{0,3})?)\z/i
  NUMERIC_DATE = %r{\A(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4})\z}
  ISO_DATE = /\A\d{4}-\d{1,2}-\d{1,2}\z/
  WRITTEN_DATE = /\A(\d{1,2} )?[a-z]{3,}\.? (\d{1,2},? )?\d{4}\z/i

  attr_reader :order, :long_order

  def self.from_header(accept_language)
    full_tag = preferred_tag(accept_language).to_s
    tag = LANGUAGE_TAG.match(full_tag)
    return new('mdy') unless tag

    language = tag[:language].downcase
    script = tag[:script]&.capitalize
    region = tag[:region]&.upcase
    new(numeric_order(full_tag, language, script, region),
        LocaleDateOrder.long(language, script, region))
  end

  def self.numeric_order(full_tag, language, script, region)
    numeric = LocaleDateOrder.numeric(language, script, region)
    full_tag.downcase.include?('u-ca-iso8601') ? 'ymd' : numeric
  end

  def self.preferred_tag(accept_language)
    weighted = accept_language.to_s.split(',').filter_map { |entry| weighted_tag(entry) }
    weighted.each_with_index.min_by { |(_tag, weight), index| [-weight, index] }&.dig(0, 0)
  end

  def self.weighted_tag(entry)
    tag, *params = entry.split(';', -1).map(&:strip)
    return unless LANGUAGE_TAG.match?(tag.to_s)

    weight = weight_of(params)
    [tag, weight] if weight&.positive?
  end

  def self.weight_of(params)
    return 1.0 if params.empty?

    params.first[2..].to_f if params.one? && QUALITY.match?(params.first)
  end

  private_class_method :preferred_tag, :weighted_tag, :weight_of

  def initialize(order, long_order = order)
    @order = order
    @long_order = long_order
  end

  def typed_in(form_order)
    NUMBERS.key?(form_order) ? self.class.new(form_order, long_order) : self
  end

  def date(value)
    value.strftime(numbers(:date))
  end

  def long(value)
    value.strftime(words(:long))
  end

  def long_time(value)
    value.strftime("#{words(:long)} #{words(:clock)}")
  end

  def stamp(value)
    value.strftime(words(:stamp))
  end

  def timestamp(value)
    value.strftime("#{numbers(:date)} #{words(:seconds)}")
  end

  def picker_pattern
    numbers(:picker)
  end

  def parse(text)
    typed = text.to_s.strip
    match = NUMERIC_DATE.match(typed)
    return numeric_date(match) if match

    written = VisitorDateWritten.parse(typed)
    return written if written

    text if typed.empty? || ISO_DATE.match?(typed) || WRITTEN_DATE.match?(typed)
  end

  private

  def numeric_date(match)
    return if order == 'ymd' || match[3].length != 4

    first, second, year = match.captures.map(&:to_i)
    month, day = order == 'mdy' ? [first, second] : [second, first]
    Date.new(year, month, day) if Date.valid_date?(year, month, day)
  end

  def numbers(name)
    NUMBERS.fetch(order).fetch(name)
  end

  def words(name)
    WORDS.fetch(long_order).fetch(name)
  end
end
