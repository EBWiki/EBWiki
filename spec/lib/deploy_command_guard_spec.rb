# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('lib/deploy_command_guard')

RSpec.describe DeployCommandGuard do
  describe 'FORBIDDEN pattern' do
    let(:pattern) { described_class::FORBIDDEN }

    {
      'bundle exec rails db:seed' => true,
      'bundle exec rails db:reset' => true,
      'bundle exec rails db:schema:load' => true,
      'bundle exec rails db:drop' => true,
      'bundle exec rails db:setup' => true,
      'bundle exec rails db:migrate:reset' => true,
      'bundle exec rails db:truncate_all' => true,
      'bundle exec rails db:migrate:redo' => true,
      'bundle exec rails db:rollback' => true,
      'bundle exec rails db:migrate' => false,
      'bundle exec rails db:migrate:status' => false,
      'bundle exec rails s' => false
    }.each do |line, forbidden|
      it "#{forbidden ? 'flags' : 'allows'} #{line.inspect}" do
        if forbidden
          expect(line).to match(pattern)
        else
          expect(line).not_to match(pattern)
        end
      end
    end
  end
end
