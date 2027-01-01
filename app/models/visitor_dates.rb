# frozen_string_literal: true

# Writes and reads dates in the order the visitor's browser language uses:
# month first, day first or year first. Only what a person sees and types
# changes. Stored dates are untouched.
class VisitorDates
  FORMATS = {
    'mdy' => { date: '%m/%d/%Y', picker: 'MM/DD/YYYY', long: '%B %-d, %Y', clock: '%-l:%M %p',
               seconds: '%-l:%M:%S %p', stamp: '%A, %b %-d, %Y at %-l:%M %p' },
    'dmy' => { date: '%d/%m/%Y', picker: 'DD/MM/YYYY', long: '%-d %B %Y', clock: '%H:%M',
               seconds: '%H:%M:%S', stamp: '%A, %-d %b %Y at %H:%M' },
    'ymd' => { date: '%Y-%m-%d', picker: 'YYYY-MM-DD', long: '%Y %B %-d', clock: '%H:%M',
               seconds: '%H:%M:%S', stamp: '%A, %Y %b %-d at %H:%M' }
  }.freeze
  MONTH_FIRST_REGIONS = %w[AS GU MH MP PA PH PR UM US VI].freeze
  YEAR_FIRST_REGIONS = %w[CA CN HU IR JP KR LT MN SE TW ZA].freeze
  MONTH_FIRST_LANGUAGES = %w[chr en fil tl].freeze
  YEAR_FIRST_LANGUAGES = %w[fa hu ja ko lt sv zh].freeze
  # A language tag in the order BCP 47 allows: language, script, one region, variants,
  # extensions and private use. Anything else, such as two regions, is not read.
  LANGUAGE_TAG = /\A
    (?<language>[a-z]{2,8})(?:-[a-z]{3}){0,3}
    (?:-[a-z]{4})?
    (?:-(?<region>[a-z]{2}|\d{3}))?
    (?:-(?:[a-z0-9]{5,8}|\d[a-z0-9]{3}))*
    (?:-[a-wyz0-9](?:-[a-z0-9]{2,8})+)*
    (?:-x(?:-[a-z0-9]{1,8})+)?
  \z/ix
  # A language weight from 0 to 1, as HTTP defines it.
  QUALITY = /\Aq=(0(\.\d{0,3})?|1(\.0{0,3})?)\z/i
  # Two numbers and a year. Ruby would always read these day first.
  NUMERIC_DATE = %r{\A(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4})\z}
  # The only other shapes read: year-month-day, or a date with the month in words.
  ISO_DATE = /\A\d{4}-\d{1,2}-\d{1,2}\z/
  WRITTEN_DATE = /\A(\d{1,2} )?[a-z]{3,}\.? (\d{1,2},? )?\d{4}\z/i

  attr_reader :order

  # The site's readers are mostly in the United States, so a request that names
  # no language gets month first.
  def self.from_header(accept_language)
    tag = LANGUAGE_TAG.match(preferred_tag(accept_language).to_s)
    return new('mdy') unless tag

    new(order_for(tag[:language].downcase, tag[:region]&.upcase))
  end

  def self.for_order(order)
    new(order) if FORMATS.key?(order)
  end

  # The well formed language tag with the highest weight; the first one wins a tie.
  def self.preferred_tag(accept_language)
    weighted = accept_language.to_s.split(',').filter_map { |entry| weighted_tag(entry) }
    weighted.each_with_index.min_by { |(_tag, weight), index| [-weight, index] }&.dig(0, 0)
  end

  def self.weighted_tag(entry)
    # Empty parts are kept, so a stray semicolon makes the entry malformed.
    tag, *params = entry.split(';', -1).map(&:strip)
    return unless LANGUAGE_TAG.match?(tag.to_s)

    weight = weight_of(params)
    [tag, weight] if weight&.positive?
  end

  # 1 when nothing follows the tag, and nil unless what follows is one good weight.
  def self.weight_of(params)
    return 1.0 if params.empty?

    params.first[2..].to_f if params.one? && QUALITY.match?(params.first)
  end

  # The region usually decides. The United States does not decide for every
  # language: es-US writes the day first, as Spanish does.
  def self.order_for(language, region)
    return order_for_language(language) if region.nil?
    return order_for_language(language) if region == 'US' && !MONTH_FIRST_LANGUAGES.include?(language)

    order_for_region(region)
  end

  def self.order_for_region(region)
    return 'mdy' if MONTH_FIRST_REGIONS.include?(region)

    YEAR_FIRST_REGIONS.include?(region) ? 'ymd' : 'dmy'
  end

  def self.order_for_language(language)
    return 'mdy' if MONTH_FIRST_LANGUAGES.include?(language)

    YEAR_FIRST_LANGUAGES.include?(language) ? 'ymd' : 'dmy'
  end
  private_class_method :preferred_tag, :weighted_tag, :weight_of,
                       :order_for, :order_for_region, :order_for_language

  def initialize(order)
    @order = order
  end

  def date(value)
    value.strftime(format_for(:date))
  end

  def long(value)
    value.strftime(format_for(:long))
  end

  def long_time(value)
    value.strftime("#{format_for(:long)} #{format_for(:clock)}")
  end

  def stamp(value)
    value.strftime(format_for(:stamp))
  end

  def timestamp(value)
    value.strftime("#{format_for(:date)} #{format_for(:seconds)}")
  end

  def picker_pattern
    format_for(:picker)
  end

  # Turns a typed numeric date into a Date using this order, or nil when it is
  # not a real date. Year-month-day text and dates with the month in words go to
  # Rails as typed. Anything else is nil, because Rails would read it day first.
  def parse(text)
    typed = text.to_s.strip
    match = NUMERIC_DATE.match(typed)
    return numeric_date(match) if match

    text if typed.empty? || ISO_DATE.match?(typed) || WRITTEN_DATE.match?(typed)
  end

  private

  # A year-first form takes no date with the year last, since nothing says which
  # number is the month.
  def numeric_date(match)
    return if order == 'ymd' || match[3].length != 4

    first, second, year = match.captures.map(&:to_i)
    month, day = order == 'mdy' ? [first, second] : [second, first]
    Date.new(year, month, day) if Date.valid_date?(year, month, day)
  end

  def format_for(name)
    FORMATS.fetch(order).fetch(name)
  end
end
