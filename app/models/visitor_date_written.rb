# frozen_string_literal: true

# Parses year-first long dates shown on the site, such as "2026 April 3".
module VisitorDateWritten
  WRITTEN_YMD = /\A(\d{4})\s+([A-Za-z]+)\s+(\d{1,2})\z/

  module_function

  def parse(text)
    match = WRITTEN_YMD.match(text.to_s.strip)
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
