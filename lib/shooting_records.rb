# frozen_string_literal: true

# Compares supplied police shooting records against EBWiki cases and imports
# the missing ones a person has reviewed. See docs/SHOOTING_RECORDS_IMPORT.md.
module ShootingRecords
  EARLIEST_DATE = Date.new(2020, 1, 1)
end

require 'shooting_records/name'
require 'shooting_records/record'
require 'shooting_records/case_index'
require 'shooting_records/matcher'
require 'shooting_records/comparison'
require 'shooting_records/case_builder'
require 'shooting_records/importer'
require 'shooting_records/rollback_plan'
require 'shooting_records/task_runner'
