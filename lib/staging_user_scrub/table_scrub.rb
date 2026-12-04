# frozen_string_literal: true

class StagingUserScrub
  # Overwrites personal columns of one table outside users, in place. Rows are
  # never deleted. A table that doesn't exist in this database is skipped, so
  # legacy tables (such as Ahoy's visits) can be listed safely.
  class TableScrub
    attr_reader :label

    def initialize(table:, label:, values:)
      @table = table
      @label = label
      @values = values.freeze
    end

    def call
      return unless model.table_exists?

      # rubocop:disable-next Rails/SkipsModelValidations -- these tables have no models or callbacks
      model.update_all(@values)
    end

    def leftover
      return 0 unless model.table_exists?

      model.where(leftover_condition).count
    end

    private

    def leftover_condition
      @values.map { |column, value| model.arel_table[column].is_distinct_from(value) }.reduce(:or)
    end

    def model
      @model ||= Class.new(ApplicationRecord).tap do |klass|
        klass.table_name = @table
        klass.inheritance_column = :_type_disabled
      end
    end
  end
end
