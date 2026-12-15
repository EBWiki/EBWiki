# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'db/seeds.rb outside local environments' do
  subject(:source) { File.read(Rails.root.join('db/seeds.rb')) }

  it 'aborts outside local environments with an honest operator message' do
    expect(source).to include('unless Rails.env.local?')
    expect(source).to include('db:seed is disabled outside development and test')
    expect(source).not_to include('CONFIRM_SEED_ENVIRONMENT')
    expect(source).not_to include('only if you really mean to seed')
  end
end