# frozen_string_literal: true

# Writes and reads dates in the order the visitor's browser language uses:
# month first, day first or year first. Numbers and long dates can differ, as in
# Canadian English: 2026-04-03 and April 3, 2026. Only what a person sees and
# types changes. Stored dates are untouched.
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
    'dmy' => { long: '%-d %B %Y', clock: '%H:%M', seconds: '%H:%M:%S',
               stamp: '%A, %-d %b %Y at %H:%M' },
    'ymd' => { long: '%Y %B %-d', clock: '%H:%M', seconds: '%H:%M:%S',
               stamp: '%A, %Y %b %-d at %H:%M' }
  }.freeze
  # A language tag in the order BCP 47 allows: language, script, one region, variants,
  # extensions and private use. Anything else, such as two regions, is not read.
  LANGUAGE_TAG = /\A
    (?<language>[a-z]{2,8})(?:-[a-z]{3}){0,3}
    (?:-(?<script>[a-z]{4}))?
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
  # Year-first long dates, as shown to visitors who read dates year first.
  WRITTEN_YMD = /\A(\d{4})\s+([A-Za-z]+)\s+(\d{1,2})\z/
  # Month-first long dates before this release.
  LEGACY_LONG_DATE = '%B %-d, %Y'

  attr_reader :order, :long_order

  # The site's readers are mostly in the United States, so a request that names
  # no language gets month first.
  def self.from_header(accept_language)
    full_tag = preferred_tag(accept_language).to_s
    tag = LANGUAGE_TAG.match(full_tag)
    return new('mdy') unless tag

    language = tag[:language].downcase
    script = tag[:script]&.capitalize
    region = tag[:region]&.upcase
    numeric = LocaleDateOrder.numeric(language, script, region)
    numeric = 'ymd' if full_tag.downcase.include?('u-ca-iso8601')
    new(numeric, LocaleDateOrder.long(language, script, region))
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

  private_class_method :preferred_tag, :weighted_tag, :weight_of

  def initialize(order, long_order = order)
    @order = order
    @long_order = long_order
  end

  # The same visitor reading a form that was shown in this numeric order.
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

  # Turns a typed numeric date into a Date using this order, or nil when it is
  # not a real date. Year-month-day text and dates with the month in words go to
  # Rails as typed. Anything else is nil, because Rails would read it day first.
  def parse(text)
    typed = text.to_s.strip
    match = NUMERIC_DATE.match(typed)
    return numeric_date(match) if match

    written = written_ymd_date(typed)
    return written if written

    text if typed.empty? || ISO_DATE.match?(typed) || WRITTEN_DATE.match?(typed)
  end

  # A pre-release edit form showed this US long shape regardless of visitor locale.
  def self.legacy_long(date)
    date.strftime(LEGACY_LONG_DATE)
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

  def numbers(name)
    NUMBERS.fetch(order).fetch(name)
  end

  def words(name)
    WORDS.fetch(long_order).fetch(name)
  end

  def written_ymd_date(text)
    match = WRITTEN_YMD.match(text)
    return unless match

    year, month_name, day = match.captures
    month = month_index(month_name)
    return unless month

    built = Date.new(year.to_i, month, day.to_i)
    built if Date.valid_date?(year.to_i, month, day.to_i)
  end

  def month_index(name)
    month = name.capitalize
    Date::MONTHNAMES.index(month) || Date::ABBR_MONTHNAMES.index(month[0, 3].capitalize)
  end
end
