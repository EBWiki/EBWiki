# frozen_string_literal: true

class StagingUserScrub
  # Overwrites personal columns of one table outside users, in place, and only
  # in rows that still hold something to clear. Rows are never deleted. A table
  # that doesn't exist in this database is skipped, so legacy tables (such as
  # Ahoy's visits) can be listed safely. `only` limits the scrub to matching
  # rows, and a value may be SQL (Arel.sql) to give each row its own replacement.
  class TableScrub
    attr_reader :label

    def initialize(table:, label:, values:, only: {})
      @table = table
      @label = label
      @values = values.freeze
      @only = only.freeze
    end

    # Checks the real Rails environment itself, so a direct call outside the
    # StagingUserScrub flow can't overwrite production data either.
    def call
      refuse_outside_allowed_environments
      verify_staging_database if Rails.env.staging?
      return unless model.table_exists?

      # rubocop:disable-next Rails/SkipsModelValidations -- these tables have no models or callbacks
      leftover_rows.update_all(@values)
    end

    def leftover
      return 0 unless model.table_exists?

      leftover_rows.count
    end

    private

    def refuse_outside_allowed_environments
      environment = Rails.env.to_s
      return if ALLOWED_ENVIRONMENTS.include?(environment)

      raise RefusedError, "Refusing to scrub #{@table} in #{environment}; " \
                          "allowed: #{ALLOWED_ENVIRONMENTS.join(', ')}"
    end

    def verify_staging_database
      StagingUserScrub.verify_staging_database!(connection: model.connection)
    end

    def leftover_rows
      model.where(@only).where(leftover_condition)
    end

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
