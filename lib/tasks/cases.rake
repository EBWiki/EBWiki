# frozen_string_literal: true

namespace :cases do
  desc 'Add blurb to cases'
  task add_blurb: :environment do
    cases = Case.all
    puts "Going to update #{cases.count} cases"

    # rubocop:disable-next Layout/LineLength
    ActiveRecord::Base.transaction do
      cases.each do |this_case|
        # rubocop:disable-next Rails/SkipsModelValidations -- bulk data migration, validations may fail on legacy data
        this_case.update_attribute :blurb, "#{this_case.title}, on #{this_case.date} in #{this_case.city}, #{this_case.state.name}"
        print '.'
      end
    end
  end
end
