# frozen_string_literal: true

module ShootingRecords
  # The work behind each Rake task. Each method returns the lines the task prints,
  # so the tasks stay thin and the wording is testable.
  module TaskRunner
    DRY_RUN = 'Dry run: nothing was saved. Add CONFIRM=import to write.'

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
      lines = [write ? "Import committed. Run #{importer.run_id}." : DRY_RUN,
               *outcomes.map { |o| "  line #{o.line} #{o.name}: #{o.action} (#{o.detail})" },
               "  total: #{outcomes.map(&:action).tally}"]
      return lines unless write

      log = "#{report_path}.run-#{importer.run_id}.created.txt"
      File.write(log, "#{outcomes.filter_map(&:case_id).join("\n")}\n")
      lines << "Created case IDs written to #{log}"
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
