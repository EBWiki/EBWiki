# frozen_string_literal: true

module ShootingRecords
  # Decides whether a valid record is already an EBWiki case.
  # Statuses: existing, ambiguous or missing. Reads only.
  class Matcher
    DATE_WINDOW = 7 # days either side, for dates entered a little differently
    Result = Struct.new(:status, :case_ids, :reason)

    def initialize(record, index)
      @record = record
      @index = index
    end

    def call
      named = @index.named(@record.normalized_name)
      return match_by_name(named) if named.any?

      same_place = @index.same_day_and_place(@record.date, @record.state.id, @record.city)
      if same_place.any?
        return Result.new('ambiguous', same_place.map(&:id), 'same date and place, different name')
      end

      Result.new('missing', [], 'no case with this name or this date and place')
    end

    private

    def match_by_name(named)
      close = named.select { |entry| close_in_time_and_place?(entry) }
      return Result.new('ambiguous', close.map(&:id), 'several cases match') if close.many?
      if close.empty?
        return Result.new('ambiguous', named.map(&:id), 'name matches but date or state differs')
      end

      single_match(close.first)
    end

    # One case is close in time and place. It counts as existing only when nothing
    # about it conflicts with the record.
    def single_match(entry)
      ids = [entry.id]
      if subjects_disagree?(entry)
        Result.new('ambiguous', ids, "the case title names this person but its subjects don't")
      elsif entry.date < EARLIEST_DATE
        Result.new('ambiguous', ids, "the matching case is dated before #{EARLIEST_DATE}")
      else
        Result.new('existing', ids, 'name, date and state match')
      end
    end

    def subjects_disagree?(entry)
      entry.subject_names.any? && !entry.subject_names.include?(@record.normalized_name)
    end

    def close_in_time_and_place?(entry)
      entry.date.present? && (entry.date - @record.date).abs <= DATE_WINDOW &&
        entry.state_id == @record.state.id
    end
  end
end
