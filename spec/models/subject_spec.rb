# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Subject, type: :model do
  describe 'Validations' do
    it { should validate_presence_of(:name).with_message('Please enter the name of the person who was killed.') }
  end
end
