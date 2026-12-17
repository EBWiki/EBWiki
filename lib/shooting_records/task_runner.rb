# frozen_string_literal: true

module ShootingRecords
  # The work behind each Rake task. Each method returns the lines the task prints,
  # so the tasks stay thin and the wording is testable.
  module TaskRunner
    DRY_RUN = 'Dry run: nothing was saved. Add CONFIRM=import to write.'
    DRY_RUN_DELETE = 'Dry run: nothing was deleted. Add CONFIRM=delete to delete.'

    module_function

    def compare(input_path, report_path)
      comparison = Comparison.new(File.read(input_path))
      File.write(report_path, comparison.to_csv)
      ["Wrote #{comparison.rows.size} rows to #{report_path}",
       *comparison.counts.sort.map { |status, count| "  #{status}: #{count}" }]
    end

    def import(report_path, write:)
      importer = Importer.new(File.read(report_path), write: write)
      outcomes = importer.call
      return [DRY_RUN, *outcome_lines(outcomes)] unless write

      ["Import committed. Run #{importer.run_id}.", *outcome_lines(outcomes),
       "Created case IDs: #{outcomes.filter_map(&:case_id).join(' ')}",
       write_run_log(report_path, importer.run_id, outcomes)]
    end

    def outcome_lines(outcomes)
      [*outcomes.map { |o| "  line #{o.line} #{o.name}: #{o.action} (#{o.detail})" },
       "  total: #{outcomes.map(&:action).tally}"]
    end

    # The import has already committed here, so a failed write is reported, not raised.
    def write_run_log(report_path, run_id, outcomes)
      log = "#{report_path}.run-#{run_id}.created.txt"
      File.write(log, "#{outcomes.filter_map(&:case_id).join("\n")}\n")
      "Created case IDs written to #{log}"
    rescue SystemCallError, IOError => e
      "WARNING: the import is committed, but the run file #{log} could not be written " \
      "(#{e.class}). Keep the run ID and case IDs above; rollback_plan finds the run by its ID."
    end

    def delete_untouched(run_id, run_file, write:)
      expected = File.read(run_file).split
      result = RollbackPlan.new(run_id).delete_untouched!(expected_ids: expected, write: write)
      [write ? "Deleted for run #{run_id}." : DRY_RUN_DELETE,
       "  deleted: #{result[:deleted].join(' ')}",
       "  refused (later work, or not in the run file): #{result[:refused].join(' ')}"]
    end

    def runs
      runs = RollbackPlan.runs
      return ['No import runs found.'] if runs.empty?

      runs.sort.map { |run_id, count| "  run #{run_id}: #{count} cases" }
    end

    def rollback_plan(run_id)
      plan = RollbackPlan.new(run_id)
      untouched = plan.untouched.map(&:case_id)
      ["Run #{run_id}: #{plan.entries.size} cases. Nothing is deleted by this task.",
       "Untouched since import (#{untouched.size}): #{untouched.join(' ')}",
       *plan.touched.map do |e|
         "  NEEDS A DECISION case #{e.case_id} #{e.title}: " \
           "#{e.edits} edits, #{e.comments} comments, #{e.follows} followers"
       end]
    end
  end
end
